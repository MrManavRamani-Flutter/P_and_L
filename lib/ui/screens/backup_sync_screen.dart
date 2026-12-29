import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/drive/google_drive_auth_service.dart';
import '../widgets/widgets.dart';

/// Clean, beginner-friendly Google Drive Backup & Multi-Device Sync screen.
class BackupSyncScreen extends StatefulWidget {
  const BackupSyncScreen({super.key});

  @override
  State<BackupSyncScreen> createState() => _BackupSyncScreenState();
}

class _BackupSyncScreenState extends State<BackupSyncScreen> {
  bool _connected = false;
  bool _busy = false;
  String _status = 'Ready — Offline-first SQLite live DB active.';

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    final ok = await GoogleDriveAuthService.instance.isSignedIn();
    if (mounted) setState(() => _connected = ok);
  }

  Future<void> _runAction(String label, Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _status = '$label...';
    });
    try {
      final msg = await action();
      if (mounted) setState(() => _status = msg);
    } catch (e) {
      if (mounted) setState(() => _status = 'Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageContainer(
      title: 'Google Drive Backup & Auto-Sync',
      subtitle: 'Device: ${DeviceInfoUtils.deviceId}  •  Auto-backup every 2 hours (only if data changed)',
      actions: [
        AppStatusBadge(
          label: _connected ? 'Google Drive Connected' : 'Not Connected',
          tone: _connected ? AppStatusTone.success : AppStatusTone.warning,
          icon: _connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        ),
        const AppStatusBadge(
          label: '2h Smart Auto-Backup ON',
          tone: AppStatusTone.info,
          icon: Icons.schedule_outlined,
        ),
      ],
      children: [
        // Live notification banner when another device uploads newer data!
        ValueListenableBuilder<String?>(
          valueListenable: AutoBackupScheduler.instance.remoteUpdateNotifier,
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
        AppInfoBanner(
          title: 'Current Status',
          message: _status,
          tone: _status.startsWith('Error:') ? AppStatusTone.danger : AppStatusTone.info,
          icon: _status.startsWith('Error:') ? Icons.error_outline : Icons.info_outline,
        ),
        const SizedBox(height: AppSpacing.md),
        ValueListenableBuilder<String>(
          valueListenable: AutoBackupScheduler.instance.statusNotifier,
          builder: (context, autoMsg, _) => AppInfoBanner(
            title: 'Auto-Backup Status (Smart Change Check)',
            message: autoMsg,
            tone: AppStatusTone.neutral,
            icon: Icons.autorenew,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppSectionCard(
          title: 'Simple 3-Step Flow (Kya Karna Hai?)',
          icon: Icons.lightbulb_outline,
          child: Column(
            children: [
              AppStatRow(
                label: 'Step 1 — One-Time Connect',
                value: '"Connect Google Drive" dabakar apna backup Gmail allow karein.',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 2 — Automatic Safe Backup',
                value: 'App khuli ho to har 2 ghante mein sirf tab backup lega jab naya change ho!',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 3 — Multi-Device Sync',
                value: 'Dusre PC/mobile ka data laane ke liye "Sync & Merge Devices" dabaein.',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Backup & Sync Actions',
          subtitle: 'Har device apna alag folder likhta hai — kabhi overwrite nahi hota',
          icon: Icons.cloud_sync_outlined,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppPrimaryButton(
                label: _connected ? 'Reconnect Google Drive' : 'Connect Google Drive',
                icon: Icons.login,
                isLoading: _busy,
                onPressed: _busy
                    ? null
                    : () => _runAction('Connecting Google Drive', () async {
                          await GoogleDriveAuthService.instance
                              .getAuthenticatedClient(interactive: true);
                          await _checkAuth();
                          return 'Google Drive connected successfully!';
                        }),
              ),
              AppSecondaryButton(
                label: 'Backup Now (If Changed)',
                icon: Icons.backup_outlined,
                onPressed: _busy
                    ? null
                    : () => _runAction('Checking changes & running backup', () async {
                          final didBackup = await AutoBackupScheduler.instance
                              .runBackupIfChanged(reason: 'Manual Smart Backup');
                          return didBackup
                              ? 'New changes backed up & uploaded safely!'
                              : 'No new changes found — duplicate backup skipped!';
                        }),
              ),
              AppSecondaryButton(
                label: 'Sync & Merge Devices',
                icon: Icons.sync,
                onPressed: _busy
                    ? null
                    : () => _runAction('Syncing Other Devices (UUID Merge)', () async {
                          final s = await MergeEngine.instance.syncAndMergeFromOtherDevices();
                          AutoBackupScheduler.instance.dismissRemoteNotice();
                          return 'Merged: +${s.inserted} new, ~${s.updated} updated, ${s.conflicts} conflicts logged.';
                        }),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Non-Destructive Period Archives',
          subtitle: 'Creates verified sealed archives — NEVER deletes live database records',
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
                    : () => _runAction('Creating Weekly Merge Archive', () async {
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
                    : () => _runAction('Creating Monthly Merge Archive', () async {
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
                    : () => _runAction('Creating Yearly Merge Archive', () async {
                          final f = await MergeEngine.instance.createPeriodArchive(
                              tier: 'yearly', referenceDate: DateTime.now());
                          return 'Yearly Archive created: ${f.uri.pathSegments.last}';
                        }),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
