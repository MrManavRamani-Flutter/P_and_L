/// Core application name, navigation labels, and shared button/message strings.
class AppStrings {
  AppStrings._();

  static const String appName = 'Embroidery Production Pro';
  static const String appTagline = 'Offline-First Production, P&L & Google Drive Sync';

  // Navigation Tabs
  static const String navHome = 'Home';
  static const String navEntry = 'Entry';
  static const String navRecords = 'Records';
  static const String navExpenses = 'Expenses';
  static const String navPnl = 'P&L';
  static const String navViewer = 'Viewer';
  static const String navBackup = 'Backup';
  static const String navSettings = 'Settings';

  // Common Actions
  static const String refresh = 'Refresh';
  static const String save = 'Save';
  static const String update = 'Update';
  static const String cancel = 'Cancel';
  static const String confirm = 'Confirm';
  static const String delete = 'Delete';
  static const String edit = 'Edit';
  static const String cancelEdit = 'Cancel Edit';
  static const String back = 'Back';

  // Common Status
  static const String offlineSqliteActive = 'Offline-First SQLite Active';
  static const String softDeleteNote = 'Soft delete keeps backup history & P&L audit safe.';
  static const String dashboardTitle = 'Dashboard Overview';
  static const String noEntriesTitle = 'No Entries Yet This Month';
  static const String noEntriesMessage =
      'Open the Entry tab to record your first embroidery production entry. Totals will update automatically.';
}

