import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../core/utils/money_utils.dart';
import '../../services/security/audit_log_service.dart';
import '../database/app_database.dart';
import '../models/models.dart';

/// Calculated row mirroring the entire `INVENTORY DATA` Excel sheet —
/// computed cleanly with zero VLOOKUP shift bugs or truncated SUM ranges.
class InventorySummaryRow {
  final SkuItem sku;
  final int freshInward;
  final int returnInward;
  final int currentMonthOutward;
  final int lastMonthSale;
  final int last30DaysSale;
  final int officeInventory;
  final double avgSalePerDay;
  final int? stockAgeDays;
  final int leadDays;
  final int silaiPending;
  final int totalSilaiProgram;
  final int embPending;
  final int totalEmbProgram;
  final double productionRequirement;
  final int valuation2025Paise;
  final int valuation2026Paise;

  const InventorySummaryRow({
    required this.sku,
    required this.freshInward,
    required this.returnInward,
    required this.currentMonthOutward,
    required this.lastMonthSale,
    required this.last30DaysSale,
    required this.officeInventory,
    required this.avgSalePerDay,
    required this.stockAgeDays,
    required this.leadDays,
    required this.silaiPending,
    required this.totalSilaiProgram,
    required this.embPending,
    required this.totalEmbProgram,
    required this.productionRequirement,
    required this.valuation2025Paise,
    required this.valuation2026Paise,
  });
}

class SilaiProgramSummary {
  final SilaiProgram program;
  final List<SilaiLot> lots;
  final int totalReceived;
  final int pendingQty;

  const SilaiProgramSummary({
    required this.program,
    required this.lots,
    required this.totalReceived,
    required this.pendingQty,
  });
}

/// Repository covering ALL 10 sheets of `OM MAVTAR STOCK-NOVEMBER-2026.xlsx`.
class StockRepository {
  final _uuid = const Uuid();

  Future<Map<String, int>> _sumMap(
    Database db,
    String sql,
    List<Object?> args,
  ) async {
    final rows = await db.rawQuery(sql, args);
    return {
      for (final r in rows)
        (r['sku_code'] as String): (r['total'] as num?)?.toInt() ?? 0,
    };
  }

