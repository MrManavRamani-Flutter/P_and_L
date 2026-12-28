import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../database/app_database.dart';
import '../models/models.dart';

/// Reads & restores soft-deleted items from the Recycle Bin using model table
/// and column constants as the single source of truth.
class RecycleBinRepository {
  Future<List<ProductionEntry>> getDeletedProductionEntries() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      ProductionEntry.tableName,
      where: '${ProductionEntry.colIsDeleted} = 1',
      orderBy: '${ProductionEntry.colUpdatedAt} DESC',
    );
    return rows.map(ProductionEntry.fromMap).toList();
  }

  Future<List<Expense>> getDeletedExpenses() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      Expense.tableName,
      where: '${Expense.colIsDeleted} = 1',
      orderBy: '${Expense.colUpdatedAt} DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  Future<List<Machine>> getDeletedMachines() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      Machine.tableName,
      where: '${Machine.colIsDeleted} = 1',
      orderBy: '${Machine.colUpdatedAt} DESC',
    );
    return rows.map(Machine.fromMap).toList();
  }

  Future<void> restoreProductionEntry(String recordUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      ProductionEntry.tableName,
      {
        ProductionEntry.colIsDeleted: 0,
        ProductionEntry.colUpdatedAt: AppDateUtils.nowIsoUtc(),
        ProductionEntry.colDeviceId: DeviceInfoUtils.deviceId,
      },
      where: '${ProductionEntry.colUuid} = ?',
      whereArgs: [recordUuid],
    );
  }

  Future<void> restoreExpense(String expenseUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      Expense.tableName,
      {
        Expense.colIsDeleted: 0,
        Expense.colUpdatedAt: AppDateUtils.nowIsoUtc(),
        Expense.colDeviceId: DeviceInfoUtils.deviceId,
      },
      where: '${Expense.colUuid} = ?',
      whereArgs: [expenseUuid],
    );
  }

  Future<void> restoreMachine(String machineUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      Machine.tableName,
      {
        Machine.colIsDeleted: 0,
        Machine.colUpdatedAt: AppDateUtils.nowIsoUtc(),
        Machine.colDeviceId: DeviceInfoUtils.deviceId,
      },
      where: '${Machine.colUuid} = ?',
      whereArgs: [machineUuid],
    );
  }
}
