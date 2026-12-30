import 'package:file_selector/file_selector.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';
import '../production/checking_press_service.dart';
import 'excel_isolate_parser.dart';

enum ImportConflictMode { skipDuplicates, replaceExisting }

class SkuConflictPreview {
  final String skuCode;
  final int existingOpening;
  final int incomingOpening;
  final double existingPrice26;
  final double incomingPrice26;

  const SkuConflictPreview({
    required this.skuCode,
    required this.existingOpening,
    required this.incomingOpening,
    required this.existingPrice26,
    required this.incomingPrice26,
  });
}

class ExcelImportPreview {
  final String filePath;
  final String fileName;
  final int newCount;
  final int identicalDuplicates;
  final List<SkuConflictPreview> skuConflicts;

  const ExcelImportPreview({
    required this.filePath,
    required this.fileName,
    required this.newCount,
    required this.identicalDuplicates,
    required this.skuConflicts,
  });

  bool get hasDuplicatesOrConflicts => identicalDuplicates > 0 || skuConflicts.isNotEmpty;
}

class ExcelImportReport {
  final int skus;
  final int freshInward;
  final int returnInward;
  final int outwardSales;
  final int silai;
  final int silaiLots;
  final int emb;
  final int skipped;
  final String fileName;

  const ExcelImportReport({
    required this.skus,
    required this.freshInward,
    required this.returnInward,
    required this.outwardSales,
    required this.silai,
    required this.silaiLots,
    required this.emb,
    required this.skipped,
    required this.fileName,
  });

  int get total => skus + freshInward + returnInward + outwardSales + silai + emb;
}

/// Duplicate-Safe Round-Trip Excel (`.xlsx`) Workbook Importer with:
/// - **Non-blocking Background Isolate Parsing** (UI never freezes on large workbooks)
/// - **Pre-Scan & Conflict Comparison** (Existing vs Incoming side-by-side)
/// - **3 User Choices:** `Skip Duplicates`, `Replace Existing`, or `Cancel`
/// - **Chunked SQLite Batch Writes** with real-time progress reporting
class ExcelWorkbookImportService {
  ExcelWorkbookImportService._();
  static final ExcelWorkbookImportService instance = ExcelWorkbookImportService._();
  final _uuid = const Uuid();

  String? _cachedFilePath;
  ParsedWorkbookPayload? _cachedPayload;

