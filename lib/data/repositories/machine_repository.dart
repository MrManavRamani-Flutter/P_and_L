import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../database/app_database.dart';
import '../models/machine.dart';

class MachineRepository {
  final _uuid = const Uuid();

  Future<List<Machine>> getAllActive() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      DbConstants.tableMachines,
      where: 'is_deleted = 0',
      orderBy: 'machine_no ASC',
    );
    return rows.map(Machine.fromMap).toList();
  }

  Future<Machine> upsert({
    String? machineUuid,
    required String machineNo,
    required String name,
    int defaultHeads = 12,
    bool isActive = true,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final machine = Machine(
      machineUuid: machineUuid ?? _uuid.v4(),
      machineNo: machineNo.trim(),
      name: name.trim(),
      defaultHeads: defaultHeads,
      isActive: isActive,
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(
      DbConstants.tableMachines,
      machine.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return machine;
  }

  /// Soft delete ONLY — never hard-delete so historical P&L remains intact.
  Future<void> softDelete(String machineUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      DbConstants.tableMachines,
      {
        'is_deleted': 1,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'machine_uuid = ?',
      whereArgs: [machineUuid],
    );
  }
}

