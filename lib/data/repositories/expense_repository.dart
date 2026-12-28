import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../database/app_database.dart';
import '../models/expense.dart';

class ExpenseRepository {
  final _uuid = const Uuid();

  Future<List<Map<String, Object?>>> getCategories() async {
    final db = await AppDatabase.instance.database;
    return db.query(
      DbConstants.tableExpenseCategories,
      where: 'is_deleted = 0',
      orderBy: 'expense_group ASC, name ASC',
    );
  }

  Future<List<Expense>> getByDateRange(String startIso, String endIso) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      DbConstants.tableExpenses,
      where: 'is_deleted = 0 AND expense_date BETWEEN ? AND ?',
      whereArgs: [startIso, endIso],
      orderBy: 'expense_date DESC, created_at DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  Future<Expense> saveExpense({
    String? expenseUuid,
    required DateTime date,
    required String categoryUuid,
    String? machineUuid,
    String? vendorName,
    String? billNo,
    required double amountRupees,
    String paymentMode = 'cash',
    String paymentStatus = 'paid',
    String? notes,
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final expense = Expense(
      expenseUuid: expenseUuid ?? _uuid.v4(),
      expenseDate: AppDateUtils.toIsoDate(date),
      categoryUuid: categoryUuid,
      machineUuid: machineUuid,
      vendorName: vendorName?.trim(),
      billNo: billNo?.trim(),
      amountPaise: MoneyUtils.rupeesToPaise(amountRupees),
      paymentMode: paymentMode,
      paymentStatus: paymentStatus,
      notes: notes?.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );

    await db.insert(
      DbConstants.tableExpenses,
      expense.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return expense;
  }

  Future<void> softDelete(String expenseUuid) async {
    final db = await AppDatabase.instance.database;
    await db.update(
      DbConstants.tableExpenses,
      {
        'is_deleted': 1,
        'updated_at': AppDateUtils.nowIsoUtc(),
        'device_id': DeviceInfoUtils.deviceId,
      },
      where: 'expense_uuid = ?',
      whereArgs: [expenseUuid],
    );
  }
}

