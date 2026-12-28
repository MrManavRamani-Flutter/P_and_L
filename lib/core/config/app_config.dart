/// Core application defaults (matches Document Version 2.1).
class AppConfig {
  static const String appName = 'Embroidery Production Pro';
  static const String appVersion = '1.0.0';

  /// Only 4 platforms are allowed in this project:
  /// Windows, macOS, Android, iOS. (NO web, NO linux.)
  static const String currencySymbol = '₹';
  static const String defaultRateUnit = 'per_1000_stitches_per_head';

  /// Default year mode for Yearly Merge & P&L:
  /// true  = Indian Financial Year (1 April – 31 March)
  /// false = Calendar Year (1 Jan – 31 Dec)
  static const bool useFinancialYearByDefault = true;

  /// Default daily backup time (24-hour format)
  static const int defaultDailyBackupHour = 20; // 8:00 PM
  static const int defaultDailyBackupMinute = 0;

  /// Retention policy (days) — Yearly merges are NEVER auto-deleted.
  static const int localDailyRetentionDays = 90;
  static const int driveDailyRetentionDays = 365;
  static const int weeklyRetentionDays = 730; // ~2 years
}

