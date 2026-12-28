import 'package:intl/intl.dart';

/// Date, Week, Month, and Indian Financial Year (1 Apr – 31 Mar) utilities.
class AppDateUtils {
  static final DateFormat isoDate = DateFormat('yyyy-MM-dd');
  static final DateFormat fileTimestamp = DateFormat('yyyy-MM-dd_HH-mm-ss');

  static String toIsoDate(DateTime dt) => isoDate.format(dt);
  static String toFileTimestamp(DateTime dt) => fileTimestamp.format(dt);
  static String nowIsoUtc() => DateTime.now().toUtc().toIso8601String();

  /// Returns Financial Year key, e.g. 'FY2026-27' for dates 1 Apr 2026 – 31 Mar 2027.
  static String financialYearKey(DateTime date) {
    final startYear = date.month >= 4 ? date.year : date.year - 1;
    final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
    return 'FY$startYear-$endShort';
  }

  /// Returns start & end dates for Indian Financial Year or Calendar Year.
  static DateRange yearRange(DateTime reference, {required bool financialYear}) {
    if (financialYear) {
      final startYear = reference.month >= 4 ? reference.year : reference.year - 1;
      return DateRange(
        start: DateTime(startYear, 4, 1),
        end: DateTime(startYear + 1, 3, 31),
        key: financialYearKey(reference),
      );
    }
    return DateRange(
      start: DateTime(reference.year, 1, 1),
      end: DateTime(reference.year, 12, 31),
      key: 'CY${reference.year}',
    );
  }

  /// Returns Monday..Sunday week range and key (e.g. '2026-W52').
  static DateRange weekRange(DateTime reference) {
    final monday = DateTime(reference.year, reference.month, reference.day)
        .subtract(Duration(days: reference.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));
    final dayOfYear = int.parse(DateFormat('D').format(monday));
    final weekNo = ((dayOfYear - monday.weekday + 10) ~/ 7).clamp(1, 53);
    final key = '${monday.year}-W${weekNo.toString().padLeft(2, '0')}';
    return DateRange(start: monday, end: sunday, key: key);
  }

  /// Returns first..last day of month range and key (e.g. '2026-12').
  static DateRange monthRange(DateTime reference) {
    final start = DateTime(reference.year, reference.month, 1);
    final end = DateTime(reference.year, reference.month + 1, 0);
    final key = '${reference.year}-${reference.month.toString().padLeft(2, '0')}';
    return DateRange(start: start, end: end, key: key);
  }
}

class DateRange {
  final DateTime start;
  final DateTime end;
  final String key;

  const DateRange({required this.start, required this.end, required this.key});

  String get startIso => AppDateUtils.toIsoDate(start);
  String get endIso => AppDateUtils.toIsoDate(end);
}

