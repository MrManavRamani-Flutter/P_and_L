/// Aggregated Profit & Loss (P&L) statement for any date range.
class PnlSummary {
  final String periodLabel;
  final int productionIncomePaise;
  final int otherIncomePaise;
  final int discountsPaise;
  final int rejectionsPaise;
  final int directExpensesPaise;
  final int fixedExpensesPaise;
  final int miscExpensesPaise;
  final int cashCollectedPaise;
  final int pendingReceivablesPaise;
  final int expensesPaidPaise;
  final int totalStitches;
  final int entryCount;

  const PnlSummary({
    required this.periodLabel,
    required this.productionIncomePaise,
    required this.otherIncomePaise,
    required this.discountsPaise,
    required this.rejectionsPaise,
    required this.directExpensesPaise,
    required this.fixedExpensesPaise,
    required this.miscExpensesPaise,
    required this.cashCollectedPaise,
    required this.pendingReceivablesPaise,
    required this.expensesPaidPaise,
    required this.totalStitches,
    required this.entryCount,
  });

  int get grossRevenuePaise =>
      productionIncomePaise + otherIncomePaise - discountsPaise - rejectionsPaise;

  int get grossProfitPaise => grossRevenuePaise - directExpensesPaise;

  int get totalOverheadPaise => fixedExpensesPaise + miscExpensesPaise;

  int get totalExpensesPaise => directExpensesPaise + totalOverheadPaise;

  int get netProfitPaise => grossProfitPaise - totalOverheadPaise;

  double get netMarginPercent =>
      grossRevenuePaise <= 0 ? 0.0 : (netProfitPaise / grossRevenuePaise) * 100.0;

  bool get isProfitable => netProfitPaise >= 0;

  static PnlSummary empty(String label) => PnlSummary(
        periodLabel: label,
        productionIncomePaise: 0,
        otherIncomePaise: 0,
        discountsPaise: 0,
        rejectionsPaise: 0,
        directExpensesPaise: 0,
        fixedExpensesPaise: 0,
        miscExpensesPaise: 0,
        cashCollectedPaise: 0,
        pendingReceivablesPaise: 0,
        expensesPaidPaise: 0,
        totalStitches: 0,
        entryCount: 0,
      );
}

