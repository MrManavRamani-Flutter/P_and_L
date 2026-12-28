class MergeLog {
  static const String tableName = 'merge_logs';
  static const String colUuid = 'merge_uuid';
  static const String colMergeTier = 'merge_tier';
  static const String colPeriodKey = 'period_key';
  static const String colStartDate = 'start_date';
  static const String colEndDate = 'end_date';
  static const String colRecordCount = 'record_count';
  static const String colTotalRevenuePaise = 'total_revenue_paise';
  static const String colTotalExpensePaise = 'total_expense_paise';
  static const String colNetProfitPaise = 'net_profit_paise';
  static const String colArchivePath = 'archive_path';
  static const String colDriveFileId = 'drive_file_id';
  static const String colStatus = 'status';
  static const String colCreatedAt = 'created_at';

  final String mergeUuid;
  final String mergeTier;
  final String periodKey;
  final String startDate;
  final String endDate;
  final int recordCount;
  final int totalRevenuePaise;
  final int totalExpensePaise;
  final int netProfitPaise;
  final String archivePath;
  final String? driveFileId;
  final String status;
  final String createdAt;

  const MergeLog({
    required this.mergeUuid,
    required this.mergeTier,
    required this.periodKey,
    required this.startDate,
    required this.endDate,
    required this.recordCount,
    required this.totalRevenuePaise,
    required this.totalExpensePaise,
    required this.netProfitPaise,
    required this.archivePath,
    this.driveFileId,
    required this.status,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        colUuid: mergeUuid,
        colMergeTier: mergeTier,
        colPeriodKey: periodKey,
        colStartDate: startDate,
        colEndDate: endDate,
        colRecordCount: recordCount,
        colTotalRevenuePaise: totalRevenuePaise,
        colTotalExpensePaise: totalExpensePaise,
        colNetProfitPaise: netProfitPaise,
        colArchivePath: archivePath,
        colDriveFileId: driveFileId,
        colStatus: status,
        colCreatedAt: createdAt,
      };
}

