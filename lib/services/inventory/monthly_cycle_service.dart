import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../export/report_export_service.dart';

class MonthlyPeriodSummary {
  final String periodKey; // e.g. '2026-12'
  final String periodLabel; // e.g. 'Dec, 2026'
  final int year;
  final int month;
  final int skuCount;
  final int openingStock;
  final int freshInward;
  final int returnInward;
  final int outwardSale;
  final int closingStock;
  final int silaiPending;
  final int embPending;
  final int valuation2026Paise;
  final String closedAt;

  const MonthlyPeriodSummary({
    required this.periodKey,
    required this.periodLabel,
    required this.year,
    required this.month,
    required this.skuCount,
    required this.openingStock,
    required this.freshInward,
    required this.returnInward,
    required this.outwardSale,
    required this.closingStock,
    required this.silaiPending,
    required this.embPending,
    required this.valuation2026Paise,
    required this.closedAt,
  });
}

class MonthlySkuSnapshot {
  final String periodKey;
  final String periodLabel;
  final String skuCode;
  final int openingStock;
  final int freshInward;
  final int returnInward;
  final int outwardSale;
  final int closingStock;
  final int silaiPending;
  final int embPending;
  final int valuation2026Paise;

  const MonthlySkuSnapshot({
    required this.periodKey,
    required this.periodLabel,
    required this.skuCode,
    required this.openingStock,
    required this.freshInward,
    required this.returnInward,
    required this.outwardSale,
    required this.closingStock,
    required this.silaiPending,
    required this.embPending,
    required this.valuation2026Paise,
  });
}

/// Manages Monthly Closing Cycles & Year-Wise Historical Sheets:
/// - `Dec, 2026` closing Office Inventory automatically becomes
///   `Jan, 2027` Opening Stock!
/// - Saves immutable snapshot inside SQLite `monthly_stock_snapshots`
/// - Exports a styled monthly `.xlsx` workbook into `OM_MAVTAR_Backups/Monthly_Sheets/YYYY/`
class MonthlyCycleService {
  MonthlyCycleService._();
  static final MonthlyCycleService instance = MonthlyCycleService._();

  final _stockRepo = StockRepository();
  final _uuid = const Uuid();

  static const List<String> _monthsShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String formatPeriodKey(int year, int month) =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// Formats month as requested: e.g. **`Dec, 2026`**, **`Jan, 2027`**.
  static String formatPeriodLabel(int year, int month) {
    final safeMonth = month.clamp(1, 12);
    return '${_monthsShort[safeMonth - 1]}, $year';
  }

  /// Next month rollover helper: `(2026, 12)` -> `(2027, 1)`.
  static ({int year, int month}) nextMonth(int year, int month) {
    if (month >= 12) return (year: year + 1, month: 1);
    return (year: year, month: month + 1);
  }

