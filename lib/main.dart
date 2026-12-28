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
import 'services/import/excel_seed_import_service.dart';

Future<void> main() async {
  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      // Global Flutter framework error catcher (prevents sudden crashes)
      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        debugPrint('FlutterError caught safely: ${details.exceptionAsString()}');
      };

      // Global async / platform error catcher
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        debugPrint('PlatformError caught safely: $error');
        return true; // Mark handled so runtime never terminates abruptly
      };

      // Clean fallback widget instead of red crash screen
      ErrorWidget.builder = (FlutterErrorDetails details) {
        return const Material(
          color: AppColors.surfaceMuted,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Text(
                'Something went wrong displaying this section. Please go back or refresh.',
                softWrap: true,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        );
      };

      // Initialize local offline-first SQLite live database safely
      try {
        await AppDatabase.instance.open();
        await AppBrandingService.instance.loadSavedName();
        await ExcelSeedImportService.instance.importIfEmpty();
      } catch (e) {
        debugPrint('Database init warning: $e');
      }

      // On Windows & macOS, intercept window close to trigger safe auto-backup
      if (DeviceInfoUtils.isDesktop) {
        try {
          await windowManager.ensureInitialized();
          await windowManager.setPreventClose(true);
          windowManager.addListener(_DesktopCloseBackupListener());
        } catch (e) {
          debugPrint('Window manager init skipped: $e');
        }
      }

      // Start daily scheduler + catch-up sync from Google Drive (non-blocking)
      AutoBackupScheduler.instance.start();
      AutoBackupScheduler.instance.runStartupCatchUp();

      runApp(const EmbroideryProApp());
    },
    (Object error, StackTrace stack) {
      debugPrint('Uncaught zone error handled safely: $error');
    },
  );
}

class _DesktopCloseBackupListener with WindowListener {
  @override
  Future<void> onWindowClose() async {
    try {
      await AutoBackupScheduler.instance.runOnAppCloseBackup();
      await AppDatabase.instance.closeSafely();
    } catch (e) {
      debugPrint('Safe close cleanup warning: $e');
    } finally {
      await windowManager.destroy();
    }
  }
}
