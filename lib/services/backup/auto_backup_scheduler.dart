import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';
import '../drive/google_drive_auth_service.dart';
import '../security/audit_log_service.dart';
import 'backup_service.dart';
import 'merge_engine.dart';

class BackupNotificationItem {
  final String title;
  final String detail;
  final DateTime time;
  final bool isError;
  final bool isSuccess;

  const BackupNotificationItem({
    required this.title,
    required this.detail,
    required this.time,
    this.isError = false,
    this.isSuccess = false,
  });
}

/// Smart Cross-Platform Auto-Backup & Multi-Device Notification Scheduler.
///
/// Features:
/// - **Customizable interval:** `0` (Manual Only), `1h`, `2h` (default), `3h`, `6h`
/// - **Smart Change-Detection Fingerprint:** **SKIPS duplicate backup** if zero data changed!
/// - **Live Dashboard Notifiers:** Drive connection, last backup time, notifications log,
///   and remote update notices for the top header pill & notification bell.
class AutoBackupScheduler {
  AutoBackupScheduler._();
  static final AutoBackupScheduler instance = AutoBackupScheduler._();

  static const String _kLastFingerprint = 'auto_backup_last_fingerprint_v1';
  static const String _kLastBackupAt = 'auto_backup_last_time_v1';
  static const String _kIntervalHours = 'auto_backup_interval_hours_v1';
  static const String _kLastSeenRemoteAt = 'auto_backup_last_seen_remote_v1';
  static const String _kLastWeekKey = 'auto_backup_last_week_key_v1';
  static const String _kLastMonthKey = 'auto_backup_last_month_key_v1';
  static const String _kLastYearKey = 'auto_backup_last_year_key_v1';

  final ValueNotifier<bool> connectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> intervalHoursNotifier = ValueNotifier<int>(2);
  final ValueNotifier<String?> lastBackupAtNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<bool> hasPendingChangesNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> pendingBackupCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> pendingRestoreCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<List<RemoteBackupNotice>> pendingRemoteListNotifier =
      ValueNotifier<List<RemoteBackupNotice>>([]);
  final ValueNotifier<bool> isSyncingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String> statusNotifier =
      ValueNotifier<String>('Checking backup status...');
  final ValueNotifier<String?> remoteUpdateNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<List<BackupNotificationItem>> notificationsNotifier =
      ValueNotifier<List<BackupNotificationItem>>([]);

  Timer? _dailyTimer;
  Timer? _periodicTimer;
  Timer? _remoteCheckTimer;
  Timer? _localChangeTimer;
  bool _isRunning = false;
  DateTime? _latestSeenRemoteTime;
  DateTime? _lastRemoteCheckAt;
  static const Duration _remoteCheckCooldown = Duration(minutes: 2);

  void _addNotice(
    String title,
    String detail, {
    bool isError = false,
    bool isSuccess = false,
  }) {
    final current = notificationsNotifier.value;
    final next = [
      BackupNotificationItem(
        title: title,
        detail: detail,
        time: DateTime.now(),
        isError: isError,
        isSuccess: isSuccess,
      ),
      ...current,
    ];
    notificationsNotifier.value = next.take(15).toList();
  }

