import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

enum AppColorPreset { navy, emerald, indigo, slate, teal, skyLight, sageLight }

class AppThemeState {
  final AppColorPreset preset;
  final bool isDark;

  const AppThemeState({
    this.preset = AppColorPreset.navy,
    this.isDark = false,
  });

  Color get primaryColor => switch (preset) {
        AppColorPreset.navy => const Color(0xFF17365D),
        AppColorPreset.emerald => const Color(0xFF047857),
        AppColorPreset.indigo => const Color(0xFF3730A3),
        AppColorPreset.slate => const Color(0xFF334155),
        AppColorPreset.teal => const Color(0xFF0F766E),
        AppColorPreset.skyLight => const Color(0xFF2563EB),
        AppColorPreset.sageLight => const Color(0xFF059669),
      };

  String get label => switch (preset) {
        AppColorPreset.navy => 'Navy (Classic)',
        AppColorPreset.emerald => 'Emerald Green',
        AppColorPreset.indigo => 'Royal Indigo',
        AppColorPreset.slate => 'Modern Slate',
        AppColorPreset.teal => 'Ocean Teal',
        AppColorPreset.skyLight => 'Sky Blue (Light)',
        AppColorPreset.sageLight => 'Soft Sage (Light)',
      };
}

/// Global reactive Theme Service backed by SQLite `app_settings`.
/// Updates EVERY screen in the entire app simultaneously!
class AppThemeService {
  AppThemeService._();
  static final AppThemeService instance = AppThemeService._();

  static const String _kPreset = 'app_theme_preset';
  static const String _kDark = 'app_theme_dark';

  final ValueNotifier<AppThemeState> stateNotifier =
      ValueNotifier<AppThemeState>(const AppThemeState());

  AppThemeState get current => stateNotifier.value;

  Future<void> loadSavedTheme() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key IN (?, ?)',
        whereArgs: [_kPreset, _kDark],
      );
      AppColorPreset preset = AppColorPreset.navy;
      bool isDark = false;
      for (final r in rows) {
        final k = r['setting_key'] as String?;
        final v = r['setting_value'] as String?;
        if (k == _kPreset && v != null) {
          preset = AppColorPreset.values.firstWhere(
            (e) => e.name == v,
            orElse: () => AppColorPreset.navy,
          );
        } else if (k == _kDark) {
          isDark = v == 'true';
        }
      }
      stateNotifier.value = AppThemeState(preset: preset, isDark: isDark);
    } catch (e) {
      debugPrint('Theme load fallback: $e');
    }
  }

  Future<void> setPreset(AppColorPreset preset) async {
    stateNotifier.value = AppThemeState(
      preset: preset,
      isDark: current.isDark,
    );
    await _save(_kPreset, preset.name);
  }

  Future<void> setDarkMode(bool isDark) async {
    stateNotifier.value = AppThemeState(
      preset: current.preset,
      isDark: isDark,
    );
    await _save(_kDark, isDark ? 'true' : 'false');
  }

  Future<void> _save(String key, String value) async {
    try {
      final db = await AppDatabase.instance.database;
      await db.insert(
        DbConstants.tableAppSettings,
        {
          'setting_key': key,
          'setting_value': value,
          'updated_at': AppDateUtils.nowIsoUtc(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('Theme save skipped: $e');
    }
  }
}

