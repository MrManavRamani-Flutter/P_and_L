import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../widgets/widgets.dart';

/// Clean, full-screen Backup Status & Notifications Center
/// (replaces the cramped dark-on-dark dialog so every action & log is crisp
/// in BOTH Light Mode and Dark Mode!).
class BackupNotificationsScreen extends StatelessWidget {
  final VoidCallback onOpenBackupSettings;

  const BackupNotificationsScreen({
    super.key,
    required this.onOpenBackupSettings,
  });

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
        title: const Text('Backup Status & Notifications'),
        actions: [
          IconButton(
            tooltip: 'Refresh Status',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              await sched.refreshStatus();
              await sched.checkForRemoteBackups(force: true);
            },
          ),
        ],
      ),
      body: AppPageContainer(
        title: 'Backup Center',
        subtitle: 'Live Google Drive status, schedule & recent backup/sync notifications',
        maxWidth: 1000,
        actions: [
          AppSecondaryButton(
            label: 'Backup Settings',
            icon: Icons.settings_outlined,
            onPressed: () {
              Navigator.of(context).pop();
              onOpenBackupSettings();
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: sched.hasPendingChangesNotifier,
            builder: (_, hasChanges, __) => AppPrimaryButton(
              label: hasChanges ? 'Backup Now' : 'Up to Date',
              icon: hasChanges ? Icons.backup_outlined : Icons.check_circle_outline,
              onPressed: hasChanges
                  ? () => sched.runBackupIfChanged(reason: 'Notification Center Backup')
                  : null,
            ),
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
                  value: lastAt == null ? 'Never' : DateFormat('dd MMM').format(DateTime.tryParse(lastAt)?.toLocal() ?? DateTime.now()),
                  subtitle: _formatIso(lastAt),
                  accentColor: AppColors.info,
                  icon: Icons.history_outlined,
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: sched.intervalHoursNotifier,
                builder: (_, hrs, __) => SummaryCard(
                  title: 'Auto-Backup',
                  value: hrs == 0 ? 'Manual' : 'Every ${hrs}h',
                  subtitle: 'Smart change check ON',
                  accentColor: hrs == 0 ? AppColors.slateSecondary : AppColors.info,
                  icon: Icons.schedule_outlined,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: sched.hasPendingChangesNotifier,
                builder: (_, hasChanges, __) => SummaryCard(
                  title: 'Local Changes',
                  value: hasChanges ? 'Pending' : 'Up to Date',
                  subtitle: hasChanges ? 'Ready to backup' : 'No new changes',
                  accentColor: hasChanges ? AppColors.warning : AppColors.profit,
                  icon: hasChanges ? Icons.sync_problem_outlined : Icons.verified_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ValueListenableBuilder<String?>(
            valueListenable: sched.remoteUpdateNotifier,
            builder: (_, notice, __) {
              if (notice == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                child: AppInfoBanner(
                  title: 'New Backup Available From Another Device!',
                  message: notice,
                  tone: AppStatusTone.success,
                  icon: Icons.notifications_active_outlined,
                ),
              );
            },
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
