import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Global reactive app preferences backed by SQLite `app_settings`.
/// Currently stores the customizable default `Rows / Page` count used by
/// every `AppDataTable` across the entire application.
class AppPreferencesService {
  AppPreferencesService._();
  static final AppPreferencesService instance = AppPreferencesService._();

  static const String _kDefaultRows = 'app_default_rows_per_page';

  final ValueNotifier<int> defaultRowsNotifier = ValueNotifier<int>(10);

  int get defaultRowsPerPage => defaultRowsNotifier.value;

  Future<void> loadPreferences() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [_kDefaultRows],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final parsed = int.tryParse((rows.first['setting_value'] as String?) ?? '');
        if (parsed != null && parsed >= 1 && parsed <= 500) {
          defaultRowsNotifier.value = parsed;
        }
      }
    } catch (e) {
      debugPrint('Preferences load fallback: $e');
    }
  }

  Future<void> setDefaultRowsPerPage(int count) async {
    final safe = count.clamp(1, 500);
    defaultRowsNotifier.value = safe;
    try {
      final db = await AppDatabase.instance.database;
      await db.insert(
        DbConstants.tableAppSettings,
        {
          'setting_key': _kDefaultRows,
          'setting_value': safe.toString(),
          'updated_at': AppDateUtils.nowIsoUtc(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Preferences save skipped: $e');
    }
  }
}