  /// Computes complete `INVENTORY DATA` dashboard rows for ALL active SKUs.
  Future<List<InventorySummaryRow>> getInventoryDashboard({DateTime? asOf}) async {
    final db = await AppDatabase.instance.database;
    final now = asOf ?? DateTime.now();
    final currMonth = AppDateUtils.monthRange(now);
    final prevMonth = AppDateUtils.monthRange(DateTime(now.year, now.month - 1, 1));
    final rolling30Start = AppDateUtils.toIsoDate(now.subtract(const Duration(days: 29)));
    final todayIso = AppDateUtils.toIsoDate(now);

    final skuRows = await db.query(
      SkuItem.tableName,
      where: '${SkuItem.colIsDeleted} = 0',
      orderBy: '${SkuItem.colSkuCode} ASC',
    );
    final skus = skuRows.map(SkuItem.fromMap).toList();
    if (skus.isEmpty) return [];

    // Determine cutoff date from the latest closed month snapshot so already-closed
    // Fresh Inward, Return Inward & Outward Sale are NEVER double-counted!
    // (All raw transactions remain safely preserved for SKU Ledger & 30d sales.)
    String? lastClosedEndIso;
    try {
      final snapMax = await db.rawQuery(
        'SELECT MAX(period_key) AS max_key FROM monthly_stock_snapshots',
      );
      final maxKey = snapMax.isNotEmpty ? (snapMax.first['max_key'] as String?) : null;
      if (maxKey != null && maxKey.length == 7) {
        final parts = maxKey.split('-');
        final cy = int.tryParse(parts[0]);
        final cm = int.tryParse(parts[1]);
        if (cy != null && cm != null) {
          lastClosedEndIso = AppDateUtils.toIsoDate(DateTime(cy, cm + 1, 0));
        }
      }
    } catch (_) {
      // Safe fallback when table is empty.
    }

    final movDateClause = lastClosedEndIso != null
        ? 'AND movement_date > ? AND movement_date <= ?'
        : 'AND movement_date BETWEEN ? AND ?';
    final movDateArgs = lastClosedEndIso != null
        ? [lastClosedEndIso, todayIso]
        : [currMonth.startIso, currMonth.endIso];

    final saleDateClause = lastClosedEndIso != null
        ? 'AND sale_date > ? AND sale_date <= ?'
        : 'AND sale_date BETWEEN ? AND ?';
    final saleDateArgs = lastClosedEndIso != null
        ? [lastClosedEndIso, todayIso]
        : [currMonth.startIso, currMonth.endIso];

    final freshMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${StockMovement.tableName} '
      'WHERE is_deleted = 0 AND movement_type = ? $movDateClause '
      'GROUP BY sku_code',
      ['fresh_inward', ...movDateArgs],
    );
    final returnMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${StockMovement.tableName} '
      'WHERE is_deleted = 0 AND movement_type = ? $movDateClause '
      'GROUP BY sku_code',
      ['return_inward', ...movDateArgs],
    );
    final currSaleMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${PortalSale.tableName} '
      'WHERE is_deleted = 0 $saleDateClause GROUP BY sku_code',
      saleDateArgs,
    );
    final prevSaleMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${PortalSale.tableName} '
      'WHERE is_deleted = 0 AND sale_date BETWEEN ? AND ? GROUP BY sku_code',
      [prevMonth.startIso, prevMonth.endIso],
    );
    final last30Map = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${PortalSale.tableName} '
      'WHERE is_deleted = 0 AND sale_date BETWEEN ? AND ? GROUP BY sku_code',
      [rolling30Start, todayIso],
    );
    final silaiTotalMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(qty) AS total FROM ${SilaiProgram.tableName} '
      'WHERE is_deleted = 0 GROUP BY sku_code',
      [],
    );
    final silaiPendingMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(CASE WHEN qty - recv > 0 THEN qty - recv ELSE 0 END) AS total '
      'FROM ('
      '  SELECT p.sku_code AS sku_code, p.qty AS qty, COALESCE(SUM(l.received_qty), 0) AS recv '
      '  FROM ${SilaiProgram.tableName} p '
      '  LEFT JOIN ${SilaiLot.tableName} l ON l.silai_uuid = p.silai_uuid AND l.is_deleted = 0 '
      '  WHERE p.is_deleted = 0 '
      '  GROUP BY p.silai_uuid, p.sku_code, p.qty'
      ') GROUP BY sku_code',
      [],
    );
    final embIssueMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(issue_qty) AS total FROM ${EmbProgram.tableName} '
      'WHERE is_deleted = 0 GROUP BY sku_code',
      [],
    );
    final embRecvMap = await _sumMap(
      db,
      'SELECT sku_code, SUM(received_qty) AS total FROM ${EmbProgram.tableName} '
      'WHERE is_deleted = 0 GROUP BY sku_code',
      [],
    );

    return skus.map((sku) {
      final code = sku.skuCode;
      final fresh = freshMap[code] ?? 0;
      final ret = returnMap[code] ?? 0;
      final currOut = currSaleMap[code] ?? 0;
      final prevOut = prevSaleMap[code] ?? 0;
      final last30 = last30Map[code] ?? 0;
      final silaiTotal = silaiTotalMap[code] ?? 0;
      final silaiPend = silaiPendingMap[code] ?? 0;
      final embTotal = embIssueMap[code] ?? 0;
      final embPend = InventoryFormulas.embPending(
        issueQty: embTotal,
        receivedQty: embRecvMap[code] ?? 0,
      );
      final office = InventoryFormulas.officeInventory(
        openingStock: sku.openingStock,
        freshInward: fresh,
        returnInward: ret,
        outwardSales: currOut,
      );
      final avg = InventoryFormulas.avgSalePerDay(last30);
      final lead = InventoryFormulas.totalLeadDays(
        fabricLeadDays: sku.fabricLeadDays,
        workLeadDays: sku.workLeadDays,
        silaiLeadDays: sku.silaiLeadDays,
      );
      final age = InventoryFormulas.stockAgeDays(
        officeInventory: office,
        avgSalePerDay: avg,
      );
      final pReq = InventoryFormulas.productionRequirement(
        leadDays: lead,
        avgSalePerDay: avg,
        officeInventory: office,
        silaiPending: silaiPend,
        embPending: embPend,
      );

      return InventorySummaryRow(
        sku: sku,
        freshInward: fresh,
        returnInward: ret,
        currentMonthOutward: currOut,
        lastMonthSale: prevOut,
        last30DaysSale: last30,
        officeInventory: office,
        avgSalePerDay: avg,
        stockAgeDays: age,
        leadDays: lead,
        silaiPending: silaiPend,
        totalSilaiProgram: silaiTotal,
        embPending: embPend,
        totalEmbProgram: embTotal,
        productionRequirement: pReq,
        valuation2025Paise: InventoryFormulas.stockValuationPaise(
          stockQty: office,
          unitPricePaise: sku.price2025Paise,
        ),
        valuation2026Paise: InventoryFormulas.stockValuationPaise(
          stockQty: office,
          unitPricePaise: sku.price2026Paise,
        ),
      );
    }).toList();
  }

  Future<bool> skuCodeExists(String skuCode, {String? excludeUuid}) async {
    final db = await AppDatabase.instance.database;
    final code = skuCode.trim().toUpperCase();
    final where = excludeUuid == null
        ? '${SkuItem.colIsDeleted} = 0 AND ${SkuItem.colSkuCode} = ?'
        : '${SkuItem.colIsDeleted} = 0 AND ${SkuItem.colSkuCode} = ? AND ${SkuItem.colUuid} != ?';
    final args = excludeUuid == null ? [code] : [code, excludeUuid];
    final rows = await db.query(SkuItem.tableName, columns: [SkuItem.colUuid], where: where, whereArgs: args, limit: 1);
    return rows.isNotEmpty;
  }

  Future<List<String>> getAllActiveSkuCodes() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      SkuItem.tableName,
      columns: [SkuItem.colSkuCode],
      where: '${SkuItem.colIsDeleted} = 0',
      orderBy: '${SkuItem.colSkuCode} ASC',
    );
    return rows.map((r) => r[SkuItem.colSkuCode] as String).toList();
  }

  Future<SkuItem> upsertSku({
    String? skuUuid,
    required String skuCode,
    String styleCode = '',
    String size = '',
    int openingStock = 0,
    int fabricLeadDays = 10,
    int workLeadDays = 10,
    int silaiLeadDays = 10,
    double price2025Rupees = 0,
    double price2026Rupees = 0,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final item = SkuItem(
      skuUuid: skuUuid ?? _uuid.v4(),
      skuCode: skuCode.trim().toUpperCase(),
      styleCode: styleCode.trim(),
      size: size.trim().toUpperCase(),
      openingStock: openingStock,
      fabricLeadDays: fabricLeadDays,
      workLeadDays: workLeadDays,
      silaiLeadDays: silaiLeadDays,
      price2025Paise: MoneyUtils.rupeesToPaise(price2025Rupees),
      price2026Paise: MoneyUtils.rupeesToPaise(price2026Rupees),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(SkuItem.tableName, item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    return item;
  }

  Future<void> addStockMovement({
    required DateTime date,
    required String skuCode,
    required String movementType, // 'fresh_inward' | 'return_inward'
    required int qty,
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final m = StockMovement(
      movementUuid: _uuid.v4(),
      movementDate: AppDateUtils.toIsoDate(date),
      skuCode: skuCode.trim().toUpperCase(),
      movementType: movementType,
      qty: qty,
      notes: notes?.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(StockMovement.tableName, m.toMap());
  }

  Future<void> addPortalSale({
    required DateTime date,
    required String skuCode,
    required String channel,
    required int qty,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final s = PortalSale(
      saleUuid: _uuid.v4(),
      saleDate: AppDateUtils.toIsoDate(date),
      skuCode: skuCode.trim().toUpperCase(),
      channel: channel,
      qty: qty,
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(PortalSale.tableName, s.toMap());
  }

  Future<List<StockMovement>> getRecentMovements({int? limit = 200}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      StockMovement.tableName,
      where: 'is_deleted = 0',
      orderBy: 'movement_date DESC, created_at DESC',
      limit: limit,
    );
    return rows.map(StockMovement.fromMap).toList();
  }

  Future<List<PortalSale>> getRecentSales({int? limit = 200}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      PortalSale.tableName,
      where: 'is_deleted = 0',
      orderBy: 'sale_date DESC, created_at DESC',
      limit: limit,
    );
    return rows.map(PortalSale.fromMap).toList();
  }

  /// Fetches ALL active movements within an optional ISO date range (for full Excel export).
  Future<List<StockMovement>> getMovementsForExport({
    String? movementType,
    String? startIso,
    String? endIso,
  }) async {
    final db = await AppDatabase.instance.database;
    final where = <String>['is_deleted = 0'];
    final args = <Object?>[];
    if (movementType != null) {
      where.add('movement_type = ?');
      args.add(movementType);
    }
    if (startIso != null && endIso != null) {
      where.add('movement_date BETWEEN ? AND ?');
      args.addAll([startIso, endIso]);
    }
    final rows = await db.query(
      StockMovement.tableName,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'movement_date DESC, sku_code ASC',
    );
    return rows.map(StockMovement.fromMap).toList();
  }

  /// Fetches ALL active portal sales (Outward) within an optional date range & channel.
  Future<List<PortalSale>> getSalesForExport({
    String? channel,
    String? startIso,
    String? endIso,
  }) async {
    final db = await AppDatabase.instance.database;
    final where = <String>['is_deleted = 0'];
    final args = <Object?>[];
    if (channel != null && channel.isNotEmpty) {
      where.add('channel = ?');
      args.add(channel);
    }
    if (startIso != null && endIso != null) {
      where.add('sale_date BETWEEN ? AND ?');
      args.addAll([startIso, endIso]);
    }
    final rows = await db.query(
      PortalSale.tableName,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'sale_date DESC, sku_code ASC',
    );
    return rows.map(PortalSale.fromMap).toList();
  }

  Future<void> addSilaiProgram({
    required DateTime proDate,
    required String proNo,
    required String partyName,
    required String priority,
    required int timelineDays,
    required String skuCode,
    required int qty,
    int repairingQty = 0,
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final p = SilaiProgram(
      silaiUuid: _uuid.v4(),
      proDate: AppDateUtils.toIsoDate(proDate),
      proNo: proNo.trim(),
      partyName: partyName.trim(),
      priority: priority,
      timelineDays: timelineDays,
      skuCode: skuCode.trim().toUpperCase(),
      givenDate: AppDateUtils.toIsoDate(proDate),
      qty: qty,
      repairingQty: repairingQty < 0 ? 0 : repairingQty,
      notes: notes?.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(SilaiProgram.tableName, p.toMap());
  }

  Future<void> addSilaiLot({
    required String silaiUuid,
    required int receivedQty,
    DateTime? date,
  }) async {
    final db = await AppDatabase.instance.database;
    final countRow = await db.rawQuery(
      'SELECT COALESCE(MAX(lot_no), 0) AS max_lot FROM ${SilaiLot.tableName} WHERE silai_uuid = ?',
      [silaiUuid],
    );
    final nextLot = ((countRow.first['max_lot'] as num?)?.toInt() ?? 0) + 1;
    final now = AppDateUtils.nowIsoUtc();
    final lot = SilaiLot(
      lotUuid: _uuid.v4(),
      silaiUuid: silaiUuid,
      lotNo: nextLot,
      receivedQty: receivedQty,
      receivedDate: AppDateUtils.toIsoDate(date ?? DateTime.now()),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(SilaiLot.tableName, lot.toMap());
  }

  Future<List<SilaiProgramSummary>> getSilaiSummaries() async {
    final db = await AppDatabase.instance.database;
    final pRows = await db.query(SilaiProgram.tableName,
        where: 'is_deleted = 0', orderBy: 'pro_date DESC, created_at DESC');
    final lRows = await db.query(SilaiLot.tableName,
        where: 'is_deleted = 0', orderBy: 'lot_no ASC');
    final lotsByProg = <String, List<SilaiLot>>{};
    for (final lr in lRows) {
      final lot = SilaiLot.fromMap(lr);
      lotsByProg.putIfAbsent(lot.silaiUuid, () => []).add(lot);
    }
    return pRows.map((pr) {
      final p = SilaiProgram.fromMap(pr);
      final lots = lotsByProg[p.silaiUuid] ?? const <SilaiLot>[];
      final recv = lots.fold<int>(0, (s, l) => s + l.receivedQty);
      return SilaiProgramSummary(
        program: p,
        lots: lots,
        totalReceived: recv,
        pendingQty: InventoryFormulas.silaiPending(givenQty: p.qty, totalLotsReceived: recv),
      );
    }).toList();
  }

  Future<void> upsertEmbProgram({
    String? embUuid,
    required String challanNo,
    String poNo = '',
    required DateTime issueDate,
    required String skuCode,
    String colour = '',
    String part = 'SUIT',
    required int issueQty,
    int receivedQty = 0,
    String? remark,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final pending = InventoryFormulas.embPending(issueQty: issueQty, receivedQty: receivedQty);
    final e = EmbProgram(
      embUuid: embUuid ?? _uuid.v4(),
      issueChallanNo: challanNo.trim(),
      poNo: poNo.trim(),
      issueDate: AppDateUtils.toIsoDate(issueDate),
      skuCode: skuCode.trim().toUpperCase(),
      colour: colour.trim(),
      part: part.trim().toUpperCase(),
      issueQty: issueQty,
      receivedQty: receivedQty,
      status: pending <= 0 ? 'DONE' : 'PENDING',
      remark: remark?.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(EmbProgram.tableName, e.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<EmbProgram>> getEmbPrograms() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(EmbProgram.tableName,
        where: 'is_deleted = 0', orderBy: 'issue_date DESC, created_at DESC');
    return rows.map(EmbProgram.fromMap).toList();
  }

  Future<void> updateStockMovement({
    required String movementUuid,
    required DateTime date,
    required String skuCode,
    required String movementType,
    required int qty,
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      StockMovement.tableName,
      {
        'movement_date': AppDateUtils.toIsoDate(date),
        'sku_code': skuCode.trim().toUpperCase(),
        'movement_type': movementType,
        'qty': qty,
        'notes': notes?.trim(),
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'movement_uuid = ?',
      whereArgs: [movementUuid],
    );
  }

  Future<void> updatePortalSale({
    required String saleUuid,
    required DateTime date,
    required String skuCode,
    required String channel,
    required int qty,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      PortalSale.tableName,
      {
        'sale_date': AppDateUtils.toIsoDate(date),
        'sku_code': skuCode.trim().toUpperCase(),
        'channel': channel,
        'qty': qty,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'sale_uuid = ?',
      whereArgs: [saleUuid],
    );
  }

  Future<void> updateSilaiProgram({
    required String silaiUuid,
    required DateTime proDate,
    required String proNo,
    required String partyName,
    required String priority,
    required int timelineDays,
    required String skuCode,
    required int qty,
    int repairingQty = 0,
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      SilaiProgram.tableName,
      {
        'pro_date': AppDateUtils.toIsoDate(proDate),
        'pro_no': proNo.trim(),
        'party_name': partyName.trim(),
        'priority': priority,
        'timeline_days': timelineDays,
        'sku_code': skuCode.trim().toUpperCase(),
        'qty': qty,
        'repairing_qty': repairingQty < 0 ? 0 : repairingQty,
        'notes': notes?.trim(),
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'silai_uuid = ?',
      whereArgs: [silaiUuid],
    );
  }

  Future<void> updateSilaiRepairingQty({
    required String silaiUuid,
    required int repairingQty,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      SilaiProgram.tableName,
      {
        'repairing_qty': repairingQty < 0 ? 0 : repairingQty,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'silai_uuid = ?',
      whereArgs: [silaiUuid],
    );
  }

  Future<void> updateSilaiLot({
    required String lotUuid,
    required int receivedQty,
    required DateTime receivedDate,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      SilaiLot.tableName,
      {
        'received_qty': receivedQty < 0 ? 0 : receivedQty,
        'received_date': AppDateUtils.toIsoDate(receivedDate),
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'lot_uuid = ?',
      whereArgs: [lotUuid],
    );
  }

  Future<void> deleteSilaiLot(String lotUuid) => softDeleteRecord(
        table: SilaiLot.tableName,
        idColumn: 'lot_uuid',
        idValue: lotUuid,
      );

  Future<void> softDeleteRecord({
    required String table,
    required String idColumn,
    required String idValue,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      table,
      {
        'is_deleted': 1,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: '$idColumn = ?',
      whereArgs: [idValue],
    );
    await AuditLogService.instance.log(
      action: 'DELETE',
      table: table,
      recordId: idValue,
      summary: 'Soft-deleted record (moved to Trash)',
    );
  }

  Future<void> restoreRecord({
    required String table,
    required String idColumn,
    required String idValue,
  }) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      table,
      {
        'is_deleted': 0,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: '$idColumn = ?',
      whereArgs: [idValue],
    );
    await AuditLogService.instance.log(
      action: 'RESTORE',
      table: table,
      recordId: idValue,
      summary: 'Restored record from Trash',
    );
  }

  Future<List<SkuItem>> getDeletedSkus() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(SkuItem.tableName, where: 'is_deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(SkuItem.fromMap).toList();
  }

  Future<List<StockMovement>> getDeletedMovements() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(StockMovement.tableName, where: 'is_deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(StockMovement.fromMap).toList();
  }

  Future<List<PortalSale>> getDeletedSales() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(PortalSale.tableName, where: 'is_deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(PortalSale.fromMap).toList();
  }

  Future<List<SilaiProgram>> getDeletedSilaiPrograms() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(SilaiProgram.tableName, where: 'is_deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(SilaiProgram.fromMap).toList();
  }

  Future<List<EmbProgram>> getDeletedEmbPrograms() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(EmbProgram.tableName, where: 'is_deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(EmbProgram.fromMap).toList();
  }
}

