import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/theme/theme.dart';
import 'core/utils/device_info_utils.dart';
import 'data/database/app_database.dart';
import 'services/backup/auto_backup_scheduler.dart';
import 'services/branding/app_branding_service.dart';
import 'services/branding/app_preferences_service.dart';
import 'services/branding/app_theme_service.dart';
import 'services/import/excel_seed_import_service.dart';

Future<void> main() async {
  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        debugPrint('FlutterError caught safely: ${details.exceptionAsString()}');
      };

      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        debugPrint('PlatformError caught safely: $error');
        return true;
      };

      ErrorWidget.builder = (FlutterErrorDetails details) {
        final isDark = AppThemeService.instance.isDark;
        return Material(
          color: isDark ? const Color(0xFF1E293B) : AppColors.surfaceMuted,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'Something went wrong displaying this section. Please go back or refresh.',
                softWrap: true,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isDark ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        );
      };

      try {
        await AppDatabase.instance.open();
        await AppBrandingService.instance.loadSavedName();
        await AppThemeService.instance.loadSavedTheme();
        await AppPreferencesService.instance.loadPreferences();
        await ExcelSeedImportService.instance.importIfEmpty();
      } catch (e) {
        debugPrint('Database init warning: $e');
      }

      if (DeviceInfoUtils.isDesktop) {
        try {
          await windowManager.ensureInitialized();
          await windowManager.setPreventClose(true);
          await windowManager.setTitle(AppBrandingService.instance.currentAppName);
          windowManager.addListener(_DesktopCloseBackupListener());
        } catch (e) {
          debugPrint('Window manager init skipped: $e');
        }
      }

      AutoBackupScheduler.instance.start();
      unawaited(AutoBackupScheduler.instance.runStartupCatchUp());

      runApp(const EmbroideryProApp());
    },
    (Object error, StackTrace stack) {
      debugPrint('Uncaught zone error handled safely: $error');
    },
  );
}

/// Crash-safe desktop shutdown listener.
///
/// Fix for EXC_BAD_ACCESS (SIGSEGV) in DartWorker during macOS close:
/// 1. Prevent re-entrant close calls (`_isClosing`).
/// 2. Stop background backup timer BEFORE touching SQLite.
/// 3. Checkpoint WAL safely with a timeout (no concurrent native FFI close race).
/// 4. Close DB, wait briefly for worker isolate to release pointers, then exit cleanly.
class _DesktopCloseBackupListener with WindowListener {
  bool _isClosing = false;

  @override
  Future<void> onWindowClose() async {
    if (_isClosing) return;
    _isClosing = true;

    try {
      AutoBackupScheduler.instance.dispose();
      await AppDatabase.instance
          .checkpointWal()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
      await AppDatabase.instance
          .closeSafely()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
      await Future<void>.delayed(const Duration(milliseconds: 120));
    } catch (e) {
      debugPrint('Safe close cleanup warning: $e');
    } finally {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }
}
