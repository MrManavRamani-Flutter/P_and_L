import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/backup/restore_service.dart';
import '../../services/drive/google_drive_service.dart';
import '../widgets/widgets.dart';

/// Clean, full-screen Backup Status, Guided Sync, Point-in-Time Rollback &
/// Conflict Recovery Center.
class BackupNotificationsScreen extends StatefulWidget {
  final VoidCallback onOpenBackupSettings;

  const BackupNotificationsScreen({
    super.key,
    required this.onOpenBackupSettings,
  });

  @override
  State<BackupNotificationsScreen> createState() => _BackupNotificationsScreenState();
}

class _BackupNotificationsScreenState extends State<BackupNotificationsScreen> {
  List<DriveSnapshotEntry> _snapshots = const [];
  bool _loadingSnapshots = false;
  bool _snapshotsLoadedOnce = false;
  List<Map<String, Object?>> _conflicts = const [];

  @override
  void initState() {
    super.initState();
    _loadConflicts();
  }

  Future<void> _loadConflicts() async {
    final rows = await MergeEngine.instance.listConflictLogs();
    if (mounted) setState(() => _conflicts = rows);
  }

  Future<void> _loadSnapshots() async {
    setState(() => _loadingSnapshots = true);
    try {
      final list = await GoogleDriveService.instance.listPeriodSnapshots();
      if (mounted) {
        setState(() {
          _snapshots = list;
          _snapshotsLoadedOnce = true;
        });
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Could not load Drive snapshots: $e');
    } finally {
      if (mounted) setState(() => _loadingSnapshots = false);
    }
  }

  Future<void> _confirmAndRollback(DriveSnapshotEntry snap) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Rollback to ${snap.name}?',
      message:
          'Aapka live database "${snap.name}" (${snap.tier}) par restore ho jayega. '
          'Pehle automatic safety backup (pre_restore) local disk par save hoga.',
      confirmLabel: 'Yes, Rollback',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await RestoreService.instance.restoreFromDriveFile(
        driveFileId: snap.id,
        fileName: snap.name,
      );
      await AutoBackupScheduler.instance.refreshStatus();
      await _loadConflicts();
      if (mounted) {
        AppSnackbar.success(context, 'Restored successfully from ${snap.name}!');
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Rollback failed: $e');
    }
  }

