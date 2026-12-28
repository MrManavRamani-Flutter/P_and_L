/// Strings for Production Entry & Production Records (Excel view).
class ProductionStrings {
  ProductionStrings._();

  static const String entryTitle = 'Production Entry';
  static const String entrySubtitle = 'Add embroidery production with live formula breakdown';
  static const String entryDetailsTitle = 'Entry Details';
  static const String entryDetailsSubtitle =
      'All money is stored safely in integer paise (zero rounding drift)';

  static const String designNo = 'Design No.';
  static const String designHint = 'e.g. D-408';
  static const String designRequired = 'Design No. is required';

  static const String machineNo = 'Machine No.';
  static const String machineHint = 'e.g. M-01';
  static const String machineRequired = 'Machine No. is required';

  static const String entryType = 'Entry Type';
  static const String totalStitch = 'Total Stitch';
  static const String rate = 'Rate (per 1,000 stitch)';
  static const String heads = 'Heads';

  static const String saveEntry = 'Save Production Entry';
  static const String saving = 'Saving...';
  static const String entrySaved = 'Entry saved safely to local SQLite DB!';
  static const String entryDeleted = 'Production entry deleted safely.';

  static const String calcTitle = 'Live Calculation Breakdown';
  static const String amountSummaryTitle = 'Amount Summary';

  static const String recordsTitle = 'Production Records (Excel View)';
  static const String recordsSubtitle =
      'Auto-sorted by Date + Created Time (merge-safe serial numbering)';
  static const String collectionProgressTitle = 'Payment Collection Progress';
  static const String emptyRecordsTitle = 'No Production Records This Month';
  static const String emptyRecordsMessage =
      'Add entries from the Entry tab to see them in Excel-format view here.';
}

