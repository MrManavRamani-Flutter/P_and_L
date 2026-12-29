import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/drive/google_drive_auth_service.dart';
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