  /// Closes [year]-[month]:
  /// 1. Snapshots every SKU's Opening / Fresh / Return / Outward / Closing Office Inventory.
  /// 2. Updates every SKU's `opening_stock` = that month's Closing `officeInventory`
  ///    so next month starts seamlessly with the exact carried-forward balance!
  /// 3. Saves a reference-styled Excel backup inside `OM_MAVTAR_Backups/Monthly_Sheets/<year>/`.
  Future<({MonthlyPeriodSummary summary, File? backupExcel})> closeMonthAndRollover({
    required int year,
    required int month,
  }) async {
    final lastDay = DateTime(year, month + 1, 0);
    final periodKey = formatPeriodKey(year, month);
    final periodLabel = formatPeriodLabel(year, month);
    final closedAt = AppDateUtils.nowIsoUtc();

    final rows = await _stockRepo.getInventoryDashboard(asOf: lastDay);
    final db = await AppDatabase.instance.database;

    int sumOpen = 0, sumFresh = 0, sumRet = 0, sumOut = 0, sumClose = 0;
    int sumSilai = 0, sumEmb = 0, sumVal = 0;

    await db.transaction((txn) async {
      for (final r in rows) {
        sumOpen += r.sku.openingStock;
        sumFresh += r.freshInward;
        sumRet += r.returnInward;
        sumOut += r.currentMonthOutward;
        sumClose += r.officeInventory;
        sumSilai += r.silaiPending;
        sumEmb += r.embPending;
        sumVal += r.valuation2026Paise;

        await txn.insert(
          'monthly_stock_snapshots',
          {
            'snapshot_uuid': _uuid.v4(),
            'period_key': periodKey,
            'period_label': periodLabel,
            'year': year,
            'month': month,
            'sku_code': r.sku.skuCode,
            'opening_stock': r.sku.openingStock,
            'fresh_inward': r.freshInward,
            'return_inward': r.returnInward,
            'outward_sale': r.currentMonthOutward,
            'closing_stock': r.officeInventory,
            'silai_pending': r.silaiPending,
            'emb_pending': r.embPending,
            'valuation_2026_paise': r.valuation2026Paise,
            'closed_at': closedAt,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        // Carry forward: Closing Office Inventory -> Next Month Opening Stock!
        await txn.update(
          SkuItem.tableName,
          {
            SkuItem.colOpeningStock: r.officeInventory,
            SkuItem.colUpdatedAt: closedAt,
          },
          where: '${SkuItem.colUuid} = ?',
          whereArgs: [r.sku.skuUuid],
        );
      }
    });

    final summary = MonthlyPeriodSummary(
      periodKey: periodKey,
      periodLabel: periodLabel,
      year: year,
      month: month,
      skuCount: rows.length,
      openingStock: sumOpen,
      freshInward: sumFresh,
      returnInward: sumRet,
      outwardSale: sumOut,
      closingStock: sumClose,
      silaiPending: sumSilai,
      embPending: sumEmb,
      valuation2026Paise: sumVal,
      closedAt: closedAt,
    );

    // Save uninstall-safe monthly Excel copy automatically.
    File? backupFile;
    try {
      final extDir = await AppDatabase.instance.getExternalBackupDir();
      final yearDir = Directory(p.join(extDir.path, 'Monthly_Sheets', '$year'));
      if (!await yearDir.exists()) await yearDir.create(recursive: true);
      final sheetData = await _buildSnapshotExcelData(periodKey, periodLabel);
      final generated = await ReportExportService.instance.exportMultiSheetExcel(
        baseName: 'OM_MAVTAR_STOCK_${periodLabel.replaceAll(', ', '_')}',
        useSaveDialog: false,
        sheets: [sheetData],
      );
      if (generated != null) {
        backupFile = await generated.copy(
          p.join(yearDir.path, 'OM_MAVTAR_STOCK_${periodLabel.replaceAll(', ', '_')}.xlsx'),
        );
      }
    } catch (_) {
      // Safe fallback if disk path is unavailable.
    }

    return (summary: summary, backupExcel: backupFile);
  }

  Future<List<MonthlyPeriodSummary>> getAllPeriodSummaries({int? yearFilter}) async {
    final db = await AppDatabase.instance.database;
    final where = yearFilter == null ? '' : 'WHERE year = ?';
    final args = yearFilter == null ? <Object?>[] : <Object?>[yearFilter];

    final rows = await db.rawQuery('''
      SELECT
        period_key,
        period_label,
        year,
        month,
        COUNT(*) AS sku_count,
        SUM(opening_stock) AS sum_open,
        SUM(fresh_inward) AS sum_fresh,
        SUM(return_inward) AS sum_ret,
        SUM(outward_sale) AS sum_out,
        SUM(closing_stock) AS sum_close,
        SUM(silai_pending) AS sum_silai,
        SUM(emb_pending) AS sum_emb,
        SUM(valuation_2026_paise) AS sum_val,
        MAX(closed_at) AS closed_at
      FROM monthly_stock_snapshots
      $where
      GROUP BY period_key, period_label, year, month
      ORDER BY year DESC, month DESC
    ''', args);

    return rows.map((r) {
      return MonthlyPeriodSummary(
        periodKey: r['period_key'] as String,
        periodLabel: r['period_label'] as String,
        year: (r['year'] as num).toInt(),
        month: (r['month'] as num).toInt(),
        skuCount: (r['sku_count'] as num).toInt(),
        openingStock: (r['sum_open'] as num?)?.toInt() ?? 0,
        freshInward: (r['sum_fresh'] as num?)?.toInt() ?? 0,
        returnInward: (r['sum_ret'] as num?)?.toInt() ?? 0,
        outwardSale: (r['sum_out'] as num?)?.toInt() ?? 0,
        closingStock: (r['sum_close'] as num?)?.toInt() ?? 0,
        silaiPending: (r['sum_silai'] as num?)?.toInt() ?? 0,
        embPending: (r['sum_emb'] as num?)?.toInt() ?? 0,
        valuation2026Paise: (r['sum_val'] as num?)?.toInt() ?? 0,
        closedAt: (r['closed_at'] as String?) ?? '',
      );
    }).toList();
  }

  Future<List<int>> getAvailableYears() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT year FROM monthly_stock_snapshots ORDER BY year DESC',
    );
    final years = rows.map((r) => (r['year'] as num).toInt()).toList();
    final currentYear = DateTime.now().year;
    if (!years.contains(currentYear)) years.insert(0, currentYear);
    return years;
  }