  Future<void> start() async {
    _scheduleNextDailyRun();
    await refreshStatus();
    _restartPeriodicTimer();
    _remoteCheckTimer?.cancel();
    // Lightweight read-only check every 5 minutes for OTHER devices' uploads.
    _remoteCheckTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(checkForRemoteBackups()),
    );
    _localChangeTimer?.cancel();
    // Purely local SQLite check (0 Drive API calls) so pending backup count stays live.
    _localChangeTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(refreshLocalChangeCount()),
    );
  }

  Future<void> refreshStatus() async {
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      connectedNotifier.value = signedIn;
      final savedInterval = await _readSetting(_kIntervalHours);
      if (savedInterval != null) {
        final parsed = int.tryParse(savedInterval);
        if (parsed != null && [0, 1, 2, 3, 6].contains(parsed)) {
          intervalHoursNotifier.value = parsed;
        }
      }
      lastBackupAtNotifier.value = await _readSetting(_kLastBackupAt);
      // Local-only check (0 Google Drive API calls) to show Up to Date vs Changes Ready
      await refreshLocalChangeCount();
      _updateStatusLine();
    } catch (_) {}
  }

  static const List<String> _trackedTables = [
    'skus',
    'stock_movements',
    'portal_sales',
    'silai_programs',
    'silai_lots',
    'emb_programs',
    'monthly_stock_snapshots',
    'production_manager_docs',
    'checking_press_items',
    'party_ledger_entries',
    'sku_photos',
  ];

  /// Purely local SQLite check (0 Drive API calls) that updates both
  /// [hasPendingChangesNotifier] and exact [pendingBackupCountNotifier].
  Future<int> refreshLocalChangeCount() async {
    try {
      final total = await countTotalBusinessRecords();
      if (total == 0) {
        hasPendingChangesNotifier.value = false;
        pendingBackupCountNotifier.value = 0;
        return 0;
      }
      final curFp = await computeDataFingerprint();
      final lastFp = await _readSetting(_kLastFingerprint);
      final changed = lastFp == null || curFp != lastFp;
      if (!changed) {
        hasPendingChangesNotifier.value = false;
        pendingBackupCountNotifier.value = 0;
        return 0;
      }

      final lastAt = await _readSetting(_kLastBackupAt);
      int pending = 0;
      if (lastAt == null || lastAt.isEmpty) {
        pending = total;
      } else {
        final db = await AppDatabase.instance.database;
        for (final t in _trackedTables) {
          try {
            final col = t == 'monthly_stock_snapshots' ? 'closed_at' : 'updated_at';
            final rows = await db.rawQuery(
              'SELECT COUNT(*) AS cnt FROM $t WHERE $col > ?',
              [lastAt],
            );
            pending += (rows.first['cnt'] as num?)?.toInt() ?? 0;
          } catch (_) {}
        }
        if (pending == 0) pending = 1; // Fingerprint changed (e.g. hard delete)
      }
      hasPendingChangesNotifier.value = true;
      pendingBackupCountNotifier.value = pending;
      return pending;
    } catch (_) {
      return pendingBackupCountNotifier.value;
    }
  }

  void setConnected(bool connected) {
    connectedNotifier.value = connected;
    _addNotice(
      connected ? 'Google Drive Connected' : 'Google Drive Disconnected',
      connected
          ? 'Auto-backup aur multi-device sync ab ready hai.'
          : 'Sirf local backup active hai. Cloud backup ke liye dubara connect karein.',
      isSuccess: connected,
    );
    _updateStatusLine();
  }

  Future<void> setIntervalHours(int hours) async {
    final safe = [0, 1, 2, 3, 6].contains(hours) ? hours : 2;
    intervalHoursNotifier.value = safe;
    await _writeSetting(_kIntervalHours, '$safe');
    _restartPeriodicTimer();
    _addNotice(
      'Backup Schedule Updated',
      safe == 0
          ? 'Auto-backup band kar diya gaya hai (Manual Only).'
          : 'Ab app khuli rehne par har $safe ghante mein smart check hoga.',
      isSuccess: true,
    );
    _updateStatusLine();
  }

  void _updateStatusLine() {
    final hrs = intervalHoursNotifier.value;
    if (hrs == 0) {
      statusNotifier.value = 'Manual backup mode ON (Auto-backup off).';
    } else {
      statusNotifier.value =
          'Auto-backup active: checks every $hrs hour${hrs == 1 ? "" : "s"} (only if data changed).';
    }
  }

  void _restartPeriodicTimer() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    final hrs = intervalHoursNotifier.value;
    if (hrs <= 0) return;
    _periodicTimer = Timer.periodic(
      Duration(hours: hrs),
      (_) => unawaited(runBackupIfChanged(reason: '${hrs}h Auto Check')),
    );
  }

  void dispose() {
    _dailyTimer?.cancel();
    _dailyTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _remoteCheckTimer?.cancel();
    _remoteCheckTimer = null;
    _localChangeTimer?.cancel();
    _localChangeTimer = null;
  }

  /// Fast change-detection fingerprint across all Part 1 operational tables.
  Future<String> computeDataFingerprint() async {
    final db = await AppDatabase.instance.database;
    final parts = <String>[];
    for (final t in _trackedTables) {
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

  /// Read-only check for newer backups uploaded by OTHER devices on Google Drive.
  /// Throttled locally (2-min cooldown) so Drive API quota is NEVER spammed!
  Future<void> checkForRemoteBackups({bool force = false}) async {
    if (!force &&
        _lastRemoteCheckAt != null &&
        DateTime.now().difference(_lastRemoteCheckAt!) < _remoteCheckCooldown) {
      return; // Skip redundant Drive API call within cooldown window.
    }
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      connectedNotifier.value = signedIn;
      if (!signedIn) return;
      _lastRemoteCheckAt = DateTime.now();

      final savedRaw = await _readSetting(_kLastSeenRemoteAt);
      final totalRecords = await countTotalBusinessRecords();
      final pendingList = await MergeEngine.instance.listPendingRemoteUploads(
        sinceIsoUtc: savedRaw,
        includeOwnIfLocalEmpty: totalRecords == 0,
      );
      pendingRemoteListNotifier.value = pendingList;
      pendingRestoreCountNotifier.value = pendingList.length;

      if (pendingList.isEmpty) {
        remoteUpdateNotifier.value = null;
        return;
      }

      final remote = pendingList.first;
      _latestSeenRemoteTime = remote.modifiedTime;
      final localTime = remote.modifiedTime.toLocal();
      final msg =
          '${pendingList.length} device update(s) ready to restore (latest: ${remote.deviceName} at ${localTime.hour.toString().padLeft(2, "0")}:${localTime.minute.toString().padLeft(2, "0")}).';
      if (remoteUpdateNotifier.value != msg) {
        remoteUpdateNotifier.value = msg;
        _addNotice(
          'Restore Available (${pendingList.length})',
          msg,
          isSuccess: true,
        );
      }
    } catch (e) {
      debugPrint('Remote check skipped/offline: $e');
    }
  }

  /// Marks the latest remote backup as seen/restored and clears the banner.
  Future<void> markRemoteBackupSynced() async {
    final ts = (_latestSeenRemoteTime ?? DateTime.now().toUtc()).toIso8601String();
    await _writeSetting(_kLastSeenRemoteAt, ts);
    remoteUpdateNotifier.value = null;
    pendingRestoreCountNotifier.value = 0;
    pendingRemoteListNotifier.value = const [];
  }

  /// Runs safely on app startup: flushes offline queue & checks other devices.
  Future<void> runStartupCatchUp() async {
    if (_isRunning) return;
    _isRunning = true;
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      connectedNotifier.value = signedIn;
      if (!signedIn) {
        _addNotice(
          'Backup Reminder',
          'Google Drive abhi connected nahi hai. Cloud backup ke liye Settings → Backup se connect karein.',
        );
        return;
      }
      await BackupService.instance.flushOfflineQueue();
    } catch (e) {
      debugPrint('Startup sync skipped/offline: $e');
    } finally {
      _isRunning = false;
    }
    // Separate read-only remote check so user gets a Restore notification!
    await checkForRemoteBackups();
  }

  /// Counts total operational records across all Part 1 tables.
  /// Used as an Empty-DB Safety Guard so blank fresh installs never upload
  /// useless 0-record backups to Google Drive!
  Future<int> countTotalBusinessRecords() async {
    final db = await AppDatabase.instance.database;
    var total = 0;
    for (final t in _trackedTables) {
      try {
        final rows = await db.rawQuery('SELECT COUNT(*) AS cnt FROM $t');
        total += (rows.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }
    return total;
  }

  /// Direct 1-click Restore/Merge from Google Drive (Step 1 when both Restore & Backup are pending).
  Future<String> restoreFromDriveNow() async {
    final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
    connectedNotifier.value = signedIn;
    if (!signedIn) {
      throw StateError('Please connect Google Drive first.');
    }
    if (isSyncingNotifier.value) return 'Sync already in progress...';
    isSyncingNotifier.value = true;
    try {
      statusNotifier.value = 'Restoring & merging updates from Google Drive...';
      final merged = await MergeEngine.instance.syncAndMergeFromOtherDevices();
      await markRemoteBackupSynced();
      await refreshLocalChangeCount();
      final summary =
          'Restored +${merged.inserted} new, ~${merged.updated} updated (${merged.conflicts} conflicts logged).';
      statusNotifier.value = '✓ $summary';
      _addNotice('Restore & Merge Complete', summary, isSuccess: true);
      return summary;
    } finally {
      isSyncingNotifier.value = false;
    }
  }

  /// Unified 1-click Smart Sync & Merge (Backup + Restore + Users Directory):
  /// 1. Pulls & non-destructively merges ALL other devices' `.db` snapshots.
  /// 2. Syncs `Logs/users_directory.json` (all 4 platforms' Names & Phones, ZERO PINs!).
  /// 3. If local business data changed (> 0 records), backs up & uploads consolidated
  ///    Daily / Weekly / Monthly / Yearly + DeviceSync files!
  Future<String> syncAllNow({String reason = 'Sync & Merge All'}) async {
    final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
    connectedNotifier.value = signedIn;
    if (!signedIn) {
      throw StateError('Please connect Google Drive first.');
    }
    isSyncingNotifier.value = true;
    try {
      int inserted = 0;
      int updated = 0;
      String? mergeWarning;
      try {
        final merged = await MergeEngine.instance.syncAndMergeFromOtherDevices();
        inserted = merged.inserted;
        updated = merged.updated;
        await markRemoteBackupSynced();
      } catch (e) {
        mergeWarning = e.toString();
      }

      // Always sync all users' profiles across Windows/macOS/Android/iOS even with 0 records!
      final userCount = await AuditLogService.instance.syncUsersDirectoryWithDrive();

      // Only upload business backup if local records > 0 AND data actually changed!
      final didBackup = await runBackupIfChanged(reason: reason);
      final summary =
          'Synced $userCount user/device(s) • Merged +$inserted new, ~$updated updated • '
          '${didBackup ? "New changes backed up!" : "Backup up to date."}'
          '${mergeWarning != null ? " (Merge note: $mergeWarning)" : ""}';
      statusNotifier.value = summary;
      _addNotice('Sync & Merge Complete', summary, isSuccess: mergeWarning == null);
      return summary;
    } finally {
      isSyncingNotifier.value = false;
    }
  }

  /// Smart backup:
  /// 1. **Empty-DB Safety Guard:** NEVER uploads a 0-record blank DB!
  /// 2. **Change-Detection Fingerprint:** Skips duplicate backup if NO data changed!
  /// Returns `true` if a new backup was taken, `false` if skipped.
  Future<bool> runBackupIfChanged({
    String reason = 'Auto Check',
    bool force = false,
  }) async {
    if (_isRunning) return false;
    _isRunning = true;
    try {
      final totalRecords = await countTotalBusinessRecords();
      if (totalRecords == 0) {
        final msg =
            '$reason: Abhi 0 records hain — empty backup block kar diya gaya (existing Drive backups 100% safe hain!).';
        statusNotifier.value = msg;
        _addNotice('Empty Backup Blocked (Safe Guard)', msg);
        return false;
      }

      final currentFp = await computeDataFingerprint();
      final lastFp = await _readSetting(_kLastFingerprint);

      if (!force && lastFp != null && lastFp == currentFp) {
        hasPendingChangesNotifier.value = false;
        pendingBackupCountNotifier.value = 0;
        final msg = '$reason: Already backed up — koi naya change nahi (0 Drive API calls).';
        statusNotifier.value = msg;
        _addNotice('Up to Date (Skipped)', msg);
        return false;
      }

      statusNotifier.value = '$reason: Backup & upload chal raha hai...';
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      connectedNotifier.value = signedIn;

      final now = DateTime.now();
      await BackupService.instance.createVerifiedLocalBackup(
        backupType: 'daily',
        uploadToDrive: false,
      );
      if (signedIn) {
        // 1. Single consolidated DAILY file (replaces same day's file in-place: zero clutter!)
        await MergeEngine.instance.createPeriodArchive(
          tier: 'daily',
          referenceDate: now,
        );
        await AuditLogService.instance.log(
          action: 'ARCHIVE',
          table: 'period_archives',
          recordId: AppDateUtils.toIsoDate(now),
          summary: 'Background Daily archive updated in Drive/Daily/',
        );
        // 2. Single consolidated WEEKLY / MONTHLY / YEARLY file (updated in-place!)
        final curWeek = AppDateUtils.weekRange(now).key;
        final curMonth = AppDateUtils.monthRange(now).key;
        final curYear = AppDateUtils.yearRange(now, financialYear: AppConfig.useFinancialYearByDefault).key;
        if (await _readSetting(_kLastWeekKey) != curWeek || now.weekday == DateTime.sunday) {
          await MergeEngine.instance.createPeriodArchive(tier: 'weekly', referenceDate: now);
          await _writeSetting(_kLastWeekKey, curWeek);
          await AuditLogService.instance.log(
            action: 'ARCHIVE',
            table: 'period_archives',
            recordId: curWeek,
            summary: 'Background Weekly archive updated in Drive/Weekly/',
          );
        }
        if (await _readSetting(_kLastMonthKey) != curMonth) {
          await MergeEngine.instance.createPeriodArchive(tier: 'monthly', referenceDate: now);
          await _writeSetting(_kLastMonthKey, curMonth);
          await AuditLogService.instance.log(
            action: 'ARCHIVE',
            table: 'period_archives',
            recordId: curMonth,
            summary: 'Background Monthly archive updated in Drive/Monthly/',
          );
        }
        if (await _readSetting(_kLastYearKey) != curYear) {
          await MergeEngine.instance.createPeriodArchive(tier: 'yearly', referenceDate: now);
          await _writeSetting(_kLastYearKey, curYear);
          await AuditLogService.instance.log(
            action: 'ARCHIVE',
            table: 'period_archives',
            recordId: curYear,
            summary: 'Background Yearly archive updated in Drive/Yearly/',
          );
        }
        // 3. Per-device sync snapshot for multi-device notifications
        await BackupService.instance.createVerifiedLocalBackup(
          backupType: 'device_sync',
          uploadToDrive: true,
        );
        // 4. Clean human-readable users directory manifest on Drive (NO PINs/passwords!)
        await AuditLogService.instance.uploadUsersDirectoryToDrive();
        await BackupService.instance.flushOfflineQueue();
      }

      final nowIso = AppDateUtils.nowIsoUtc();
      await _writeSetting(_kLastFingerprint, currentFp);
      await _writeSetting(_kLastBackupAt, nowIso);
      lastBackupAtNotifier.value = nowIso;
      hasPendingChangesNotifier.value = false;
      pendingBackupCountNotifier.value = 0;

      final okMsg = signedIn
          ? 'Backup verified & uploaded to Google Drive!'
          : 'Local backup verified in OM_MAVTAR_Backups/ (Drive not connected).';
      statusNotifier.value = '✓ $okMsg';
      _addNotice(
        signedIn ? 'Cloud Backup Complete' : 'Local Backup Complete',
        okMsg,
        isSuccess: true,
      );
      await AuditLogService.instance.log(
        action: 'BACKUP',
        table: 'backups',
        recordId: nowIso,
        summary: '$reason — $okMsg',
      );
      return true;
    } catch (e) {
      final errMsg = 'Backup warning: $e';
      statusNotifier.value = errMsg;
      _addNotice('Backup Failed', errMsg, isError: true);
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
