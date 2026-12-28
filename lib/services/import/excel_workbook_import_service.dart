import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';

class ExcelImportReport {
  final int skus;
  final int freshInward;
  final int returnInward;
  final int outwardSales;
  final int silai;
  final int emb;
  final String fileName;

  const ExcelImportReport({
    required this.skus,
    required this.freshInward,
    required this.returnInward,
    required this.outwardSales,
    required this.silai,
    required this.emb,
    required this.fileName,
  });

  int get total => skus + freshInward + returnInward + outwardSales + silai + emb;
}

/// Interactive Excel (`.xlsx`) Workbook Importer for `Settings → Restore`.
/// Reads workbooks exported by this app OR matching the reference Excel sheet names:
/// - `INVENTORY DATA`
/// - `Fresh Inward`
/// - `Return Inward`
/// - `Outward Portal Sales`
/// - `silai program`
/// - `emb`
class ExcelWorkbookImportService {
  ExcelWorkbookImportService._();
  static final ExcelWorkbookImportService instance = ExcelWorkbookImportService._();
  final _uuid = const Uuid();

  String _cellStr(List<Data?> row, int idx) {
    if (idx < 0 || idx >= row.length) return '';
    return row[idx]?.value?.toString().trim() ?? '';
  }

  int _cellInt(List<Data?> row, int idx, {int fallback = 0}) {
    final s = _cellStr(row, idx).replaceAll(',', '');
    return double.tryParse(s)?.round() ?? fallback;
  }

  double _cellDouble(List<Data?> row, int idx, {double fallback = 0}) {
    final s = _cellStr(row, idx).replaceAll(',', '');
    return double.tryParse(s) ?? fallback;
  }

