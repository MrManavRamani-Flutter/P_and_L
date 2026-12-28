import '../../core/constants/db_constants.dart';
import '../database/app_database.dart';
import '../models/pnl_summary.dart';

/// Computes accurate Profit & Loss statements in integer paise.
class PnlRepository {
  Future<PnlSummary> computePnl({
    required String label,
    required String startIso,
    required String endIso,
    String? machineUuid,
  }) async {
    final db = await AppDatabase.instance.database;

    final prodFilter = machineUuid == null
        ? 'is_deleted = 0 AND entry_date BETWEEN ? AND ?'
        : 'is_deleted = 0 AND entry_date BETWEEN ? AND ? AND machine_uuid = ?';
    final prodArgs = machineUuid == null
        ? <Object>[startIso, endIso]
        : <Object>[startIso, endIso, machineUuid];

    final prodAgg = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN entry_type = 'normal' THEN final_amount_paise ELSE 0 END), 0) AS prod_income,
        COALESCE(SUM(other_income_paise), 0) AS other_income,
        COALESCE(SUM(discount_paise), 0) AS discounts,
        COALESCE(SUM(rejection_paise), 0) AS rejections,
        COALESCE(SUM(paid_amount_paise), 0) AS cash_collected,
        COALESCE(SUM(total_stitch), 0) AS total_stitch,
        COUNT(*) AS entry_count
      FROM ${DbConstants.tableProductionEntries}
      WHERE $prodFilter
    ''', prodArgs);

    final expFilter = machineUuid == null
        ? 'e.is_deleted = 0 AND e.expense_date BETWEEN ? AND ?'
        : 'e.is_deleted = 0 AND e.expense_date BETWEEN ? AND ? AND e.machine_uuid = ?';
    final expArgs = machineUuid == null
        ? <Object>[startIso, endIso]
        : <Object>[startIso, endIso, machineUuid];

    final expAgg = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN c.expense_group = 'direct' THEN e.amount_paise ELSE 0 END), 0) AS direct_exp,
        COALESCE(SUM(CASE WHEN c.expense_group = 'fixed' THEN e.amount_paise ELSE 0 END), 0) AS fixed_exp,
        COALESCE(SUM(CASE WHEN c.expense_group = 'misc' THEN e.amount_paise ELSE 0 END), 0) AS misc_exp,
        COALESCE(SUM(CASE WHEN e.payment_status = 'paid' THEN e.amount_paise ELSE 0 END), 0) AS paid_exp
      FROM ${DbConstants.tableExpenses} e
      LEFT JOIN ${DbConstants.tableExpenseCategories} c
        ON c.category_uuid = e.category_uuid
      WHERE $expFilter
    ''', expArgs);

    final p = prodAgg.first;
    final e = expAgg.first;

    final prodIncome = (p['prod_income'] as num).toInt();
    final otherIncome = (p['other_income'] as num).toInt();
    final discounts = (p['discounts'] as num).toInt();
    final rejections = (p['rejections'] as num).toInt();
    final cashCollected = (p['cash_collected'] as num).toInt();
    final grossRevenue = prodIncome + otherIncome - discounts - rejections;
    final pendingReceivables = (grossRevenue - cashCollected).clamp(0, grossRevenue);

    return PnlSummary(
      periodLabel: label,
      productionIncomePaise: prodIncome,
      otherIncomePaise: otherIncome,
      discountsPaise: discounts,
      rejectionsPaise: rejections,
      directExpensesPaise: (e['direct_exp'] as num).toInt(),
      fixedExpensesPaise: (e['fixed_exp'] as num).toInt(),
      miscExpensesPaise: (e['misc_exp'] as num).toInt(),
      cashCollectedPaise: cashCollected,
      pendingReceivablesPaise: pendingReceivables,
      expensesPaidPaise: (e['paid_exp'] as num).toInt(),
      totalStitches: (p['total_stitch'] as num).toInt(),
      entryCount: (p['entry_count'] as num).toInt(),
    );
  }
}

