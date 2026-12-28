import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/drive/google_drive_auth_service.dart';
import '../widgets/widgets.dart';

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
      title: 'Google Drive Backup & 4-Tier Merge',
      subtitle: 'Device: ${DeviceInfoUtils.deviceId}  •  Google Drive Only (No Firebase)',
      actions: [
        AppStatusBadge(
          label: _connected ? 'Google Drive Connected' : 'Not Connected',
          tone: _connected ? AppStatusTone.success : AppStatusTone.warning,
          icon: _connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        ),
      ],
      children: [
        AppInfoBanner(
          title: 'Current Status',
          message: _status,
          tone: _status.startsWith('Error:') ? AppStatusTone.danger : AppStatusTone.info,
          icon: _status.startsWith('Error:') ? Icons.error_outline : Icons.info_outline,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Google Drive & Two-Way Device Sync',
          subtitle: 'Every device writes to its own folder — zero overwrites',
          icon: Icons.cloud_sync_outlined,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppPrimaryButton(
                label: 'Connect Google Drive',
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
                label: 'Daily Backup Now',
                icon: Icons.backup_outlined,
                onPressed: _busy
                    ? null
                    : () => _runAction('Running Daily Backup & Upload', () async {
                          await AutoBackupScheduler.instance.runDailyBackupAndSync();
                          return 'Daily backup + DeviceSync file uploaded safely!';
                        }),
              ),
              AppSecondaryButton(
                label: 'Sync & Merge Devices',
                icon: Icons.sync,
                onPressed: _busy
                    ? null
                    : () => _runAction('Syncing Other Devices (UUID Merge)', () async {
                          final s = await MergeEngine.instance.syncAndMergeFromOtherDevices();
                          return 'Merged: +${s.inserted} new, ~${s.updated} updated, ${s.conflicts} conflicts logged.';
                        }),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Non-Destructive Period Merges & Archives',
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
        const SizedBox(height: AppSpacing.lg),
        const AppDataTable(
          columns: ['Tier', 'Schedule', 'Safety Rule', 'Drive Folder'],
          rows: [
            [
              Text('Daily Backup', softWrap: true),
              Text('8:00 PM + App Close + Manual', softWrap: true),
              AppStatusBadge(label: 'SHA-256 Verified', tone: AppStatusTone.success),
              Text('Daily/YYYY/MM/', softWrap: true),
            ],
            [
              Text('Device Sync', softWrap: true),
              Text('Daily + Next-Day Open', softWrap: true),
              AppStatusBadge(label: 'UUID Merge (No Overwrite)', tone: AppStatusTone.info),
              Text('DeviceSync/<DEVICE>/', softWrap: true),
            ],
            [
              Text('Weekly Merge', softWrap: true),
              Text('Sunday + Auto-Catchup', softWrap: true),
              AppStatusBadge(label: 'Non-Destructive', tone: AppStatusTone.success),
              Text('Weekly/YYYY/', softWrap: true),
            ],
            [
              Text('Monthly Merge', softWrap: true),
              Text('Month-End / 1st', softWrap: true),
              AppStatusBadge(label: 'Permanent Archive', tone: AppStatusTone.success),
              Text('Monthly/YYYY/', softWrap: true),
            ],
            [
              Text('Yearly Merge', softWrap: true),
              Text('31 Mar (FY) / 31 Dec (CY)', softWrap: true),
              AppStatusBadge(label: 'Never Auto-Delete', tone: AppStatusTone.warning),
              Text('Yearly/', softWrap: true),
            ],
          ],
        ),
      ],
    );
  }
}