  Future<List<MonthlySkuSnapshot>> getSnapshotsForPeriod(String periodKey) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'monthly_stock_snapshots',
      where: 'period_key = ?',
      whereArgs: [periodKey],
      orderBy: 'sku_code ASC',
    );
    return rows.map((r) {
      return MonthlySkuSnapshot(
        periodKey: r['period_key'] as String,
        periodLabel: r['period_label'] as String,
        skuCode: r['sku_code'] as String,
        openingStock: (r['opening_stock'] as num?)?.toInt() ?? 0,
        freshInward: (r['fresh_inward'] as num?)?.toInt() ?? 0,
        returnInward: (r['return_inward'] as num?)?.toInt() ?? 0,
        outwardSale: (r['outward_sale'] as num?)?.toInt() ?? 0,
        closingStock: (r['closing_stock'] as num?)?.toInt() ?? 0,
        silaiPending: (r['silai_pending'] as num?)?.toInt() ?? 0,
        embPending: (r['emb_pending'] as num?)?.toInt() ?? 0,
        valuation2026Paise: (r['valuation_2026_paise'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  Future<ExcelSheetData> _buildSnapshotExcelData(
    String periodKey,
    String periodLabel,
  ) async {
    final list = await getSnapshotsForPeriod(periodKey);
    return ExcelSheetData(
      sheetName: periodLabel, // e.g. 'Dec, 2026'
      totalRow: [
        'TOTAL ($periodLabel)',
        '${list.fold<int>(0, (s, x) => s + x.openingStock)}',
        '${list.fold<int>(0, (s, x) => s + x.freshInward)}',
        '${list.fold<int>(0, (s, x) => s + x.returnInward)}',
        '${list.fold<int>(0, (s, x) => s + x.outwardSale)}',
        '${list.fold<int>(0, (s, x) => s + x.closingStock)}',
        '${list.fold<int>(0, (s, x) => s + x.silaiPending)}',
        '${list.fold<int>(0, (s, x) => s + x.embPending)}',
        MoneyUtils.paiseToRupees(list.fold<int>(0, (s, x) => s + x.valuation2026Paise)).toStringAsFixed(2),
      ],
      headerBgHexes: const [
        '#EFEFEF',
        '#B4A7D6',
        '#CFE2F3',
        '#FCE5CD',
        '#FCE5CD',
        '#38761D',
        '#FFFF00',
        '#FFFF00',
        '#D9EAD3',
      ],
      headerFgHexes: const [
        '#000000', '#000000', '#000000', '#000000', '#000000',
        '#FFFFFF',
        '#000000', '#000000', '#000000',
      ],
      cellBgHexes: list.map((x) {
        final bg = List<String?>.filled(9, null);
        bg[1] = '#38761D';
        bg[2] = '#CFE2F3';
        bg[3] = '#FCE5CD';
        bg[4] = '#FCE5CD';
        bg[5] = x.closingStock <= 0 ? '#FF0000' : '#38761D';
        if (x.silaiPending > 0) bg[6] = '#FFF2CC';
        if (x.embPending > 0) bg[7] = '#FFF2CC';
        return bg;
      }).toList(),
      cellFgHexes: list.map((x) {
        final fg = List<String?>.filled(9, '#0F172A');
        fg[1] = '#FFFFFF';
        fg[5] = '#FFFFFF';
        return fg;
      }).toList(),
      headers: const [
        'SKU',
        'OPENING STOCK',
        'Fresh Inward',
        'Return Inward',
        'OUTWARD',
        'Office INVENTORY',
        'SILAY PENDING',
        'EMB Pending',
        'Valuation 2026',
      ],
      rows: list
          .map((x) => [
                x.skuCode,
                '${x.openingStock}',
                '${x.freshInward}',
                '${x.returnInward}',
                '${x.outwardSale}',
                '${x.closingStock}',
                '${x.silaiPending}',
                '${x.embPending}',
                MoneyUtils.paiseToRupees(x.valuation2026Paise).toStringAsFixed(2),
              ])
          .toList(),
    );
  }

  /// Updates a single SKU's closed month snapshot AND **automatically cascades**
  /// the new `closing_stock` forward to every subsequent closed month AND to
  /// the live current month's `skus.opening_stock`!
  ///
  /// Guarantees ZERO drift between Last Month edits and Current Month Stock Master!
  Future<({int updatedMonths, int newClosingStock})> updateSnapshotAndCascade({
    required String periodKey,
    required String skuCode,
    required int openingStock,
    required int freshInward,
    required int returnInward,
    required int outwardSale,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final safeCode = skuCode.trim().toUpperCase();

    // Look up unit price 2026 for accurate valuation recalculation.
    final skuRows = await db.query(
      SkuItem.tableName,
      columns: [SkuItem.colPrice2026Paise],
      where: '${SkuItem.colSkuCode} = ? AND ${SkuItem.colIsDeleted} = 0',
      whereArgs: [safeCode],
      limit: 1,
    );
    final unitPrice26 = skuRows.isNotEmpty
        ? ((skuRows.first[SkuItem.colPrice2026Paise] as num?)?.toInt() ?? 0)
        : 0;

    int updatedCount = 0;
    int latestClosing = openingStock + freshInward + returnInward - outwardSale;

    await db.transaction((txn) async {
      // 1. Fetch this period AND all subsequent closed periods for this SKU in ascending order.
      final chain = await txn.query(
        'monthly_stock_snapshots',
        where: 'sku_code = ? AND period_key >= ?',
        whereArgs: [safeCode, periodKey],
        orderBy: 'period_key ASC',
      );
      if (chain.isEmpty) return;

      int carryOpening = openingStock;
      for (var i = 0; i < chain.length; i++) {
        final row = chain[i];
        final key = row['period_key'] as String;
        final curOpen = i == 0 ? openingStock : carryOpening;
        final curFresh = i == 0 ? freshInward : ((row['fresh_inward'] as num?)?.toInt() ?? 0);
        final curRet = i == 0 ? returnInward : ((row['return_inward'] as num?)?.toInt() ?? 0);
        final curOut = i == 0 ? outwardSale : ((row['outward_sale'] as num?)?.toInt() ?? 0);
        final curClose = curOpen + curFresh + curRet - curOut;
        final curVal = curClose * unitPrice26;

        await txn.update(
          'monthly_stock_snapshots',
          {
            'opening_stock': curOpen,
            'fresh_inward': curFresh,
            'return_inward': curRet,
            'outward_sale': curOut,
            'closing_stock': curClose,
            'valuation_2026_paise': curVal,
            'closed_at': now,
          },
          where: 'period_key = ? AND sku_code = ?',
          whereArgs: [key, safeCode],
        );

        carryOpening = curClose;
        latestClosing = curClose;
        updatedCount++;
      }

      // 2. Sync live current month's Opening Stock on Stock Master!
      await txn.update(
        SkuItem.tableName,
        {
          SkuItem.colOpeningStock: latestClosing,
          SkuItem.colUpdatedAt: now,
        },
        where: '${SkuItem.colSkuCode} = ?',
        whereArgs: [safeCode],
      );
    });

    return (updatedMonths: updatedCount, newClosingStock: latestClosing);
  }

  /// Checks if a month period (e.g. `'2026-12'`) has already been closed.
  Future<bool> isPeriodClosed(String periodKey) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'monthly_stock_snapshots',
      columns: ['snapshot_uuid'],
      where: 'period_key = ?',
      whereArgs: [periodKey],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Opens native Save As dialog to export a COMPLETE 6-sheet reference-styled
  /// monthly workbook (`<periodLabel>`, `Return Inward`, `Fresh Inward`,
  /// `DAILY PORTAL SALES`, `silai program`, `emb`) filtered to that month!
  Future<File?> exportMonthWithSaveDialog({
    required String periodKey,
    required String periodLabel,
  }) async {
    final parts = periodKey.split('-');
    final year = parts.length == 2 ? (int.tryParse(parts[0]) ?? DateTime.now().year) : DateTime.now().year;
    final month = parts.length == 2 ? (int.tryParse(parts[1]) ?? DateTime.now().month) : DateTime.now().month;
    final range = AppDateUtils.monthRange(DateTime(year, month, 1));

    final summarySheet = await _buildSnapshotExcelData(periodKey, periodLabel);
    final returns = await _stockRepo.getMovementsForExport(
      movementType: 'return_inward',
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final fresh = await _stockRepo.getMovementsForExport(
      movementType: 'fresh_inward',
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final sales = await _stockRepo.getSalesForExport(
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final silai = (await _stockRepo.getSilaiSummaries())
        .where((s) => s.program.proDate.startsWith(periodKey))
        .toList();
    final emb = (await _stockRepo.getEmbPrograms())
        .where((e) => e.issueDate.startsWith(periodKey))
        .toList();

    return ReportExportService.instance.exportMultiSheetExcel(
      baseName: 'OM_MAVTAR_STOCK_${periodLabel.replaceAll(', ', '_')}',
      sheets: [
        summarySheet,
        ExcelSheetData(
          sheetName: 'Return Inward',
          headers: const ['Date', 'SKU', 'Quantity', 'Notes'],
          rows: returns.map((m) => [m.movementDate, m.skuCode, '${m.qty}', m.notes ?? '']).toList(),
        ),
        ExcelSheetData(
          sheetName: 'Fresh Inward',
          headers: const ['Date', 'SKU', 'Quantity', 'Notes'],
          rows: fresh.map((m) => [m.movementDate, m.skuCode, '${m.qty}', m.notes ?? '']).toList(),
        ),
        ExcelSheetData(
          sheetName: 'DAILY PORTAL SALES',
          headers: const ['Sale Date', 'SKU', 'Sales Channel', 'Quantity'],
          rows: sales.map((s) => [s.saleDate, s.skuCode, s.channel, '${s.qty}']).toList(),
        ),
        ExcelSheetData(
          sheetName: 'silai program',
          headers: const ['PRO Date', 'Given Date', 'PRO No.', 'Party Name', 'Priority', 'SKU', 'Given Qty', 'Total Received', 'Repairing Qty', 'Pending Qty', 'Notes'],
          rows: silai.map((s) => [
            s.program.proDate,
            s.program.givenDate,
            s.program.proNo,
            s.program.partyName,
            s.program.priority,
            s.program.skuCode,
            '${s.program.qty}',
            '${s.totalReceived}',
            '${s.program.repairingQty}',
            '${s.pendingQty}',
            s.program.notes ?? '',
          ]).toList(),
        ),
        ExcelSheetData(
          sheetName: 'emb',
          headers: const ['Issue Date', 'Challan No.', 'PO No.', 'SKU', 'Colour', 'Part', 'Issue Piece', 'Received Piece', 'Pending Piece', 'Status', 'Remark'],
          rows: emb.map((e) => [
            e.issueDate,
            e.issueChallanNo,
            e.poNo,
            e.skuCode,
            e.colour,
            e.part,
            '${e.issueQty}',
            '${e.receivedQty}',
            '${e.pendingQty}',
            e.status,
            e.remark ?? '',
          ]).toList(),
        ),
      ],
    );
  }
}

