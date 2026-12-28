/// Table names and schema version for local SQLite live database.
class DbConstants {
  static const String dbFileName = 'embroidery_live.db';
  /// Unified Version 1 schema containing Core + Part 1 (OM MAVTAR STOCK) tables.
  static const int dbVersion = 1;

  static const String tableMachines = 'machines';
  static const String tableParties = 'parties';
  static const String tableProductionEntries = 'production_entries';
  static const String tableExpenseCategories = 'expense_categories';
  static const String tableExpenses = 'expenses';
  static const String tablePayments = 'payments';
  static const String tableBackupHistory = 'backup_history';
  static const String tableMergeLogs = 'merge_logs';
  static const String tableConflictLogs = 'conflict_logs';
  static const String tableAppSettings = 'app_settings';
}