  Future<void> _recoverConflict(String conflictUuid, String table) async {
    try {
      await MergeEngine.instance.recoverConflictVersion(conflictUuid);
      await AutoBackupScheduler.instance.refreshLocalChangeCount();
      await _loadConflicts();
      if (mounted) {
        AppSnackbar.success(context, 'Old version recovered into "$table"!');
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Conflict recovery failed: $e');
    }
  }

  String _formatIso(String? iso) {
    if (iso == null || iso.isEmpty) return 'Never backed up yet';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final sched = AutoBackupScheduler.instance;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup Status & Recovery'),
        actions: [
          IconButton(
            tooltip: 'Refresh Status',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await sched.refreshStatus();
              await sched.checkForRemoteBackups(force: true);
              await _loadConflicts();
            },
          ),
        ],
      ),
      body: AppPageContainer(
        title: 'Backup & Recovery Center',
        subtitle: 'Live Google Drive counts, guided Sync order, Point-in-Time Rollback & Conflict Logs',
        maxWidth: 1000,
        actions: [
          AppSecondaryButton(
            label: 'Backup Settings',
            icon: Icons.settings_outlined,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onOpenBackupSettings();
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: sched.connectedNotifier,
            builder: (_, connected, __) {
              if (!connected) return const SizedBox.shrink();
              return ValueListenableBuilder<int>(
                valueListenable: sched.pendingBackupCountNotifier,
                builder: (_, backupCount, __) => AppPrimaryButton(
                  label: backupCount > 0 ? 'Backup Now ($backupCount)' : 'Up to Date',
                  icon: backupCount > 0 ? Icons.backup_outlined : Icons.check_circle_outline,
                  onPressed: backupCount > 0
                      ? () => sched.runBackupIfChanged(reason: 'Notification Center Backup')
                      : null,
                ),
              );
            },
          ),
        ],
        children: [
          ResponsiveGrid(
            minItemWidth: 200,
            maxColumns: 4,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: sched.connectedNotifier,
                builder: (_, connected, __) => SummaryCard(
                  title: 'Google Drive',
                  value: connected ? 'Connected' : 'Offline',
                  subtitle: connected ? 'Cloud sync ready' : 'Connect in Settings',
                  accentColor: connected ? AppColors.profit : AppColors.warning,
                  icon: connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                ),
              ),
              ValueListenableBuilder<String?>(
                valueListenable: sched.lastBackupAtNotifier,
                builder: (_, lastAt, __) => SummaryCard(
                  title: 'Last Backup',
                  value: lastAt == null
                      ? 'Never'
                      : DateFormat('dd MMM').format(
                          DateTime.tryParse(lastAt)?.toLocal() ?? DateTime.now(),
                        ),
                  subtitle: _formatIso(lastAt),
                  accentColor: AppColors.info,
                  icon: Icons.history_outlined,
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: sched.pendingBackupCountNotifier,
                builder: (_, backupCount, __) => SummaryCard(
                  title: 'Pending Backup',
                  value: backupCount > 0 ? '$backupCount' : '0',
                  subtitle: backupCount > 0
                      ? '$backupCount change(s) ready to upload'
                      : 'All local changes backed up',
                  accentColor: backupCount > 0 ? AppColors.warning : AppColors.profit,
                  icon: backupCount > 0 ? Icons.cloud_upload_outlined : Icons.verified_outlined,
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: sched.pendingRestoreCountNotifier,
                builder: (_, restoreCount, __) => SummaryCard(
                  title: 'Pending Restore',
                  value: restoreCount > 0 ? '$restoreCount' : '0',
                  subtitle: restoreCount > 0
                      ? '$restoreCount device update(s) on Drive'
                      : 'No remote updates waiting',
                  accentColor: restoreCount > 0 ? AppColors.info : AppColors.profit,
                  icon: restoreCount > 0
                      ? Icons.cloud_download_outlined
                      : Icons.check_circle_outline,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ValueListenableBuilder<bool>(
            valueListenable: sched.connectedNotifier,
            builder: (ctx, connected, _) {
              if (!connected) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                  child: const AppInfoBanner(
                    title: 'Google Drive Connected Nahi Hai',
                    message:
                        'Direct Backup, Restore, aur Point-in-Time Rollback buttons tabhi dikhenge jab Google Drive connected ho. Settings → Drive se connect karein.',
                    tone: AppStatusTone.warning,
                    icon: Icons.cloud_off_outlined,
                  ),
                );
              }
              return ValueListenableBuilder<bool>(
                valueListenable: sched.isSyncingNotifier,
                builder: (_, syncing, __) => ValueListenableBuilder<int>(
                  valueListenable: sched.pendingRestoreCountNotifier,
                  builder: (_, restoreCount, __) => ValueListenableBuilder<int>(
                    valueListenable: sched.pendingBackupCountNotifier,
                    builder: (_, backupCount, __) {
                      if (restoreCount == 0 && backupCount == 0) {
                        return const SizedBox.shrink();
                      }
                      final both = restoreCount > 0 && backupCount > 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                        child: AppSectionCard(
                          title: both
                              ? 'Action Order: Pehle Restore, Phir Backup'
                              : restoreCount > 0
                                  ? 'Restore Available ($restoreCount)'
                                  : 'Backup Pending ($backupCount changes)',
                          subtitle: both
                              ? '1) Pehle doosre devices ka data Restore karein, 2) Phir apne $backupCount local changes Backup karein.'
                              : restoreCount > 0
                                  ? 'Google Drive par naya data available hai — seedha yahan se Restore karein.'
                                  : 'Aapne $backupCount record(s) add/update/delete kiye hain — Backup lena baaki hai.',
                          icon: Icons.sync_alt_outlined,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (restoreCount > 0)
                                ValueListenableBuilder<List<RemoteBackupNotice>>(
                                  valueListenable: sched.pendingRemoteListNotifier,
                                  builder: (_, list, __) {
                                    if (list.isEmpty) return const SizedBox.shrink();
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: list
                                            .map(
                                              (r) => Padding(
                                                padding: const EdgeInsets.only(bottom: 4),
                                                child: Text(
                                                  '• ${r.deviceName} (${r.fileName}) — ${DateFormat('dd MMM, hh:mm a').format(r.modifiedTime.toLocal())}',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    );
                                  },
                                ),
                              Wrap(
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.sm,
                                children: [
                                  if (restoreCount > 0)
                                    AppPrimaryButton(
                                      label: both
                                          ? 'Step 1: Restore ($restoreCount)'
                                          : 'Restore Now ($restoreCount)',
                                      icon: Icons.cloud_download_outlined,
                                      isLoading: syncing,
                                      onPressed: syncing
                                          ? null
                                          : () async {
                                              try {
                                                final msg = await sched.restoreFromDriveNow();
                                                await _loadConflicts();
                                                if (ctx.mounted) AppSnackbar.success(ctx, msg);
                                              } catch (e) {
                                                if (ctx.mounted) {
                                                  AppSnackbar.error(ctx, 'Restore failed: $e');
                                                }
                                              }
                                            },
                                    ),
                                  if (backupCount > 0)
                                    both
                                        ? AppSecondaryButton(
                                            label: 'Step 2: Backup ($backupCount)',
                                            icon: Icons.cloud_upload_outlined,
                                            onPressed: syncing
                                                ? null
                                                : () async {
                                                    try {
                                                      final ok = await sched.runBackupIfChanged(
                                                        reason: 'Notification Center Step 2 Backup',
                                                      );
                                                      if (ctx.mounted && ok) {
                                                        AppSnackbar.success(
                                                          ctx,
                                                          'Backup uploaded to Google Drive!',
                                                        );
                                                      }
                                                    } catch (e) {
                                                      if (ctx.mounted) {
                                                        AppSnackbar.error(ctx, 'Backup failed: $e');
                                                      }
                                                    }
                                                  },
                                          )
                                        : AppPrimaryButton(
                                            label: 'Backup Now ($backupCount)',
                                            icon: Icons.cloud_upload_outlined,
                                            isLoading: syncing,
                                            onPressed: syncing
                                                ? null
                                                : () async {
                                                    try {
                                                      final ok = await sched.runBackupIfChanged(
                                                        reason: 'Notification Center Backup',
                                                      );
                                                      if (ctx.mounted && ok) {
                                                        AppSnackbar.success(
                                                          ctx,
                                                          'Backup uploaded to Google Drive!',
                                                        );
                                                      }
                                                    } catch (e) {
                                                      if (ctx.mounted) {
                                                        AppSnackbar.error(ctx, 'Backup failed: $e');
                                                      }
                                                    }
                                                  },
                                          ),
                                  if (both)
                                    AppSecondaryButton(
                                      label: 'Auto Run 1 → 2 (Sync All)',
                                      icon: Icons.auto_fix_high_outlined,
                                      onPressed: syncing
                                          ? null
                                          : () async {
                                              try {
                                                final msg = await sched.syncAllNow(
                                                  reason: 'Guided Step 1->2 Sync',
                                                );
                                                await _loadConflicts();
                                                if (ctx.mounted) AppSnackbar.success(ctx, msg);
                                              } catch (e) {
                                                if (ctx.mounted) {
                                                  AppSnackbar.error(ctx, 'Sync failed: $e');
                                                }
                                              }
                                            },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: sched.connectedNotifier,
            builder: (ctx, connected, _) {
              if (!connected) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                child: AppSectionCard(
                  title: 'Point-in-Time Snapshot Rollback (Drive Archives)',
                  subtitle: 'Kisi bhi purani Daily / Weekly / Monthly / Yearly snapshot par rollback karein (auto pre_restore safety backup ke saath)',
                  icon: Icons.restore_page_outlined,
                  actions: [
                    AppSecondaryButton(
                      label: _loadingSnapshots
                          ? 'Loading...'
                          : (_snapshotsLoadedOnce ? 'Refresh List' : 'Load Snapshots'),
                      icon: Icons.cloud_sync_outlined,
                      onPressed: _loadingSnapshots ? null : _loadSnapshots,
                    ),
                  ],
                  child: !_snapshotsLoadedOnce
                      ? Text(
                          'Purani snapshots dekhne ke liye "Load Snapshots" par click karein.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                        )
                      : _snapshots.isEmpty
                          ? const AppEmptyState(
                              icon: Icons.folder_off_outlined,
                              title: 'No Drive Snapshots Found',
                              message: 'Pehla backup upload hone ke baad yahan Daily/Weekly/Monthly snapshots dikhengi.',
                            )
                          : Column(
                              children: _snapshots.take(15).toList().asMap().entries.map((e) {
                                final s = e.value;
                                final kb = (s.sizeBytes / 1024).toStringAsFixed(0);
                                final mod = s.modifiedTime != null
                                    ? DateFormat('dd MMM yyyy, hh:mm a').format(s.modifiedTime!)
                                    : 'Unknown time';
                                return Column(
                                  children: [
                                    if (e.key > 0) const Divider(height: 12),
                                    Row(
                                      children: [
                                        AppStatusBadge(
                                          label: s.tier,
                                          tone: AppStatusTone.info,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                s.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              Text(
                                                '$mod • ${kb} KB',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        AppSecondaryButton(
                                          label: 'Rollback',
                                          icon: Icons.history_outlined,
                                          onPressed: () => _confirmAndRollback(s),
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                ),
              );
            },
          ),
          if (_conflicts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: AppSectionCard(
                title: 'Multi-Device Conflict Logs (${_conflicts.length})',
                subtitle: 'Merge ke waqt jo purana record overwrite hua tha, use yahan se 1-click mein recover kar sakte hain',
                icon: Icons.compare_arrows_outlined,
                child: Column(
                  children: _conflicts.asMap().entries.map((entry) {
                    final c = entry.value;
                    final uuid = c['conflict_uuid'] as String? ?? '';
                    final table = c['table_name'] as String? ?? 'unknown';
                    final winner = c['winner_device_id'] as String? ?? '';
                    final loser = c['loser_device_id'] as String? ?? '';
                    final detected = _formatIso(c['detected_at'] as String?);
                    return Column(
                      children: [
                        if (entry.key > 0) const Divider(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$table • $loser → overwritten by $winner',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    detected,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AppSecondaryButton(
                              label: 'Recover Old',
                              icon: Icons.undo_outlined,
                              onPressed: () => _recoverConflict(uuid, table),
                            ),
                          ],
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          AppSectionCard(
            title: 'Recent Notifications & Activity Log',
            icon: Icons.notifications_outlined,
            child: ValueListenableBuilder<List<BackupNotificationItem>>(
              valueListenable: sched.notificationsNotifier,
              builder: (ctx, items, _) {
                if (items.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.notifications_none_outlined,
                    title: 'All Quiet!',
                    message: 'Backup, sync, aur schedule updates yahan real-time dikhenge.',
                  );
                }
                return Column(
                  children: items.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final n = entry.value;
                    final toneColor = n.isError
                        ? AppColors.loss
                        : n.isSuccess
                            ? AppColors.profit
                            : AppColors.info;
                    final icon = n.isError
                        ? Icons.error_outline
                        : n.isSuccess
                            ? Icons.check_circle_outline
                            : Icons.info_outline;
                    return Column(
                      children: [
                        if (idx > 0) const Divider(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: toneColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(icon, size: 18, color: toneColor),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    n.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    n.detail,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('dd MMM, hh:mm a').format(n.time),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
