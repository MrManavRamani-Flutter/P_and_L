import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';
import '../drive/google_drive_auth_service.dart';
import 'backup_service.dart';
import 'merge_engine.dart';

/// Smart Cross-Platform Auto-Backup & Multi-Device Notification Scheduler.
///
/// Features:
/// - **Every 2 hours (while app is open):** Checks if local data actually changed
///   via lightweight SQL fingerprint. **SKIPS backup if zero changes!**
/// - **Daily scheduled backup (default 8:00 PM)**
/// - **App-launch catch-up & remote update check:** Flushes offline queue,
///   checks other devices' uploads in `DeviceSync/`, and posts a live notice
///   via [remoteUpdateNotifier] when new changes arrive from another device!
class AutoBackupScheduler {
  AutoBackupScheduler._();
  static final AutoBackupScheduler instance = AutoBackupScheduler._();

  static const String _kLastFingerprint = 'auto_backup_last_fingerprint_v1';
  static const String _kLastBackupAt = 'auto_backup_last_time_v1';

  final ValueNotifier<String> statusNotifier =
      ValueNotifier<String>('Auto-backup active: checks every 2 hours (only if data changed).');
  final ValueNotifier<String?> remoteUpdateNotifier = ValueNotifier<String?>(null);

  Timer? _dailyTimer;
  Timer? _periodicTimer;
  bool _isRunning = false;

  void start() {
    _scheduleNextDailyRun();
    _periodicTimer?.cancel();
    // Auto-check every 2 hours while app is open (only backs up if data changed).
    _periodicTimer = Timer.periodic(
      const Duration(hours: 2),
      (_) => unawaited(runBackupIfChanged(reason: '2-Hour Auto Check')),
    );
  }

  void dispose() {
    _dailyTimer?.cancel();
    _dailyTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
  }

  /// Fast change-detection fingerprint across all Part 1 operational tables.
  Future<String> computeDataFingerprint() async {
    final db = await AppDatabase.instance.database;
    final parts = <String>[];
    const tables = [
      'skus',
      'stock_movements',
      'portal_sales',
      'silai_programs',
      'silai_lots',
      'emb_programs',
      'monthly_stock_snapshots',
    ];
    for (final t in tables) {
      try {
        final col = t == 'monthly_stock_snapshots' ? 'closed_at' : 'updated_at';
        final rows = await db.rawQuery(
          'SELECT COUNT(*) AS cnt, COALESCE(MAX($col), "") AS latest FROM $t',
        );
        final cnt = rows.first['cnt'];
        final latest = rows.first['latest'];
        parts.add('$t:$cnt:$latest');
      } catch (_) {
        parts.add('$t:0:');
      }
    }
    return parts.join('|');
  }

  Future<String?> _readSetting(String key) async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        columns: ['setting_value'],
        where: 'setting_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isNotEmpty) return rows.first['setting_value'] as String?;
    } catch (_) {}
    return null;
  }

  Future<void> _writeSetting(String key, String value) async {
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
    } catch (_) {}
  }

  /// Runs safely on app startup: flushes offline queue & checks other devices.
  Future<void> runStartupCatchUp() async {
    if (_isRunning) return;
    _isRunning = true;
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      if (!signedIn) return;
      await BackupService.instance.flushOfflineQueue();
      final merged = await MergeEngine.instance.syncAndMergeFromOtherDevices();
      if (merged.inserted > 0 || merged.updated > 0) {
        remoteUpdateNotifier.value =
            'New data synced from another device: +${merged.inserted} new, ~${merged.updated} updated!';
      }
    } catch (e) {
      debugPrint('Startup sync skipped/offline: $e');
    } finally {
      _isRunning = false;
    }
  }

  /// Smart backup: skips completely if NO data changed since last backup!
  /// Returns `true` if a new backup was taken, `false` if skipped.
  Future<bool> runBackupIfChanged({
    String reason = 'Auto Check',
    bool force = false,
  }) async {
    if (_isRunning) return false;
    _isRunning = true;
    try {
      final currentFp = await computeDataFingerprint();
      final lastFp = await _readSetting(_kLastFingerprint);

      if (!force && lastFp != null && lastFp == currentFp) {
        statusNotifier.value =
            '$reason: Koi naya change nahi mila — duplicate backup skip kiya gaya.';
        return false;
      }

      statusNotifier.value = '$reason: Backup & upload chal raha hai...';
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();

      await BackupService.instance.createVerifiedLocalBackup(
        backupType: 'daily',
        uploadToDrive: signedIn,
      );
      if (signedIn) {
        await BackupService.instance.createVerifiedLocalBackup(
          backupType: 'device_sync',
          uploadToDrive: true,
        );
        await BackupService.instance.flushOfflineQueue();
      }

      final nowIso = AppDateUtils.nowIsoUtc();
      await _writeSetting(_kLastFingerprint, currentFp);
      await _writeSetting(_kLastBackupAt, nowIso);
      statusNotifier.value = signedIn
          ? '✓ Backup verified & uploaded to Google Drive!'
          : '✓ Local backup verified in OM_MAVTAR_Backups/ (Drive not signed in).';
      return true;
    } catch (e) {
      statusNotifier.value = 'Backup warning (saved locally if possible): $e';
      return false;
    } finally {
      _isRunning = false;
    }
  }

  /// Runs manual/daily backup immediately (checks change only when force=false).
  Future<void> runDailyBackupAndSync({bool force = true}) async {
    await runBackupIfChanged(reason: 'Daily Backup', force: force);
  }

  Future<String?> getLastBackupTimestamp() => _readSetting(_kLastBackupAt);

  void dismissRemoteNotice() {
    remoteUpdateNotifier.value = null;
  }

  Future<void> runOnAppCloseBackup() async {
    try {
      await runBackupIfChanged(reason: 'App Close Backup', force: false);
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
    _dailyTimer = Timer(target.difference(now), () async {
      await runBackupIfChanged(reason: '8:00 PM Daily Backup', force: false);
      _scheduleNextDailyRun();
    });
  }
}
