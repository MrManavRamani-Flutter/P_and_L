import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/strings/strings.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Reactive App / Software Branding Service backed by SQLite `app_settings`.
/// User can change the software name anytime from Settings and see it update
/// LIVE across the AppBar, Drawer, Lock Screen, and MaterialApp title.
class AppBrandingService {
  AppBrandingService._();
  static final AppBrandingService instance = AppBrandingService._();

  static const String _settingKey = 'custom_app_name';
  static const String defaultAppName = AppStrings.appName;

  final ValueNotifier<String> appNameNotifier =
      ValueNotifier<String>(defaultAppName);

  String get currentAppName => appNameNotifier.value;

  Future<void> loadSavedName() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [_settingKey],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final saved = (rows.first['setting_value'] as String?)?.trim();
        if (saved != null && saved.isNotEmpty) {
          appNameNotifier.value = saved;
        }
      }
    } catch (e) {
      debugPrint('Branding load fallback to default: $e');
    }
  }

  Future<void> setAppName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;

    final db = await AppDatabase.instance.database;
    await db.insert(
      DbConstants.tableAppSettings,
      {
        'setting_key': _settingKey,
        'setting_value': trimmed,
        'updated_at': AppDateUtils.nowIsoUtc(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    appNameNotifier.value = trimmed;
  }

  Future<void> resetToDefault() => setAppName(defaultAppName);
}

