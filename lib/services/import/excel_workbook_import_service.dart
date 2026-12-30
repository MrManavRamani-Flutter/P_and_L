import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';
import '../production/checking_press_service.dart';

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
/// - **Pre-Scan & Conflict Comparison** (Existing vs Incoming side-by-side)
/// - **3 User Choices:** `Skip Duplicates`, `Replace Existing`, or `Cancel`
/// - **Smart Header Detection** (auto-skips Row 1 `TOTAL` summary bar)
/// - **ZERO duplicate rows** across SKUs, Inward, Outward, Silai & EMB!
class ExcelWorkbookImportService {
  ExcelWorkbookImportService._();
  static final ExcelWorkbookImportService instance = ExcelWorkbookImportService._();
  final _uuid = const Uuid();

  String? _cachedFilePath;
  Excel? _cachedExcel;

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
    _cachedExcel = null;
  }

  /// Decodes any `.xlsx` file safely, automatically repairing common `openpyxl` /
  /// Google Sheets XML quirks (`Target="/xl/..."` & self-closing `t="inlineStr"`)
  /// that crash `package:excel`.
  Excel _safeDecodeExcel(List<int> bytes) {
    try {
      return Excel.decodeBytes(bytes);
    } catch (_) {
      final decoded = ZipDecoder().decodeBytes(bytes);
      final repaired = Archive();
      for (final file in decoded) {
        if (!file.isFile) {
          repaired.addFile(file);
          continue;
        }
        var content = file.content as List<int>;
        if (file.name == 'xl/_rels/workbook.xml.rels') {
          final txt = utf8.decode(content, allowMalformed: true).replaceAll('Target="/xl/', 'Target="');
          content = utf8.encode(txt);
        } else if (file.name.startsWith('xl/worksheets/sheet') && file.name.endsWith('.xml')) {
          var txt = utf8.decode(content, allowMalformed: true);
          txt = txt.replaceAll(RegExp(r'<is\s*/>'), '<is><t></t></is>');
          txt = txt.replaceAll('<is></is>', '<is><t></t></is>');
          txt = txt.replaceAllMapped(
            RegExp(r'<c([^>]*)t="inlineStr"([^>]*)/\s*>'),
            (m) => '<c${m.group(1)}t="inlineStr"${m.group(2)}><is><t></t></is></c>',
          );
          content = utf8.encode(txt);
        }
        repaired.addFile(ArchiveFile(file.name, content.length, content));
      }
      final fixedBytes = ZipEncoder().encode(repaired);
      if (fixedBytes == null) rethrow;
      return Excel.decodeBytes(fixedBytes);
    }
  }

  String _cellStr(List<Data?> row, int idx) {
    if (idx < 0 || idx >= row.length) return '';
    return row[idx]?.value?.toString().trim() ?? '';
  }

  int _cellInt(List<Data?> row, int idx, {int fallback = 0}) {
    final v = _cellDouble(row, idx, fallback: double.nan);
    return v.isNaN ? fallback : v.round();
  }

  double _cellDouble(List<Data?> row, int idx, {double fallback = 0}) {
    final s = _cellStr(row, idx).replaceAll(',', '');
    final direct = double.tryParse(s);
    if (direct != null) return direct;

    // Evaluate simple arithmetic formulas like "=343-122", "=100+50", "=12*4", "=200/2"
    if (s.startsWith('=')) {
      final expr = s.substring(1).replaceAll(' ', '');
      final m = RegExp(r'^(\d+(?:\.\d+)?)([+\-*/])(\d+(?:\.\d+)?)$').firstMatch(expr);
      if (m != null) {
        final a = double.tryParse(m.group(1)!) ?? 0;
        final op = m.group(2)!;
        final b = double.tryParse(m.group(3)!) ?? 0;
        return switch (op) {
          '+' => a + b,
          '-' => a - b,
          '*' => a * b,
          '/' => b != 0 ? a / b : fallback,
          _ => fallback,
        };
      }
    }
    return fallback;
  }

  String _normDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(trimmed)) {
      var iso = trimmed.substring(0, 10);
      if (iso.startsWith('0226-')) iso = '2026-${iso.substring(5)}';
      return iso;
    }
    // Support DD-MM-YYYY / DD/MM/YYYY and auto-fix year typo 0226 -> 2026
    final dmy = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(trimmed);
    if (dmy != null) {
      final d = int.tryParse(dmy.group(1)!) ?? 1;
      final m = int.tryParse(dmy.group(2)!) ?? 1;
      var y = int.tryParse(dmy.group(3)!) ?? DateTime.now().year;
      if (y == 226) y = 2026;
      return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
    }
    final dt = DateTime.tryParse(trimmed);
    if (dt != null) return AppDateUtils.toIsoDate(dt);
    return AppDateUtils.toIsoDate(DateTime.now());
  }

  int _findHeaderRow(List<List<Data?>> rows, String requiredKeyword) {
    final limit = rows.length < 5 ? rows.length : 5;
    for (var i = 0; i < limit; i++) {
      final hasKey = rows[i].any(
        (c) => (c?.value?.toString() ?? '').trim().toLowerCase().contains(requiredKeyword),
      );
      if (hasKey) return i;
    }
    return 0;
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

  /// Step 1b: Decode (cached once!) & compare every row against live SQLite DB.
  Future<ExcelImportPreview> compareExcelFile({
    required String filePath,
    required String fileName,
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    onProgress?.call('Reading Excel file ($fileName)...', 0, 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final bytes = await File(filePath).readAsBytes();
    onProgress?.call('Decoding Excel sheets (please wait)...', 0, 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final excel = _safeDecodeExcel(bytes);
    _cachedFilePath = filePath;
    _cachedExcel = excel;
    onProgress?.call('Comparing sheets with database...', 0, excel.tables.length);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final db = await AppDatabase.instance.database;

    // Load live lookup keys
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
    int dupCount = 0;
    final conflicts = <SkuConflictPreview>[];

    for (final entry in excel.tables.entries) {
      final name = entry.key.trim().toLowerCase();
      final rows = entry.value.rows;
      if (rows.length <= 1) continue;

      final headerIdx = _findHeaderRow(rows, 'sku');
      if (headerIdx + 1 >= rows.length) continue;
      final headers = rows[headerIdx]
          .map((c) => (c?.value?.toString() ?? '').trim().toLowerCase())
          .toList();

      int colOf(List<String> keys) {
        for (final k in keys) {
          final idx = headers.indexWhere((h) => h.contains(k));
          if (idx >= 0) return idx;
        }
        return -1;
      }

      if (name.contains('inventory')) {
        final iSku = colOf(['sku']);
        final iOpen = colOf(['opening']);
        final iP26 = colOf(['2026']);
        if (iSku < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') continue;
          final incomingOpen = _cellInt(rows[r], iOpen);
          final incomingP26 = _cellDouble(rows[r], iP26);
          final existing = skuMap[sku];
          if (existing == null) {
            newCount++;
          } else {
            final existP26 = MoneyUtils.paiseToRupees(existing.price2026Paise);
            if (existing.openingStock == incomingOpen && (existP26 - incomingP26).abs() < 0.01) {
              dupCount++;
            } else {
              conflicts.add(SkuConflictPreview(
                skuCode: sku,
                existingOpening: existing.openingStock,
                incomingOpening: incomingOpen,
                existingPrice26: existP26,
                incomingPrice26: incomingP26,
              ));
            }
          }
        }
      } else if (name.contains('fresh inward') || name.contains('return inward')) {
        final type = name.contains('fresh') ? 'fresh_inward' : 'return_inward';
        final iDate = colOf(['date']);
        final iSku = colOf(['sku']);
        final iQty = colOf(['quantity', 'qty']);
        if (iSku < 0 || iQty < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final qty = _cellInt(rows[r], iQty);
          if (sku.isEmpty || qty <= 0) continue;
          final key = '${_normDate(_cellStr(rows[r], iDate))}|$sku|$type|$qty';
          if (movKeys.contains(key)) {
            dupCount++;
          } else {
            newCount++;
          }
        }
      } else if (name.contains('outward') || name.contains('portal sale')) {
        final iDate = colOf(['date']);
        final iSku = colOf(['sku']);
        final iCh = colOf(['channel']);
        final iQty = colOf(['quantity', 'qty']);
        if (iSku < 0 || iQty < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final qty = _cellInt(rows[r], iQty);
          if (sku.isEmpty || qty <= 0) continue;
          final ch = _cellStr(rows[r], iCh).isEmpty ? 'Offline' : _cellStr(rows[r], iCh);
          final key = '${_normDate(_cellStr(rows[r], iDate))}|$sku|$ch|$qty';
          if (saleKeys.contains(key)) {
            dupCount++;
          } else {
            newCount++;
          }
        }
      } else if (name.contains('silai')) {
        final iProDate = colOf(['pro date']);
        final iProNo = colOf(['pro no']);
        // Use LAST exact 'sku' column so we grab Col K (real rows), NOT Col A (summary table)!
        final lastSku = headers.lastIndexWhere((h) => h == 'sku');
        final iSku = lastSku >= 0 ? lastSku : colOf(['sku']);
        final iQty = colOf(['given qty', 'qty']);
        if (iSku < 0 || iQty < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final qty = _cellInt(rows[r], iQty);
          if (sku.isEmpty || qty <= 0) continue;
          final proNo = _cellStr(rows[r], iProNo).isEmpty ? 'IMP' : _cellStr(rows[r], iProNo);
          final key = '${_normDate(_cellStr(rows[r], iProDate))}|$proNo|$sku|$qty';
          if (silaiKeys.contains(key)) {
            dupCount++;
          } else {
            newCount++;
          }
        }
      } else if (name.contains('emb')) {
        final iDate = colOf(['issue date', 'date']);
        final iCh = colOf(['challan', 'c.h', 'ch no']);
        final iColour = colOf(['colour', 'color']);
        final iIssue = colOf(['issue piece', 'issue qty']);
        // In reference Excel, Col E (right after ISSUE DATE / before COLOUR) is blank-header SKU!
        final blankSku = (iDate >= 0 && iDate + 1 < headers.length && headers[iDate + 1].isEmpty)
            ? iDate + 1
            : (iColour > 0 && headers[iColour - 1].isEmpty ? iColour - 1 : -1);
        final iSku = blankSku >= 0 ? blankSku : colOf(['sku']);
        if (iSku < 0 || iIssue < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final iss = _cellInt(rows[r], iIssue);
          if (sku.isEmpty || iss <= 0) continue;
          final ch = _cellStr(rows[r], iCh).isEmpty ? 'CH-IMP' : _cellStr(rows[r], iCh);
          final key = '${_normDate(_cellStr(rows[r], iDate))}|$ch|$sku|$iss';
          if (embKeys.contains(key)) {
            dupCount++;
          } else {
            newCount++;
          }
        }
      }
    }

    return ExcelImportPreview(
      filePath: filePath,
      fileName: fileName,
      newCount: newCount,
      identicalDuplicates: dupCount,
      skuConflicts: conflicts,
    );
  }

  /// Step 2: Execute import using the user's chosen [ImportConflictMode].
  /// Reuses cached decoded [Excel] if already scanned (2x faster!).
  /// Optional [onProgress] callback reports real-time `(stage, done, total)` counts.
  Future<ExcelImportReport> executeImport({
    required String filePath,
    required String fileName,
    required ImportConflictMode mode,
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    Excel excel;
    if (_cachedFilePath == filePath && _cachedExcel != null) {
      excel = _cachedExcel!;
      onProgress?.call('Using decoded workbook (fast mode)...', 0, 1);
      await Future<void>.delayed(Duration.zero);
    } else {
      onProgress?.call('Reading Excel workbook...', 0, 1);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final bytes = await File(filePath).readAsBytes();
      excel = _safeDecodeExcel(bytes);
    }
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final dev = DeviceInfoUtils.deviceId;

    // Detect active sheet month/year from INVENTORY DATA header (e.g. "OPENING Stock DEC-2026")
    var sheetYear = DateTime.now().year;
    var sheetMonth = DateTime.now().month;
    const monthMap = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    for (final entry in excel.tables.entries) {
      if (entry.key.toLowerCase().contains('inventory')) {
        for (final row in entry.value.rows.take(4)) {
          for (final c in row) {
            final txt = (c?.value?.toString() ?? '').toLowerCase();
            final m = RegExp(r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s\-_,]+(\d{4})').firstMatch(txt);
            if (m != null) {
              sheetMonth = monthMap[m.group(1)!] ?? sheetMonth;
              sheetYear = int.tryParse(m.group(2)!) ?? sheetYear;
            }
          }
        }
      }
    }

    // Pre-read Diwali 2025 & 2026 prices from `sku name` sheet if present!
    final price25Map = <String, double>{};
    final price26Map = <String, double>{};
    for (final entry in excel.tables.entries) {
      if (entry.key.trim().toLowerCase().contains('sku name')) {
        final pRows = entry.value.rows;
        if (pRows.length <= 1) continue;
        final hIdx = _findHeaderRow(pRows, 'sku');
        final h = pRows[hIdx].map((c) => (c?.value?.toString() ?? '').trim().toLowerCase()).toList();
        final iSku = h.indexWhere((x) => x.contains('sku'));
        final i25 = h.indexWhere((x) => x.contains('2025'));
        final i26 = h.indexWhere((x) => x.contains('2026'));
        if (iSku < 0) continue;
        for (var r = hIdx + 1; r < pRows.length; r++) {
          final sku = _cellStr(pRows[r], iSku).toUpperCase();
          if (sku.isEmpty) continue;
          if (i25 >= 0) price25Map[sku] = _cellDouble(pRows[r], i25);
          if (i26 >= 0) price26Map[sku] = _cellDouble(pRows[r], i26);
        }
      }
    }

    // Pre-calculate total rows across recognized sheets for exact progress bar.
    var totalRows = 0;
    for (final entry in excel.tables.entries) {
      final name = entry.key.trim().toLowerCase();
      final rows = entry.value.rows;
      if (rows.length <= 1) continue;
      if (name.contains('inventory') ||
          name.contains('fresh inward') ||
          name.contains('return inward') ||
          name.contains('outward') ||
          name.contains('portal sale') ||
          name.contains('silai') ||
          name.contains('emb')) {
        final headerIdx = _findHeaderRow(rows, 'sku');
        if (headerIdx + 1 < rows.length) {
          totalRows += rows.length - (headerIdx + 1);
        }
      }
    }
    if (totalRows <= 0) totalRows = 1;
    var processedRows = 0;
    onProgress?.call('Preparing $totalRows rows...', 0, totalRows);
    await Future<void>.delayed(Duration.zero);

    Future<void> tick(String sheetName) async {
      processedRows++;
      if (processedRows == 1 || processedRows % 25 == 0 || processedRows >= totalRows) {
        onProgress?.call('Importing $sheetName...', processedRows, totalRows);
        await Future<void>.delayed(Duration.zero);
      }
    }

    final existingSkuRows = await db.query(SkuItem.tableName);
    final skuUuidMap = <String, String>{
      for (final r in existingSkuRows)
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

    int skuCount = 0, freshCount = 0, retCount = 0, saleCount = 0;
    int silaiCount = 0, silaiLotCount = 0, embCount = 0, skippedCount = 0;

    await db.transaction((txn) async {
      var batch = txn.batch();
      var batchOps = 0;

      Future<void> flushBatch() async {
        if (batchOps > 0) {
          await batch.commit(noResult: true);
          batch = txn.batch();
          batchOps = 0;
        }
      }

      Future<void> qInsert(
        String table,
        Map<String, Object?> values, {
        ConflictAlgorithm? conflictAlgorithm,
      }) async {
        batch.insert(table, values, conflictAlgorithm: conflictAlgorithm);
        batchOps++;
        if (batchOps >= 400) {
          await flushBatch();
        }
      }

      for (final entry in excel.tables.entries) {
        final name = entry.key.trim().toLowerCase();
        final rows = entry.value.rows;
        if (rows.length <= 1) continue;

        final headerIdx = _findHeaderRow(rows, 'sku');
        if (headerIdx + 1 >= rows.length) continue;
        final headers = rows[headerIdx]
            .map((c) => (c?.value?.toString() ?? '').trim().toLowerCase())
            .toList();

        int colOf(List<String> keys) {
          for (final k in keys) {
            final idx = headers.indexWhere((h) => h.contains(k));
            if (idx >= 0) return idx;
          }
          return -1;
        }

        if (name.contains('inventory')) {
          final iSku = colOf(['sku']);
          final iOpen = colOf(['opening']);
          final iFab = colOf(['fabric']);
          final iWork = colOf(['work']);
          final iSilai = colOf(['silai lead']);
          final iP25 = colOf(['2025']);
          final iP26 = colOf(['2026']);
          if (iSku < 0) continue;

          for (var r = headerIdx + 1; r < rows.length; r++) {
            await tick(entry.key);
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') {
              skippedCount++;
              continue;
            }
            final existingUuid = skuUuidMap[sku];
            if (existingUuid != null && mode == ImportConflictMode.skipDuplicates) {
              skippedCount++;
              continue;
            }
            final itemUuid = existingUuid ?? _uuid.v4();
            skuUuidMap[sku] = itemUuid;
            await qInsert(
              SkuItem.tableName,
              SkuItem(
                skuUuid: itemUuid,
                skuCode: sku,
                openingStock: _cellInt(row, iOpen),
                fabricLeadDays: _cellInt(row, iFab, fallback: 10),
                workLeadDays: _cellInt(row, iWork, fallback: 10),
                silaiLeadDays: _cellInt(row, iSilai, fallback: 10),
                price2025Paise: MoneyUtils.rupeesToPaise(
                  iP25 >= 0 ? _cellDouble(row, iP25) : (price25Map[sku] ?? 0),
                ),
                price2026Paise: MoneyUtils.rupeesToPaise(
                  iP26 >= 0 ? _cellDouble(row, iP26) : (price26Map[sku] ?? 0),
                ),
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            skuCount++;
          }
        } else if (name.contains('fresh inward') || name.contains('return inward')) {
          final isFresh = name.contains('fresh');
          final type = isFresh ? 'fresh_inward' : 'return_inward';
          final iDate = colOf(['date']);
          final iSku = colOf(['sku']);
          final iQty = colOf(['quantity', 'qty']);
          final iNote = colOf(['note', 'remark']);

          // Detect horizontal reference-Excel matrix format (Day columns 1..31!)
          final dayCols = <({int col, int day})>[];
          for (var c = 0; c < headers.length; c++) {
            final numVal = double.tryParse(headers[c]);
            if (numVal != null && numVal >= 1 && numVal <= 31 && numVal == numVal.roundToDouble()) {
              dayCols.add((col: c, day: numVal.toInt()));
            }
          }

          if (iSku >= 0 && dayCols.length >= 10) {
            // Horizontal matrix import (exact match: Fresh 1939, Return 1422!)
            for (var r = headerIdx + 1; r < rows.length; r++) {
              await tick(entry.key);
              final sku = _cellStr(rows[r], iSku).toUpperCase();
              if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') continue;
              for (final dc in dayCols) {
                final qty = _cellInt(rows[r], dc.col);
                if (qty <= 0) continue;
                final dt =
                    '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-${dc.day.toString().padLeft(2, "0")}';
                final key = '$dt|$sku|$type|$qty';
                if (movKeys.contains(key)) {
                  skippedCount++;
                  continue;
                }
                movKeys.add(key);
                await qInsert(
                  StockMovement.tableName,
                  StockMovement(
                    movementUuid: _uuid.v4(),
                    movementDate: dt,
                    skuCode: sku,
                    movementType: type,
                    qty: qty,
                    notes: 'Excel Matrix Import',
                    deviceId: dev,
                    createdAt: now,
                    updatedAt: now,
                  ).toMap(),
                );
                if (isFresh) {
                  freshCount++;
                } else {
                  retCount++;
                }
              }
            }
            continue;
          }

          if (iSku < 0 || iQty < 0) continue;

          for (var r = headerIdx + 1; r < rows.length; r++) {
            await tick(entry.key);
            final sku = _cellStr(rows[r], iSku).toUpperCase();
            final qty = _cellInt(rows[r], iQty);
            if (sku.isEmpty || qty <= 0) {
              skippedCount++;
              continue;
            }
            final dt = _normDate(_cellStr(rows[r], iDate));
            final key = '$dt|$sku|$type|$qty';
            if (movKeys.contains(key)) {
              skippedCount++;
              continue;
            }
            movKeys.add(key);
            await qInsert(
              StockMovement.tableName,
              StockMovement(
                movementUuid: _uuid.v4(),
                movementDate: dt,
                skuCode: sku,
                movementType: type,
                qty: qty,
                notes: _cellStr(rows[r], iNote),
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
            );
            if (isFresh) {
              freshCount++;
            } else {
              retCount++;
            }
          }
        } else if (name.contains('outward') || name.contains('portal sale')) {
          final iDate = colOf(['date']);
          final iSku = colOf(['sku']);
          final iCh = colOf(['channel']);
          final iQty = colOf(['quantity', 'qty']);

          // Detect 3-row horizontal reference-Excel portal sales matrix!
          if (iSku >= 0 && iQty < 0 && headerIdx >= 1 && headers.length > iSku + 5) {
            final dateRow = rows[0];
            var dayBlockIndex = 0;
            String activeDate =
                '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-01';
            final chCols = <({int col, String date, String channel})>[];
            for (var c = iSku + 1; c < headers.length; c++) {
              final cellVal = c < dateRow.length ? dateRow[c]?.value : null;
              bool parsedDateHere = false;
              if (cellVal is DateCellValue) {
                activeDate =
                    '${cellVal.year.toString().padLeft(4, "0")}-${cellVal.month.toString().padLeft(2, "0")}-${cellVal.day.toString().padLeft(2, "0")}';
                parsedDateHere = true;
              } else if (cellVal is DateTimeCellValue) {
                activeDate =
                    '${cellVal.year.toString().padLeft(4, "0")}-${cellVal.month.toString().padLeft(2, "0")}-${cellVal.day.toString().padLeft(2, "0")}';
                parsedDateHere = true;
              } else if (cellVal is IntCellValue || cellVal is DoubleCellValue) {
                final serial = cellVal is IntCellValue
                    ? cellVal.value
                    : (cellVal as DoubleCellValue).value.round();
                if (serial >= 40000 && serial <= 65000) {
                  final dt = DateTime(1899, 12, 30).add(Duration(days: serial));
                  activeDate = AppDateUtils.toIsoDate(dt);
                  parsedDateHere = true;
                }
              } else {
                final rawDate = _cellStr(dateRow, c);
                if (rawDate.isNotEmpty) {
                  final serial = int.tryParse(rawDate);
                  if (serial != null && serial >= 40000 && serial <= 65000) {
                    final dt = DateTime(1899, 12, 30).add(Duration(days: serial));
                    activeDate = AppDateUtils.toIsoDate(dt);
                    parsedDateHere = true;
                  } else {
                    final parsed = DateTime.tryParse(rawDate);
                    if (parsed != null) {
                      activeDate = AppDateUtils.toIsoDate(parsed);
                      parsedDateHere = true;
                    } else {
                      final mIso = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(rawDate);
                      if (mIso != null) {
                        activeDate = mIso.group(1)!;
                        parsedDateHere = true;
                      }
                    }
                  }
                }
              }
              final chName = _cellStr(rows[headerIdx], c).trim();
              if (chName.isEmpty) continue;
              if (chName.toLowerCase().contains('total')) {
                // Advance fallback date to next day block after each "total sales" column!
                dayBlockIndex++;
                final nextDay = dayBlockIndex + 1;
                if (nextDay <= 31 && !parsedDateHere) {
                  activeDate =
                      '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-${nextDay.toString().padLeft(2, "0")}';
                }
                continue;
              }
              chCols.add((col: c, date: activeDate, channel: chName));
            }
            for (var r = headerIdx + 1; r < rows.length; r++) {
              await tick(entry.key);
              final sku = _cellStr(rows[r], iSku).toUpperCase();
              if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') continue;
              for (final cc in chCols) {
                final qty = _cellInt(rows[r], cc.col);
                if (qty <= 0) continue;
                final key = '${cc.date}|$sku|${cc.channel}|$qty';
                if (saleKeys.contains(key)) {
                  skippedCount++;
                  continue;
                }
                saleKeys.add(key);
                await qInsert(
                  PortalSale.tableName,
                  PortalSale(
                    saleUuid: _uuid.v4(),
                    saleDate: cc.date,
                    skuCode: sku,
                    channel: cc.channel,
                    qty: qty,
                    deviceId: dev,
                    createdAt: now,
                    updatedAt: now,
                  ).toMap(),
                );
                saleCount++;
              }
            }
            continue;
          }

          if (iSku < 0 || iQty < 0) continue;

          for (var r = headerIdx + 1; r < rows.length; r++) {
            await tick(entry.key);
            final sku = _cellStr(rows[r], iSku).toUpperCase();
            final qty = _cellInt(rows[r], iQty);
            if (sku.isEmpty || qty <= 0) {
              skippedCount++;
              continue;
            }
            final dt = _normDate(_cellStr(rows[r], iDate));
            final ch = _cellStr(rows[r], iCh).isEmpty ? 'Offline' : _cellStr(rows[r], iCh);
            final key = '$dt|$sku|$ch|$qty';
            if (saleKeys.contains(key)) {
              skippedCount++;
              continue;
            }
            saleKeys.add(key);
            await qInsert(
              PortalSale.tableName,
              PortalSale(
                saleUuid: _uuid.v4(),
                saleDate: dt,
                skuCode: sku,
                channel: ch,
                qty: qty,
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
            );
            saleCount++;
          }
        } else if (name.contains('silai')) {
          final iProDate = colOf(['pro date']);
          final iGivenDate = colOf(['given date', 'given to party']);
          final iProNo = colOf(['pro no']);
          final iParty = colOf(['party']);
          final iPrio = colOf(['priority']);
          final iTime = colOf(['timeline']);
          // Use LAST exact 'sku' column so we grab Col K (real rows), NOT Col A (summary table)!
          final lastSku = headers.lastIndexWhere((h) => h == 'sku');
          final iSku = lastSku >= 0 ? lastSku : colOf(['sku']);
          final iQty = colOf(['given qty', 'qty']);
          final iRecv = colOf(['total received', 'received']);
          final iLastLotDate = colOf(['last lot date']);
          final iRep = colOf(['repair']);
          final iNotes = colOf(['note', 'remark']);
          if (iSku < 0 || iQty < 0) continue;

          // Detect ALL LOT N / DATE N column pairs (reference Excel has up to 22 lots!)
          final lotCols = <({int lotNo, int qtyCol, int dateCol})>[];
          for (var c = 0; c < headers.length; c++) {
            final m = RegExp(r'^lot\s*(\d+)$').firstMatch(headers[c]);
            if (m != null) {
              final lNo = int.tryParse(m.group(1)!) ?? (lotCols.length + 1);
              final dCol = (c + 1 < headers.length && headers[c + 1].contains('date')) ? c + 1 : -1;
              lotCols.add((lotNo: lNo, qtyCol: c, dateCol: dCol));
            }
          }

          for (var r = headerIdx + 1; r < rows.length; r++) {
            await tick(entry.key);
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final qty = _cellInt(row, iQty);
            if (sku.isEmpty || qty <= 0) {
              skippedCount++;
              continue;
            }
            final proD = _normDate(_cellStr(row, iProDate));
            final proNo = _cellStr(row, iProNo).isEmpty ? 'IMP' : _cellStr(row, iProNo);
            final key = '$proD|$proNo|$sku|$qty';
            if (silaiKeys.contains(key)) {
              skippedCount++;
              continue;
            }
            silaiKeys.add(key);

            final silaiId = _uuid.v4();
            await qInsert(
              SilaiProgram.tableName,
              SilaiProgram(
                silaiUuid: silaiId,
                proDate: proD,
                proNo: proNo,
                partyName: _cellStr(row, iParty).isEmpty ? 'Party' : _cellStr(row, iParty),
                priority: _cellStr(row, iPrio).isEmpty ? 'Medium' : _cellStr(row, iPrio),
                timelineDays: _cellInt(row, iTime, fallback: 7),
                skuCode: sku,
                givenDate: iGivenDate >= 0 ? _normDate(_cellStr(row, iGivenDate)) : proD,
                qty: qty,
                repairingQty: _cellInt(row, iRep),
                notes: _cellStr(row, iNotes),
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
            );
            silaiCount++;

            if (lotCols.isNotEmpty) {
              var importedLots = 0;
              for (final lc in lotCols) {
                final lQty = _cellInt(row, lc.qtyCol);
                if (lQty <= 0) continue;
                final rawDate = lc.dateCol >= 0 ? _cellStr(row, lc.dateCol) : '';
                final lDate = rawDate.isNotEmpty ? _normDate(rawDate) : proD;
                await qInsert(
                  SilaiLot.tableName,
                  SilaiLot(
                    lotUuid: _uuid.v4(),
                    silaiUuid: silaiId,
                    lotNo: lc.lotNo,
                    receivedQty: lQty,
                    receivedDate: lDate,
                    deviceId: dev,
                    createdAt: now,
                    updatedAt: now,
                  ).toMap(),
                );
                silaiLotCount++;
                importedLots++;
              }
              if (importedLots == 0 && iRecv >= 0) {
                final recvQty = _cellInt(row, iRecv);
                if (recvQty > 0) {
                  await qInsert(
                    SilaiLot.tableName,
                    SilaiLot(
                      lotUuid: _uuid.v4(),
                      silaiUuid: silaiId,
                      lotNo: 1,
                      receivedQty: recvQty,
                      receivedDate: iLastLotDate >= 0 && _cellStr(row, iLastLotDate).isNotEmpty
                          ? _normDate(_cellStr(row, iLastLotDate))
                          : proD,
                      deviceId: dev,
                      createdAt: now,
                      updatedAt: now,
                    ).toMap(),
                  );
                  silaiLotCount++;
                }
              }
            } else {
              final recvQty = _cellInt(row, iRecv);
              if (recvQty > 0) {
                final lotDate = iLastLotDate >= 0 && _cellStr(row, iLastLotDate).isNotEmpty
                    ? _normDate(_cellStr(row, iLastLotDate))
                    : proD;
                await qInsert(
                  SilaiLot.tableName,
                  SilaiLot(
                    lotUuid: _uuid.v4(),
                    silaiUuid: silaiId,
                    lotNo: 1,
                    receivedQty: recvQty,
                    receivedDate: lotDate,
                    deviceId: dev,
                    createdAt: now,
                    updatedAt: now,
                  ).toMap(),
                );
                silaiLotCount++;
              }
            }
          }
        } else if (name.contains('emb')) {
          final iDate = colOf(['issue date', 'date']);
          final iCh = colOf(['challan', 'c.h', 'ch no']);
          final iPo = colOf(['po', 'p.o']);
          final iCol = colOf(['colour', 'color']);
          // In reference Excel, Col E (right after ISSUE DATE / before COLOUR) is blank-header SKU!
          final blankSku = (iDate >= 0 && iDate + 1 < headers.length && headers[iDate + 1].isEmpty)
              ? iDate + 1
              : (iCol > 0 && headers[iCol - 1].isEmpty ? iCol - 1 : -1);
          final iSku = blankSku >= 0 ? blankSku : colOf(['sku']);
          final iPart = colOf(['part']);
          final iIssue = colOf(['issue piece', 'issue qty']);
          final iRecv = colOf(['received', 'recived']);
          final iRem = colOf(['remark', 'note']);
          if (iSku < 0 || iIssue < 0) continue;

          for (var r = headerIdx + 1; r < rows.length; r++) {
            await tick(entry.key);
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final iss = _cellInt(row, iIssue);
            if (sku.isEmpty || iss <= 0) {
              skippedCount++;
              continue;
            }
            final dt = _normDate(_cellStr(row, iDate));
            final ch = _cellStr(row, iCh).isEmpty ? 'CH-IMP' : _cellStr(row, iCh);
            final key = '$dt|$ch|$sku|$iss';
            if (embKeys.contains(key)) {
              skippedCount++;
              continue;
            }
            embKeys.add(key);

            final recv = _cellInt(row, iRecv);
            await qInsert(
              EmbProgram.tableName,
              EmbProgram(
                embUuid: _uuid.v4(),
                issueChallanNo: ch,
                poNo: _cellStr(row, iPo),
                issueDate: dt,
                skuCode: sku,
                colour: _cellStr(row, iCol),
                part: _cellStr(row, iPart).isEmpty ? 'SUIT' : _cellStr(row, iPart),
                issueQty: iss,
                receivedQty: recv,
                status: (iss - recv) <= 0 ? 'DONE' : 'PENDING',
                remark: _cellStr(row, iRem),
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
            );
            embCount++;
          }
        } else if (name == 'checking' || name == 'in press') {
          final stage = name == 'checking' ? 'CHECKING' : 'PRESS';
          final iSku = colOf(['sku']);
          final iParty = colOf(['given to party', 'party']);
          final iCh = colOf(['challan', 'c.h']);
          final iTot = colOf(['total pis', 'total pcs', 'total']);
          final iPend = colOf(['pending']);
          if (iSku < 0 || iTot < 0) continue;

          // Load existing Checking/Press keys to stay duplicate-safe
          final cpExisting = await db.query(CheckingPressService.tableName, where: 'is_deleted = 0');
          final cpKeys = <String>{
            for (final r in cpExisting)
              '${r['stage']}|${r['challan_no']}|${(r['sku_code'] as String).toUpperCase()}|${r['total_qty']}',
          };

          // Detect LOT columns for Checking sheet
          final lotCols = <int>[];
          for (var c = 0; c < headers.length; c++) {
            if (RegExp(r'^lot\s*\d+$').hasMatch(headers[c])) lotCols.add(c);
          }

          for (var r = headerIdx + 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final tot = _cellInt(row, iTot);
            if (sku.isEmpty || tot <= 0) continue;

            final ch = iCh >= 0 && _cellStr(row, iCh).isNotEmpty ? _cellStr(row, iCh) : 'CH';
            final key = '$stage|$ch|$sku|$tot';
            if (cpKeys.contains(key)) {
              skippedCount++;
              continue;
            }
            cpKeys.add(key);

            var recv = 0;
            if (lotCols.isNotEmpty) {
              for (final lc in lotCols) {
                recv += _cellInt(row, lc);
              }
            } else if (iPend >= 0) {
              final pend = _cellInt(row, iPend);
              recv = tot > pend ? (tot - pend) : 0;
            }

            await qInsert(
              CheckingPressService.tableName,
              CheckingPressItem(
                itemUuid: _uuid.v4(),
                stage: stage,
                issueDate: AppDateUtils.toIsoDate(DateTime.now()),
                challanNo: ch,
                partyName: iParty >= 0 && _cellStr(row, iParty).isNotEmpty
                    ? _cellStr(row, iParty)
                    : 'Party',
                skuCode: sku,
                totalQty: tot,
                receivedQty: recv,
                status: (tot - recv) <= 0 ? 'DONE' : 'PENDING',
                notes: 'Excel Import ($stage)',
                deviceId: dev,
                createdAt: now,
                updatedAt: now,
              ).toMap(),
            );
          }
        }
      }
      await flushBatch();
    });

    onProgress?.call('Completed!', totalRows, totalRows);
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