  /// Step 0: Open native file picker (returns immediately without blocking UI).
  Future<({String path, String name})?> pickExcelFile() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Excel Workbook', extensions: ['xlsx']),
      ],
    );
    if (file == null) return null;
    return (path: file.path, name: file.name);
  }

  void clearCache() {
    _cachedFilePath = null;
    _cachedPayload = null;
  }

  /// Step 1: Pick `.xlsx` file & compare every row against live SQLite DB.
  /// Returns `null` if user cancelled the picker.
  Future<ExcelImportPreview?> pickAndCompareExcel({
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    final picked = await pickExcelFile();
    if (picked == null) return null;
    return compareExcelFile(
      filePath: picked.path,
      fileName: picked.name,
      onProgress: onProgress,
    );
  }

  /// Step 1b: Parse workbook in background isolate (cached once!) & compare against SQLite DB.
  Future<ExcelImportPreview> compareExcelFile({
    required String filePath,
    required String fileName,
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    final payload = await parseExcelInBackground(
      filePath,
      onProgress: onProgress,
    );
    _cachedFilePath = filePath;
    _cachedPayload = payload;

    onProgress?.call('Comparing parsed records with database...', 95, 100);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    final db = await AppDatabase.instance.database;

    final skuRows = await db.query(SkuItem.tableName, where: 'is_deleted = 0');
    final skuMap = <String, SkuItem>{
      for (final r in skuRows) (r[SkuItem.colSkuCode] as String).toUpperCase(): SkuItem.fromMap(r),
    };

    final movRows = await db.query(StockMovement.tableName, where: 'is_deleted = 0');
    final movKeys = <String>{
      for (final r in movRows)
        '${r['movement_date']}|${(r['sku_code'] as String).toUpperCase()}|${r['movement_type']}|${r['qty']}',
    };

    final saleRows = await db.query(PortalSale.tableName, where: 'is_deleted = 0');
    final saleKeys = <String>{
      for (final r in saleRows)
        '${r['sale_date']}|${(r['sku_code'] as String).toUpperCase()}|${r['channel']}|${r['qty']}',
    };

    final silaiRows = await db.query(SilaiProgram.tableName, where: 'is_deleted = 0');
    final silaiKeys = <String>{
      for (final r in silaiRows)
        '${r['pro_date']}|${r['pro_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['qty']}',
    };

    final embRows = await db.query(EmbProgram.tableName, where: 'is_deleted = 0');
    final embKeys = <String>{
      for (final r in embRows)
        '${r['issue_date']}|${r['issue_challan_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['issue_qty']}',
    };

    int newCount = 0;
    int identicalCount = 0;
    final conflicts = <SkuConflictPreview>[];

    for (final s in payload.skus) {
      final ex = skuMap[s.skuCode];
      if (ex == null) {
        newCount++;
      } else if (ex.openingStock == s.openingStock &&
          MoneyUtils.paiseToRupees(ex.price2026Paise).round() == s.price2026.round()) {
        identicalCount++;
      } else {
        conflicts.add(
          SkuConflictPreview(
            skuCode: s.skuCode,
            existingOpening: ex.openingStock,
            incomingOpening: s.openingStock,
            existingPrice26: MoneyUtils.paiseToRupees(ex.price2026Paise),
            incomingPrice26: s.price2026,
          ),
        );
      }
    }

    for (final m in payload.movements) {
      final key = '${m.date}|${m.skuCode}|${m.type}|${m.qty}';
      if (movKeys.contains(key)) {
        identicalCount++;
      } else {
        newCount++;
      }
    }

    for (final p in payload.portalSales) {
      final key = '${p.date}|${p.skuCode}|${p.channel}|${p.qty}';
      if (saleKeys.contains(key)) {
        identicalCount++;
      } else {
        newCount++;
      }
    }

    for (final sp in payload.silaiPrograms) {
      final key = '${sp.proDate}|${sp.proNo}|${sp.skuCode}|${sp.qty}';
      if (silaiKeys.contains(key)) {
        identicalCount++;
      } else {
        newCount++;
      }
    }

    for (final ep in payload.embPrograms) {
      final key = '${ep.issueDate}|${ep.challanNo}|${ep.skuCode}|${ep.issueQty}';
      if (embKeys.contains(key)) {
        identicalCount++;
      } else {
        newCount++;
      }
    }

    onProgress?.call('Scan complete!', 100, 100);
    return ExcelImportPreview(
      filePath: filePath,
      fileName: fileName,
      newCount: newCount,
      identicalDuplicates: identicalCount,
      skuConflicts: conflicts,
    );
  }

  /// Step 2: Execute duplicate-safe chunked SQLite import.
  /// Reuses cached [ParsedWorkbookPayload] if already scanned (no re-parsing!),
  /// and writes in 250-op SQLite batches with real-time progress callbacks.
  Future<ExcelImportReport> executeImport({
    required String filePath,
    required String fileName,
    required ImportConflictMode mode,
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    final ParsedWorkbookPayload payload;
    if (_cachedFilePath == filePath && _cachedPayload != null) {
      payload = _cachedPayload!;
      onProgress?.call('Preparing ${payload.totalValidRecords} records for database...', 0, 1);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    } else {
      payload = await parseExcelInBackground(
        filePath,
        onProgress: onProgress,
      );
    }

    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final dev = DeviceInfoUtils.deviceId;

    final totalRecords = payload.totalValidRecords > 0 ? payload.totalValidRecords : 1;

    final existingSkus = await db.query(SkuItem.tableName, where: 'is_deleted = 0');
    final skuUuidMap = <String, String>{
      for (final r in existingSkus)
        (r[SkuItem.colSkuCode] as String).toUpperCase(): r[SkuItem.colUuid] as String,
    };

    final movRows = await db.query(StockMovement.tableName, where: 'is_deleted = 0');
    final movKeys = <String>{
      for (final r in movRows)
        '${r['movement_date']}|${(r['sku_code'] as String).toUpperCase()}|${r['movement_type']}|${r['qty']}',
    };

    final saleRows = await db.query(PortalSale.tableName, where: 'is_deleted = 0');
    final saleKeys = <String>{
      for (final r in saleRows)
        '${r['sale_date']}|${(r['sku_code'] as String).toUpperCase()}|${r['channel']}|${r['qty']}',
    };

    final silaiRows = await db.query(SilaiProgram.tableName, where: 'is_deleted = 0');
    final silaiKeys = <String>{
      for (final r in silaiRows)
        '${r['pro_date']}|${r['pro_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['qty']}',
    };

    final embRows = await db.query(EmbProgram.tableName, where: 'is_deleted = 0');
    final embKeys = <String>{
      for (final r in embRows)
        '${r['issue_date']}|${r['issue_challan_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['issue_qty']}',
    };

    final cpExisting = await db.query(CheckingPressService.tableName, where: 'is_deleted = 0');
    final cpKeys = <String>{
      for (final r in cpExisting)
        '${r['stage']}|${r['challan_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['total_qty']}',
    };

    int skuCount = 0;
    int freshCount = 0;
    int retCount = 0;
    int saleCount = 0;
    int silaiCount = 0;
    int silaiLotCount = 0;
    int embCount = 0;
    int skippedCount = payload.skippedEmptyOrFormula;
    int writtenRecords = 0;

    await db.transaction((txn) async {
      var batch = txn.batch();
      var batchOps = 0;

      Future<void> flushBatch(String stage) async {
        if (batchOps > 0) {
          await batch.commit(noResult: true);
          batch = txn.batch();
          batchOps = 0;
          onProgress?.call(stage, writtenRecords, totalRecords);
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      }

      Future<void> qInsert(
        String table,
        Map<String, Object?> values,
        String stage, {
        ConflictAlgorithm? conflictAlgorithm,
      }) async {
        batch.insert(table, values, conflictAlgorithm: conflictAlgorithm);
        batchOps++;
        if (batchOps >= 250) {
          await flushBatch(stage);
        }
      }

      // 1. SKUs
      for (final s in payload.skus) {
        final existingUuid = skuUuidMap[s.skuCode];
        if (existingUuid != null && mode == ImportConflictMode.skipDuplicates) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        final itemUuid = existingUuid ?? _uuid.v4();
        skuUuidMap[s.skuCode] = itemUuid;
        await qInsert(
          SkuItem.tableName,
          SkuItem(
            skuUuid: itemUuid,
            skuCode: s.skuCode,
            openingStock: s.openingStock,
            fabricLeadDays: s.fabricLeadDays,
            workLeadDays: s.workLeadDays,
            silaiLeadDays: s.silaiLeadDays,
            price2025Paise: MoneyUtils.rupeesToPaise(s.price2025),
            price2026Paise: MoneyUtils.rupeesToPaise(s.price2026),
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving Inventory SKUs...',
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        skuCount++;
        writtenRecords++;
      }
      await flushBatch('Saved $skuCount SKUs...');

      // 2. Stock Movements (Fresh Inward & Return Inward)
      for (final m in payload.movements) {
        final key = '${m.date}|${m.skuCode}|${m.type}|${m.qty}';
        if (movKeys.contains(key)) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        movKeys.add(key);
        await qInsert(
          StockMovement.tableName,
          StockMovement(
            movementUuid: _uuid.v4(),
            movementDate: m.date,
            skuCode: m.skuCode,
            movementType: m.type,
            qty: m.qty,
            notes: m.notes,
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving Inward Movements...',
        );
        if (m.type == 'fresh_inward') {
          freshCount++;
        } else {
          retCount++;
        }
        writtenRecords++;
      }
      await flushBatch('Saved Inward Movements...');

      // 3. Portal Sales
      for (final p in payload.portalSales) {
        final key = '${p.date}|${p.skuCode}|${p.channel}|${p.qty}';
        if (saleKeys.contains(key)) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        saleKeys.add(key);
        await qInsert(
          PortalSale.tableName,
          PortalSale(
            saleUuid: _uuid.v4(),
            saleDate: p.date,
            skuCode: p.skuCode,
            channel: p.channel,
            qty: p.qty,
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving Portal Sales...',
        );
        saleCount++;
        writtenRecords++;
      }
      await flushBatch('Saved Portal Sales...');

      // 4. Silai Programs & Lots
      for (final sp in payload.silaiPrograms) {
        final key = '${sp.proDate}|${sp.proNo}|${sp.skuCode}|${sp.qty}';
        if (silaiKeys.contains(key)) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        silaiKeys.add(key);

        final pUuid = _uuid.v4();
        await qInsert(
          SilaiProgram.tableName,
          SilaiProgram(
            silaiUuid: pUuid,
            proDate: sp.proDate,
            givenDate: sp.givenDate,
            proNo: sp.proNo,
            partyName: sp.partyName,
            priority: sp.priority,
            timelineDays: sp.timelineDays,
            skuCode: sp.skuCode,
            qty: sp.qty,
            repairingQty: sp.repairingQty,
            notes: sp.notes,
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving Silai Programs...',
        );
        silaiCount++;

        for (final lot in sp.lots) {
          await qInsert(
            SilaiLot.tableName,
            SilaiLot(
              lotUuid: _uuid.v4(),
              silaiUuid: pUuid,
              lotNo: lot.lotNo,
              receivedQty: lot.qty,
              receivedDate: lot.date,
              deviceId: dev,
              createdAt: now,
              updatedAt: now,
            ).toMap(),
            'Saving Silai Lots...',
          );
          silaiLotCount++;
        }
        writtenRecords++;
      }
      await flushBatch('Saved Silai Programs...');

      // 5. EMB Programs
      for (final ep in payload.embPrograms) {
        final key = '${ep.issueDate}|${ep.challanNo}|${ep.skuCode}|${ep.issueQty}';
        if (embKeys.contains(key)) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        embKeys.add(key);

        await qInsert(
          EmbProgram.tableName,
          EmbProgram(
            embUuid: _uuid.v4(),
            issueChallanNo: ep.challanNo,
            poNo: ep.poNo,
            issueDate: ep.issueDate,
            skuCode: ep.skuCode,
            colour: ep.colour,
            part: ep.part,
            issueQty: ep.issueQty,
            receivedQty: ep.receivedQty,
            status: (ep.issueQty - ep.receivedQty) <= 0 ? 'DONE' : 'PENDING',
            remark: ep.remark,
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving EMB Programs...',
        );
        embCount++;
        writtenRecords++;
      }
      await flushBatch('Saved EMB Programs...');

      // 6. Checking & Press
      final todayIso = AppDateUtils.toIsoDate(DateTime.now());
      for (final cp in payload.checkingPress) {
        final key = '${cp.stage}|${cp.challanNo}|${cp.skuCode}|${cp.totalQty}';
        if (cpKeys.contains(key)) {
          skippedCount++;
          writtenRecords++;
          continue;
        }
        cpKeys.add(key);

        await qInsert(
          CheckingPressService.tableName,
          CheckingPressItem(
            itemUuid: _uuid.v4(),
            stage: cp.stage,
            issueDate: todayIso,
            challanNo: cp.challanNo,
            partyName: cp.partyName,
            skuCode: cp.skuCode,
            totalQty: cp.totalQty,
            receivedQty: cp.receivedQty,
            status: (cp.totalQty - cp.receivedQty) <= 0 ? 'DONE' : 'PENDING',
            notes: 'Excel Import (${cp.stage})',
            deviceId: dev,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
          'Saving Checking & Press...',
        );
        writtenRecords++;
      }
      await flushBatch('Finalizing database...');
    });

    onProgress?.call('Completed!', totalRecords, totalRecords);
    clearCache();
    return ExcelImportReport(
      skus: skuCount,
      freshInward: freshCount,
      returnInward: retCount,
      outwardSales: saleCount,
      silai: silaiCount,
      silaiLots: silaiLotCount,
      emb: embCount,
      skipped: skippedCount,
      fileName: fileName,
    );
  }
}
