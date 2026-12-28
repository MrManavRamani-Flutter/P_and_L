import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Global Light / Dark mode service backed by SQLite `app_settings`.
/// Keeps ONLY two clean modes: Light Mode and Dark Mode.
class AppThemeService {
  AppThemeService._();
  static final AppThemeService instance = AppThemeService._();

  static const String _kDark = 'app_theme_dark';

  final ValueNotifier<bool> isDarkNotifier = ValueNotifier<bool>(false);

  bool get isDark => isDarkNotifier.value;

  Future<void> loadSavedTheme() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [_kDark],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        isDarkNotifier.value = (rows.first['setting_value'] as String?) == 'true';
      }
    } catch (e) {
      debugPrint('Theme load fallback: $e');
    }
  }

  Future<void> setDarkMode(bool dark) async {
    isDarkNotifier.value = dark;
    try {
      final db = await AppDatabase.instance.database;
      await db.insert(
        DbConstants.tableAppSettings,
        {
          'setting_key': _kDark,
          'setting_value': dark ? 'true' : 'false',
          'updated_at': AppDateUtils.nowIsoUtc(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Theme save skipped: $e');
    }
  }
}
