import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../database/app_database.dart';
import '../models/production_entry.dart';

class ProductionRepository {
  final _uuid = const Uuid();

  /// Returns active entries ordered by date + created_at so display serial numbers
  /// never collide after PC + Mobile two-way merge.
  Future<List<ProductionEntry>> getByDateRange(String startIso, String endIso) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      DbConstants.tableProductionEntries,
      where: 'is_deleted = 0 AND entry_date BETWEEN ? AND ?',
      whereArgs: [startIso, endIso],
      orderBy: 'entry_date DESC, created_at DESC',
    );
    return rows.map(ProductionEntry.fromMap).toList();
  }

  Future<ProductionEntry> saveEntry({
    String? recordUuid,
    required DateTime date,
    String? partyUuid,
    required String designNo,
    required String machineUuid,
    String entryType = 'normal',
    required int totalStitch,
    required double rateRupees,
    required int heads,
    double discountRupees = 0,
    double rejectionRupees = 0,
    double otherIncomeRupees = 0,
    String paymentStatus = 'pending',
    double paidAmountRupees = 0,
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final ratePaise = MoneyUtils.rupeesToPaise(rateRupees);
    final discountPaise = MoneyUtils.rupeesToPaise(discountRupees);
    final rejectionPaise = MoneyUtils.rupeesToPaise(rejectionRupees);
    final otherIncomePaise = MoneyUtils.rupeesToPaise(otherIncomeRupees);
    final paidPaise = MoneyUtils.rupeesToPaise(paidAmountRupees);

    final calc = MoneyUtils.calculateProduction(
      totalStitch: totalStitch,
      ratePaise: ratePaise,
      heads: heads,
      discountPaise: discountPaise,
      rejectionPaise: rejectionPaise,
    );

    final entry = ProductionEntry(
      recordUuid: recordUuid ?? _uuid.v4(),
      entryDate: AppDateUtils.toIsoDate(date),
      partyUuid: partyUuid,
      designNo: designNo.trim(),
      machineUuid: machineUuid,
      entryType: entryType,
      totalStitch: totalStitch,
      ratePaise: ratePaise,
      heads: heads,
      amountPerHeadPaise: calc.amountPerHeadPaise,
      finalAmountPaise: calc.finalAmountPaise,
      discountPaise: discountPaise,
      rejectionPaise: rejectionPaise,
      otherIncomePaise: otherIncomePaise,
      paymentStatus: paymentStatus,
      paidAmountPaise: paidPaise,
      notes: notes?.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );

    await db.insert(
      DbConstants.tableProductionEntries,
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return entry;
  }

  /// Soft delete ONLY — preserves history & syncs deletion safely across devices.
  Future<void> softDelete(String recordUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      DbConstants.tableProductionEntries,
      {
        'is_deleted': 1,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'record_uuid = ?',
      whereArgs: [recordUuid],
    );
  }
}

