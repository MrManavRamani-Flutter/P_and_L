import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../drive/google_drive_auth_service.dart';
import 'backup_service.dart';
import 'merge_engine.dart';

/// Manages:
/// - App-launch catch-up (offline queue flush + two-way device sync)
/// - Scheduled daily backup timer (default 8:00 PM)
/// - Safe app-close backup hook (called by window_manager on Windows/macOS)
class AutoBackupScheduler {
  AutoBackupScheduler._();
  static final AutoBackupScheduler instance = AutoBackupScheduler._();

  Timer? _dailyTimer;
  bool _isRunning = false;

  void start() {
    _scheduleNextDailyRun();
  }

  void dispose() {
    _dailyTimer?.cancel();
    _dailyTimer = null;
  }

  /// Runs safely on app startup: flushes offline queue & merges other devices.
  Future<void> runStartupCatchUp() async {
    if (_isRunning) return;
    _isRunning = true;
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      if (!signedIn) return;
      await BackupService.instance.flushOfflineQueue();
      await MergeEngine.instance.syncAndMergeFromOtherDevices();
    } catch (e) {
      debugPrint('Startup sync skipped/offline: $e');
    } finally {
      _isRunning = false;
    }
  }

  /// Runs daily backup + uploads this device's sync file to Google Drive.
  Future<void> runDailyBackupAndSync() async {
    if (_isRunning) return;
    _isRunning = true;
    try {
      await BackupService.instance.createVerifiedLocalBackup(
        backupType: 'daily',
        uploadToDrive: true,
      );
      await BackupService.instance.createVerifiedLocalBackup(
        backupType: 'device_sync',
        uploadToDrive: true,
      );
      await BackupService.instance.flushOfflineQueue();
    } finally {
      _isRunning = false;
    }
  }

  /// Called on Windows/macOS window close event (before exiting process).
  Future<void> runOnAppCloseBackup() async {
    try {
      await runDailyBackupAndSync();
    } catch (e) {
      debugPrint('On-close backup queued locally: $e');
    }
  }

  void _scheduleNextDailyRun() {
    _dailyTimer?.cancel();
    final now = DateTime.now();
    var target = DateTime(
      now.year,
      now.month,
      now.day,
      AppConfig.defaultDailyBackupHour,
      AppConfig.defaultDailyBackupMinute,
    );
    if (target.isBefore(now)) {
      target = target.add(const Duration(days: 1));
    }
    final delay = target.difference(now);
    _dailyTimer = Timer(delay, () async {
      await runDailyBackupAndSync();
      _scheduleNextDailyRun();
    });
  }
}

