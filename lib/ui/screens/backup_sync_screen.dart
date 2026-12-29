import 'package:flutter/material.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';

import '../../core/config/google_drive_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/backup/restore_service.dart';
import '../../services/drive/google_drive_auth_service.dart';
import '../../services/drive/google_drive_service.dart';
import '../widgets/widgets.dart';

/// Clean, simple 2-State Google Drive Backup & Auto-Sync screen:
/// - **NOT Connected:** Focused Step-1 connect screen (zero clutter!)
/// - **Connected:** Clean dashboard with Backup Now, Sync, Disconnect,
///   customizable Auto-Backup interval (Manual / 1h / 2h / 3h / 6h),
///   Period Archives, and recent backup activity log.
class BackupSyncScreen extends StatefulWidget {
  const BackupSyncScreen({super.key});

  @override
  State<BackupSyncScreen> createState() => _BackupSyncScreenState();
}

class _BackupSyncScreenState extends State<BackupSyncScreen> {
  bool _connected = false;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    await AutoBackupScheduler.instance.refreshStatus();
    final ok = await GoogleDriveAuthService.instance.isSignedIn();
    if (mounted) {
      setState(() => _connected = ok);
      AutoBackupScheduler.instance.connectedNotifier.value = ok;
    }
    if (ok) {
      AutoBackupScheduler.instance.checkForRemoteBackups();
    }
  }

  Future<void> _runAction(String label, Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _statusMessage = '$label...';
      _statusIsError = false;
    });
    try {
      final msg = await action();
      if (mounted) {
        setState(() {
          _statusMessage = msg;
          _statusIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Error: $e';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectDrive() async {
    await _runAction('Connecting Google Drive', () async {
      await GoogleDriveAuthService.instance.getAuthenticatedClient(interactive: true);
      AutoBackupScheduler.instance.setConnected(true);
      await _checkAuth();
      return 'Google Drive connected successfully!';
    });
  }

  Future<void> _disconnectDrive() async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Disconnect Google Drive?',
      message: 'Cloud auto-backup pause ho jayega. Aapke local backups safe rahenge.',
      confirmLabel: 'Disconnect',
      destructive: true,
    );
    if (!ok) return;
    await _runAction('Disconnecting Google Drive', () async {
      await GoogleDriveAuthService.instance.signOut();
      AutoBackupScheduler.instance.setConnected(false);
      await _checkAuth();
      return 'Google Drive disconnected. Local backup still active.';
    });
  }

  String _formatLastBackup(String? iso) {
    if (iso == null || iso.isEmpty) return 'Not backed up yet';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final sched = AutoBackupScheduler.instance;

    return AppPageContainer(
      title: 'Google Drive Backup & Auto-Sync',
      subtitle: 'Device: ${DeviceInfoUtils.deviceId}  •  Simple, safe & duplicate-free backups',
      actions: [
        AppStatusBadge(
          label: _connected ? 'Connected' : 'Not Connected',
          tone: _connected ? AppStatusTone.success : AppStatusTone.warning,
          icon: _connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        ),
        ValueListenableBuilder<int>(
          valueListenable: sched.intervalHoursNotifier,
          builder: (_, hrs, __) => AppStatusBadge(
            label: hrs == 0 ? 'Manual Only' : 'Auto: Every ${hrs}h',
            tone: hrs == 0 ? AppStatusTone.neutral : AppStatusTone.info,
            icon: Icons.schedule_outlined,
          ),
        ),
      ],
      children: [
        // Remote update notification banner (only if another device uploaded new data)
        ValueListenableBuilder<String?>(
          valueListenable: sched.remoteUpdateNotifier,
          builder: (context, notice, _) {
            if (notice == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: AppInfoBanner(
                title: 'New Update From Another Device!',
                message: notice,
                tone: AppStatusTone.success,
                icon: Icons.notifications_active_outlined,
              ),
            );
          },
        ),
        if (_statusMessage != null) ...[
          AppInfoBanner(
            title: _statusIsError ? 'Action Failed' : 'Status',
            message: _statusMessage!,
            tone: _statusIsError ? AppStatusTone.danger : AppStatusTone.info,
            icon: _statusIsError ? Icons.error_outline : Icons.check_circle_outline,
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // --- STATE A: NOT CONNECTED (Clean, focused Step 1 UI) ---
        if (!_connected) ...[
          AppSectionCard(
            title: 'Step 1: Connect Your Google Drive',
            subtitle: 'Pehle apna backup Gmail connect karein, uske baad auto-backup & sync unlock honge',
            icon: Icons.cloud_upload_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '• Sirf app ki backup files Google Drive par save hoti hain (private & safe).\n'
                  '• Connect hone ke baad auto-backup har set time par sirf tab backup lega jab data change ho.\n'
                  '• Bina internet ke bhi aapka data PC/Mobile ke local backup folder mein safe rehta hai.',
                  style: TextStyle(fontSize: 13, height: 1.55),
                ),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    AppPrimaryButton(
                      label: 'Connect Google Drive',
                      icon: Icons.login,
                      isLoading: _busy,
                      onPressed: _busy ? null : _connectDrive,
                    ),
                    AppSecondaryButton(
                      label: 'Take Local Backup Now',
                      icon: Icons.save_outlined,
                      onPressed: _busy
                          ? null
                          : () => _runAction('Creating local backup', () async {
                                final ok = await sched.runBackupIfChanged(
                                  reason: 'Manual Local Backup',
                                  force: true,
                                );
                                return ok
                                    ? 'Local backup saved safely in OM_MAVTAR_Backups/!'
                                    : 'Backup skipped.';
                              }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ]

        // --- STATE B: CONNECTED (Clean full Backup & Schedule dashboard) ---
        else ...[
          AppSectionCard(
            title: 'Cloud Backup & Sync Actions',
            subtitle: 'Har device apna alag folder likhta hai — kabhi overwrite nahi hota',
            icon: Icons.cloud_done_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<String?>(
                  valueListenable: sched.lastBackupAtNotifier,
                  builder: (_, lastAt, __) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: AppStatRow(
                      label: 'Last Backup',
                      value: _formatLastBackup(lastAt),
                    ),
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: sched.hasPendingChangesNotifier,
                      builder: (_, hasChanges, __) => AppPrimaryButton(
                        label: hasChanges ? 'Backup Now (New Changes)' : 'Up to Date (No Changes)',
                        icon: hasChanges ? Icons.backup_outlined : Icons.check_circle_outline,
                        isLoading: _busy,
                        onPressed: (_busy || !hasChanges)
                            ? null
                            : () => _runAction('Checking changes & backing up', () async {
                                  final didBackup = await sched.runBackupIfChanged(
                                    reason: 'Manual Smart Backup',
                                  );
                                  await _checkAuth();
                                  return didBackup
                                      ? 'New changes backed up & uploaded to Google Drive!'
                                      : sched.statusNotifier.value;
                                }),
                      ),
                    ),
                    AppSecondaryButton(
                      label: 'Sync & Merge Devices',
                      icon: Icons.sync,
                      onPressed: _busy
                          ? null
                          : () => _runAction('Syncing other devices', () async {
                                final s =
                                    await MergeEngine.instance.syncAndMergeFromOtherDevices();
                                await sched.markRemoteBackupSynced();
                                return 'Merged: +${s.inserted} new, ~${s.updated} updated, ${s.conflicts} conflicts.';
                              }),
                    ),
                    AppSecondaryButton(
                      label: 'Disconnect',
                      icon: Icons.logout,
                      onPressed: _busy ? null : _disconnectDrive,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSectionCard(
            title: 'Auto-Backup Schedule',
            subtitle: 'Choose karein kitne time mein auto check ho (sirf changes hone par backup lega)',
            icon: Icons.schedule_outlined,
            child: ValueListenableBuilder<int>(
              valueListenable: sched.intervalHoursNotifier,
              builder: (_, currentHrs, __) {
                const options = [
                  (0, 'Manual Only'),
                  (1, 'Every 1 hour'),
                  (2, 'Every 2 hours'),
                  (3, 'Every 3 hours'),
                  (6, 'Every 6 hours'),
                ];
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: options.map((opt) {
                    final (hrs, label) = opt;
                    return ChoiceChip(
                      label: Text(label),
                      selected: currentHrs == hrs,
                      onSelected: _busy ? null : (_) => sched.setIntervalHours(hrs),
                    );
                  }).toList(),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const _GoogleDriveRestoreCard(),
          const SizedBox(height: AppSpacing.lg),
          AppSectionCard(
            title: 'Period Archives (Optional)',
            subtitle: 'Creates safe sealed archives — NEVER deletes live data',
            icon: Icons.archive_outlined,
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                AppSecondaryButton(
                  label: 'Weekly Merge',
                  icon: Icons.calendar_view_week,
                  onPressed: _busy
                      ? null
                      : () => _runAction('Creating Weekly Archive', () async {
                            final f = await MergeEngine.instance.createPeriodArchive(
                                tier: 'weekly', referenceDate: DateTime.now());
                            return 'Weekly Archive created: ${f.uri.pathSegments.last}';
                          }),
                ),
                AppSecondaryButton(
                  label: 'Monthly Merge',
                  icon: Icons.calendar_month,
                  onPressed: _busy
                      ? null
                      : () => _runAction('Creating Monthly Archive', () async {
                            final f = await MergeEngine.instance.createPeriodArchive(
                                tier: 'monthly', referenceDate: DateTime.now());
                            return 'Monthly Archive created: ${f.uri.pathSegments.last}';
                          }),
                ),
                AppSecondaryButton(
                  label: 'Yearly Merge',
                  icon: Icons.event_note,
                  onPressed: _busy
                      ? null
                      : () => _runAction('Creating Yearly Archive', () async {
                            final f = await MergeEngine.instance.createPeriodArchive(
                                tier: 'yearly', referenceDate: DateTime.now());
                            return 'Yearly Archive created: ${f.uri.pathSegments.last}';
                          }),
                ),
              ],
            ),
          ),
        ],

        // --- Recent Backup Activity Log (visible in both states) ---
        const SizedBox(height: AppSpacing.lg),
        ValueListenableBuilder<List<BackupNotificationItem>>(
          valueListenable: sched.notificationsNotifier,
          builder: (context, items, _) {
            if (items.isEmpty) return const SizedBox.shrink();
            return AppSectionCard(
              title: 'Recent Backup Notifications',
              icon: Icons.history_outlined,
              child: Column(
                children: items.take(5).map((n) {
                  final color = n.isError
                      ? AppColors.loss
                      : n.isSuccess
                          ? AppColors.profit
                          : AppColors.info;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          n.isError
                              ? Icons.error_outline
                              : n.isSuccess
                                  ? Icons.check_circle_outline
                                  : Icons.info_outline,
                          size: 16,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${n.title}  •  ${DateFormat('dd MMM, hh:mm a').format(n.time)}',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                              ),
                              Text(
                                n.detail,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _GoogleDriveRestoreCard extends StatefulWidget {
  const _GoogleDriveRestoreCard();

  @override
  State<_GoogleDriveRestoreCard> createState() => _GoogleDriveRestoreCardState();
}

class _GoogleDriveRestoreCardState extends State<_GoogleDriveRestoreCard> {
  String _tier = 'daily';
  bool _loading = false;
  bool _restoring = false;
  String? _message;
  List<drive.File> _files = [];

  List<String> _segmentsForTier(String tier) {
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    return switch (tier) {
      'daily' => [GoogleDriveConfig.dailyFolder, '${now.year}', mm],
      'weekly' => [GoogleDriveConfig.weeklyFolder, '${now.year}'],
      'monthly' => [GoogleDriveConfig.monthlyFolder, '${now.year}'],
      _ => [GoogleDriveConfig.yearlyFolder],
    };
  }

  Future<void> _loadDriveBackups() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final list = await GoogleDriveService.instance.listFilesInPath(_segmentsForTier(_tier));
      final dbFiles = list.where((f) => (f.name ?? '').endsWith('.db')).toList();
      if (mounted) {
        setState(() {
          _files = dbFiles;
          _message = dbFiles.isEmpty
              ? 'Is folder ($_tier) mein abhi koi backup file nahi mili.'
              : '${dbFiles.length} backup file(s) mili.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Error loading Drive backups: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _restoreFile(drive.File file) async {
    final id = file.id;
    final name = file.name ?? 'backup.db';
    if (id == null) return;

    final ok = await AppConfirmDialog.show(
      context,
      title: 'Restore from Google Drive?',
      message:
          'File: $name\n\nPehle automatic "pre_restore" safety backup local disk par banega, phir integrity check ke baad safe restore hoga.',
      confirmLabel: 'Restore Now',
      destructive: true,
    );
    if (!ok) return;

    setState(() => _restoring = true);
    try {
      await RestoreService.instance.restoreFromDriveFile(
        driveFileId: id,
        fileName: name,
      );
      if (!mounted) return;
      AppSnackbar.success(context, 'Restored "$name" safely from Google Drive!');
      setState(() => _message = '✓ Restored "$name" successfully!');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Restore failed (safely rolled back): $e');
      setState(() => _message = 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  String _fmtBytes(String? rawSize) {
    final bytes = int.tryParse(rawSize ?? '') ?? 0;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return AppSectionCard(
      title: 'Restore From Google Drive (Safe 8-Step Restore)',
      subtitle: 'Automatic pre_restore safety backup + integrity check + instant rollback',
      icon: Icons.cloud_download_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final t in const ['daily', 'weekly', 'monthly', 'yearly'])
                ChoiceChip(
                  label: Text(t[0].toUpperCase() + t.substring(1)),
                  selected: _tier == t,
                  onSelected: (_loading || _restoring)
                      ? null
                      : (_) => setState(() {
                            _tier = t;
                            _files = [];
                          }),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppPrimaryButton(
            label: 'Load Backups from Google Drive',
            icon: Icons.cloud_sync_outlined,
            isLoading: _loading,
            onPressed: (_loading || _restoring) ? null : _loadDriveBackups,
          ),
          if (_message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _message!,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_files.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            ..._files.map((f) {
              final mod = f.modifiedTime?.toLocal();
              final modStr = mod == null ? '' : DateFormat('dd MMM yyyy, hh:mm a').format(mod);
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.storage_outlined, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name ?? 'backup.db',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          Text(
                            '${_fmtBytes(f.size)}${modStr.isEmpty ? "" : "  •  $modStr"}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AppSecondaryButton(
                      label: _restoring ? 'Restoring...' : 'Restore',
                      icon: Icons.restore,
                      onPressed: _restoring ? null : () => _restoreFile(f),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
