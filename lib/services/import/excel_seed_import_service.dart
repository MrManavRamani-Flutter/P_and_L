import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';

/// Imports the validated `OM MAVTAR STOCK-NOVEMBER-2026.xlsx` seed data into
/// local SQLite in a single fast batch transaction (< 0.5s).
///
/// Runs automatically ONCE on first launch when the `skus` table is empty.
class ExcelSeedImportService {
  ExcelSeedImportService._();
  static final ExcelSeedImportService instance = ExcelSeedImportService._();
  static const String _assetPath = 'assets/seed/om_mavtar_stock_seed.json';
  final _uuid = const Uuid();

  Future<bool> importIfEmpty() async {
    try {
      final db = await AppDatabase.instance.database;
      final cntRow = await db.rawQuery('SELECT COUNT(*) AS cnt FROM ${SkuItem.tableName}');
      final existing = (cntRow.first['cnt'] as num?)?.toInt() ?? 0;
      if (existing > 0) return false;

      await _importAsset(db);
      return true;
    } catch (e) {
      debugPrint('Excel seed import skipped: $e');
      return false;
    }
  }

  Future<void> _importAsset(Database db) async {
    final raw = await rootBundle.loadString(_assetPath);
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final now = AppDateUtils.nowIsoUtc();
    final deviceId = DeviceInfoUtils.deviceId;

    await db.transaction((txn) async {
      final batch = txn.batch();

      // 1. SKUs
      for (final s in (data['skus'] as List)) {
        final m = s as Map<String, dynamic>;
        batch.insert(
          SkuItem.tableName,
          {
            SkuItem.colUuid: _uuid.v4(),
            SkuItem.colSkuCode: m['sku_code'],
            SkuItem.colStyleCode: m['style_code'] ?? '',
            SkuItem.colSize: m['size'] ?? '',
            SkuItem.colOpeningStock: m['opening_stock'] ?? 0,
            SkuItem.colFabricLeadDays: m['fabric_lead_days'] ?? 10,
            SkuItem.colWorkLeadDays: m['work_lead_days'] ?? 10,
            SkuItem.colSilaiLeadDays: m['silai_lead_days'] ?? 10,
            SkuItem.colPrice2025Paise: m['price_2025_paise'] ?? 0,
            SkuItem.colPrice2026Paise: m['price_2026_paise'] ?? 0,
            SkuItem.colDeviceId: deviceId,
            SkuItem.colCreatedAt: now,
            SkuItem.colUpdatedAt: now,
            SkuItem.colIsDeleted: 0,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      // 2. Fresh Inward & Return Inward
      for (final mv in (data['stock_movements'] as List)) {
        final m = mv as Map<String, dynamic>;
        batch.insert(StockMovement.tableName, {
          StockMovement.colUuid: _uuid.v4(),
          StockMovement.colDate: m['movement_date'],
          StockMovement.colSkuCode: m['sku_code'],
          StockMovement.colType: m['movement_type'],
          StockMovement.colQty: m['qty'],
          StockMovement.colNotes: m['notes'],
          StockMovement.colDeviceId: deviceId,
          StockMovement.colCreatedAt: now,
          StockMovement.colUpdatedAt: now,
          StockMovement.colIsDeleted: 0,
        });
      }

      // 3. Daily Portal Sales (12 channels)
      for (final sl in (data['portal_sales'] as List)) {
        final m = sl as Map<String, dynamic>;
        batch.insert(PortalSale.tableName, {
          PortalSale.colUuid: _uuid.v4(),
          PortalSale.colSaleDate: m['sale_date'],
          PortalSale.colSkuCode: m['sku_code'],
          PortalSale.colChannel: m['channel'],
          PortalSale.colQty: m['qty'],
          PortalSale.colDeviceId: deviceId,
          PortalSale.colCreatedAt: now,
          PortalSale.colUpdatedAt: now,
          PortalSale.colIsDeleted: 0,
        });
      }

      // 4. Silai Programs + Lots
      for (final sp in (data['silai_programs'] as List)) {
        final m = sp as Map<String, dynamic>;
        final silaiUuid = _uuid.v4();
        batch.insert(SilaiProgram.tableName, {
          SilaiProgram.colUuid: silaiUuid,
          SilaiProgram.colProDate: m['pro_date'],
          SilaiProgram.colProNo: m['pro_no'],
          SilaiProgram.colPartyName: m['party_name'],
          SilaiProgram.colPriority: m['priority'],
          SilaiProgram.colTimelineDays: m['timeline_days'],
          SilaiProgram.colSkuCode: m['sku_code'],
          SilaiProgram.colGivenDate: m['given_date'],
          SilaiProgram.colQty: m['qty'],
          SilaiProgram.colNotes: m['notes'],
          SilaiProgram.colDeviceId: deviceId,
          SilaiProgram.colCreatedAt: now,
          SilaiProgram.colUpdatedAt: now,
          SilaiProgram.colIsDeleted: 0,
        });
        for (final lt in (m['lots'] as List)) {
          final l = lt as Map<String, dynamic>;
          batch.insert(SilaiLot.tableName, {
            SilaiLot.colUuid: _uuid.v4(),
            SilaiLot.colSilaiUuid: silaiUuid,
            SilaiLot.colLotNo: l['lot_no'],
            SilaiLot.colReceivedQty: l['received_qty'],
            SilaiLot.colReceivedDate: l['received_date'],
            SilaiLot.colDeviceId: deviceId,
            SilaiLot.colCreatedAt: now,
            SilaiLot.colUpdatedAt: now,
            SilaiLot.colIsDeleted: 0,
          });
        }
      }

      // 5. EMB Programs
      for (final em in (data['emb_programs'] as List)) {
        final m = em as Map<String, dynamic>;
        batch.insert(EmbProgram.tableName, {
          EmbProgram.colUuid: _uuid.v4(),
          EmbProgram.colChallanNo: m['issue_challan_no'],
          EmbProgram.colPoNo: m['po_no'],
          EmbProgram.colIssueDate: m['issue_date'],
          EmbProgram.colSkuCode: m['sku_code'],
          EmbProgram.colColour: m['colour'],
          EmbProgram.colPart: m['part'],
          EmbProgram.colIssueQty: m['issue_qty'],
          EmbProgram.colReceivedQty: m['received_qty'],
          EmbProgram.colStatus: m['status'],
          EmbProgram.colRemark: m['remark'],
          EmbProgram.colDeviceId: deviceId,
          EmbProgram.colCreatedAt: now,
          EmbProgram.colUpdatedAt: now,
          EmbProgram.colIsDeleted: 0,
        });
      }

      await batch.commit(noResult: true);
    });
  }
}