  String _normDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(trimmed)) {
      return trimmed.substring(0, 10);
    }
    final dt = DateTime.tryParse(trimmed);
    if (dt != null) return AppDateUtils.toIsoDate(dt);
    return AppDateUtils.toIsoDate(DateTime.now());
  }

  /// Opens native file picker, parses `.xlsx`, and imports all recognized sheets.
  /// Returns `null` if user cancelled the picker.
  Future<ExcelImportReport?> pickAndImportExcel() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Excel Workbook', extensions: ['xlsx']),
      ],
    );
    if (file == null) return null;

    final bytes = await File(file.path).readAsBytes();
    final excel = Excel.decodeBytes(bytes);
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final dev = DeviceInfoUtils.deviceId;

    int skuCount = 0;
    int freshCount = 0;
    int retCount = 0;
    int saleCount = 0;
    int silaiCount = 0;
    int embCount = 0;

    await db.transaction((txn) async {
      for (final entry in excel.tables.entries) {
        final name = entry.key.trim().toLowerCase();
        final rows = entry.value.rows;
        if (rows.length <= 1) continue;

        final headers = rows.first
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

          for (var r = 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            if (sku.isEmpty) continue;
            final item = SkuItem(
              skuUuid: _uuid.v4(),
              skuCode: sku,
              openingStock: _cellInt(row, iOpen),
              fabricLeadDays: _cellInt(row, iFab, fallback: 10),
              workLeadDays: _cellInt(row, iWork, fallback: 10),
              silaiLeadDays: _cellInt(row, iSilai, fallback: 10),
              price2025Paise: MoneyUtils.rupeesToPaise(_cellDouble(row, iP25)),
              price2026Paise: MoneyUtils.rupeesToPaise(_cellDouble(row, iP26)),
              deviceId: dev,
              createdAt: now,
              updatedAt: now,
            );
            await txn.insert(SkuItem.tableName, item.toMap(),
                conflictAlgorithm: ConflictAlgorithm.replace);
            skuCount++;
          }
        } else if (name.contains('fresh inward') || name.contains('return inward')) {
          final isFresh = name.contains('fresh');
          final iDate = colOf(['date']);
          final iSku = colOf(['sku']);
          final iQty = colOf(['qty', 'quantity']);
          final iNote = colOf(['note', 'remark']);
          if (iSku < 0 || iQty < 0) continue;

          for (var r = 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final qty = _cellInt(row, iQty);
            if (sku.isEmpty || qty <= 0) continue;
            final m = StockMovement(
              movementUuid: _uuid.v4(),
              movementDate: _normDate(_cellStr(row, iDate)),
              skuCode: sku,
              movementType: isFresh ? 'fresh_inward' : 'return_inward',
              qty: qty,
              notes: _cellStr(row, iNote),
              deviceId: dev,
              createdAt: now,
              updatedAt: now,
            );
            await txn.insert(StockMovement.tableName, m.toMap());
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
          final iQty = colOf(['qty', 'quantity']);
          if (iSku < 0 || iQty < 0) continue;

          for (var r = 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final qty = _cellInt(row, iQty);
            if (sku.isEmpty || qty <= 0) continue;
            final s = PortalSale(
              saleUuid: _uuid.v4(),
              saleDate: _normDate(_cellStr(row, iDate)),
              skuCode: sku,
              channel: _cellStr(row, iCh).isEmpty ? 'Offline' : _cellStr(row, iCh),
              qty: qty,
              deviceId: dev,
              createdAt: now,
              updatedAt: now,
            );
            await txn.insert(PortalSale.tableName, s.toMap());
            saleCount++;
          }
        } else if (name.contains('silai')) {
          final iProDate = colOf(['pro date']);
          final iGivenDate = colOf(['given date']);
          final iProNo = colOf(['pro no']);
          final iParty = colOf(['party']);
          final iPrio = colOf(['priority']);
          final iTime = colOf(['timeline']);
          final iSku = colOf(['sku']);
          final iQty = colOf(['given qty', 'qty']);
          final iRep = colOf(['repair']);
          final iNotes = colOf(['note', 'remark']);
          if (iSku < 0 || iQty < 0) continue;

          for (var r = 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final qty = _cellInt(row, iQty);
            if (sku.isEmpty || qty <= 0) continue;
            final proD = _normDate(_cellStr(row, iProDate));
            final pItem = SilaiProgram(
              silaiUuid: _uuid.v4(),
              proDate: proD,
              proNo: _cellStr(row, iProNo).isEmpty ? 'IMP' : _cellStr(row, iProNo),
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
            );
            await txn.insert(SilaiProgram.tableName, pItem.toMap());
            silaiCount++;
          }
        } else if (name.contains('emb')) {
          final iDate = colOf(['issue date', 'date']);
          final iCh = colOf(['challan']);
          final iPo = colOf(['po']);
          final iSku = colOf(['sku']);
          final iCol = colOf(['colour', 'color']);
          final iPart = colOf(['part']);
          final iIssue = colOf(['issue piece', 'issue qty']);
          final iRecv = colOf(['received']);
          final iRem = colOf(['remark', 'note']);
          if (iSku < 0 || iIssue < 0) continue;

          for (var r = 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            final iss = _cellInt(row, iIssue);
            if (sku.isEmpty || iss <= 0) continue;
            final recv = _cellInt(row, iRecv);
            final eItem = EmbProgram(
              embUuid: _uuid.v4(),
              issueChallanNo: _cellStr(row, iCh).isEmpty ? 'CH-IMP' : _cellStr(row, iCh),
              poNo: _cellStr(row, iPo),
              issueDate: _normDate(_cellStr(row, iDate)),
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
            );
            await txn.insert(EmbProgram.tableName, eItem.toMap());
            embCount++;
          }
        }
      }
    });

    return ExcelImportReport(
      skus: skuCount,
      freshInward: freshCount,
      returnInward: retCount,
      outwardSales: saleCount,
      silai: silaiCount,
      emb: embCount,
      fileName: file.name,
    );
  }
}

