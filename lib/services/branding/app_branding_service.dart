import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/strings/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Reactive App / Software Branding Service backed by SQLite `app_settings`.
/// Supports LIVE Software Name, Custom Brand Color & Custom Factory Logo.
class AppBrandingService {
  AppBrandingService._();
  static final AppBrandingService instance = AppBrandingService._();

  static const String _settingKey = 'custom_app_name';
  static const String _colorKey = 'custom_brand_color';
  static const String _logoKey = 'custom_brand_logo_path';
  static const String defaultAppName = AppStrings.appName;

  static const List<({String name, Color color})> brandPresets = [
    (name: 'Navy', color: AppColors.navyPrimary),
    (name: 'Royal Blue', color: Color(0xFF1D4ED8)),
    (name: 'Emerald', color: Color(0xFF047857)),
    (name: 'Indigo', color: Color(0xFF4338CA)),
    (name: 'Maroon', color: Color(0xFF881337)),
    (name: 'Charcoal', color: Color(0xFF334155)),
  ];

  final ValueNotifier<String> appNameNotifier = ValueNotifier<String>(defaultAppName);
  final ValueNotifier<Color> brandColorNotifier = ValueNotifier<Color>(AppColors.navyPrimary);
  final ValueNotifier<String?> logoPathNotifier = ValueNotifier<String?>(null);

  String get currentAppName => appNameNotifier.value;
  Color get currentBrandColor => brandColorNotifier.value;
  String? get currentLogoPath => logoPathNotifier.value;

  Future<void> loadSavedName() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key IN (?, ?, ?)',
        whereArgs: [_settingKey, _colorKey, _logoKey],
      );
      for (final r in rows) {
        final key = '${r['setting_key'] ?? ''}';
        final val = ('${r['setting_value'] ?? ''}').trim();
        if (val.isEmpty) continue;
        if (key == _settingKey) {
          appNameNotifier.value = val;
        } else if (key == _colorKey) {
          final argb = int.tryParse(val);
          if (argb != null) brandColorNotifier.value = Color(argb);
        } else if (key == _logoKey) {
          if (await File(val).exists()) {
            logoPathNotifier.value = val;
          }
        }
      }
    } catch (e) {
      debugPrint('Branding load fallback to default: $e');
    }
  }

  Future<void> setAppName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    await _saveSetting(_settingKey, trimmed);
    appNameNotifier.value = trimmed;
  }

  Future<void> setBrandColor(Color color) async {
    await _saveSetting(_colorKey, '${color.toARGB32()}');
    brandColorNotifier.value = color;
  }

  Future<void> setLogoFromFile(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) return;
    final dir = await AppDatabase.instance.getAppStorageDir();
    final ext = p.extension(sourcePath).isEmpty ? '.png' : p.extension(sourcePath);
    final dest = File(p.join(dir.path, 'brand_logo$ext'));
    await src.copy(dest.path);
    await _saveSetting(_logoKey, dest.path);
    logoPathNotifier.value = dest.path;
  }

  Future<void> clearLogo() async {
    final cur = logoPathNotifier.value;
    if (cur != null && await File(cur).exists()) {
      try {
        await File(cur).delete();
      } catch (_) {}
    }
    await _saveSetting(_logoKey, '');
    logoPathNotifier.value = null;
  }

  Future<void> _saveSetting(String key, String value) async {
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
  }

  Future<void> resetToDefault() async {
    await setAppName(defaultAppName);
    await setBrandColor(AppColors.navyPrimary);
    await clearLogo();
  }
}
