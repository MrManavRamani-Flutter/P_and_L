import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../core/config/google_drive_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/app_error_handler.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../services/backup/merge_engine.dart';
import '../../services/drive/google_drive_auth_service.dart';
import '../../services/drive/google_drive_service.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/channel_badge_icon.dart';
import '../widgets/widgets.dart';

/// Secret Owner / Developer Console — accessible ONLY via the hidden 7-tap door
/// in Help screen + device-local Owner Dev PIN.
class DeveloperAuditScreen extends StatefulWidget {
  const DeveloperAuditScreen({super.key});

  @override
  State<DeveloperAuditScreen> createState() => _DeveloperAuditScreenState();
}

class _DriveFolderReport {
  final String label;
  final List<_DriveFileItem> files;
  const _DriveFolderReport({required this.label, required this.files});
}

class _DriveFileItem {
  final String name;
  final int sizeBytes;
  const _DriveFileItem({required this.name, required this.sizeBytes});
}

class _DeveloperAuditScreenState extends State<DeveloperAuditScreen> {
  final _operatorCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  bool _loading = true;
  bool _driveLoading = false;
  double _driveProgress = 0;
  String _driveProgressLabel = '';
  String _actionFilter = 'ALL';
  List<AuditLogEntry> _logs = [];
  List<DeviceProfileRecord> _profiles = [];
  Map<String, String> _nicknames = {};
  List<String> _driveDevices = [];
  List<Map<String, Object?>> _mergeLogs = [];
  List<Map<String, Object?>> _conflictLogs = [];
  StorageStats? _stats;
  OwnerAnalytics? _analytics;
  List<_DriveFolderReport> _driveReports = [];
  int? _syncedUserCount;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _operatorCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final op = await AuditLogService.instance.getActiveOperator();
    final logs = await AuditLogService.instance.getRecentLogs();
    final profiles = await AuditLogService.instance.getDeviceProfiles();
    final nicknames = await AuditLogService.instance.getDeviceNicknames();
    final merges = await AuditLogService.instance.getMergeLogs();
    final conflicts = await AuditLogService.instance.getConflictLogs();
    final stats = await AuditLogService.instance.getStorageStats();
    final analytics = await AuditLogService.instance.getOwnerAnalytics();
    if (!mounted) return;
    setState(() {
      _operatorCtrl.text = op;
      _logs = logs;
      _profiles = profiles;
      _nicknames = nicknames;
      _mergeLogs = merges;
      _conflictLogs = conflicts;
      _stats = stats;
      _analytics = analytics;
      _loading = false;
    });
  }

  Future<void> _editNicknameDialog(String deviceId) async {
    final ctrl = TextEditingController(text: _nicknames[deviceId] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Private Nickname — $deviceId'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Yeh nickname SIRF aapko is device par dikhega (kisi aur user ko kabhi display nahi hoga).',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              AppTextField(
                label: 'Nickname',
                hint: 'e.g. Office Main PC, Rahul Phone',
                controller: ctrl,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save Private Nickname'),
          ),
        ],
      ),
    );
    final newName = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true) {
      await AuditLogService.instance.setDeviceNickname(deviceId, newName);
      await _load();
      if (mounted) {
        AppSnackbar.success(context, 'Private nickname saved for $deviceId!');
      }
    }
  }

  Future<void> _inspectDriveFiles() async {
    setState(() {
      _driveLoading = true;
      _driveProgress = 0.05;
      _driveProgressLabel = 'Checking Google Drive connection...';
    });
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      if (!signedIn) {
        if (mounted) {
          AppSnackbar.warning(context, 'Google Drive abhi connected nahi hai.');
        }
        return;
      }
      final reports = <_DriveFolderReport>[];
      final now = DateTime.now();
      final mm = now.month.toString().padLeft(2, '0');
      final folders = <String, List<String>>{
        'Daily (${now.year}/$mm)': [GoogleDriveConfig.dailyFolder, '${now.year}', mm],
        'Weekly (${now.year})': [GoogleDriveConfig.weeklyFolder, '${now.year}'],
        'Monthly (${now.year})': [GoogleDriveConfig.monthlyFolder, '${now.year}'],
        'Yearly': [GoogleDriveConfig.yearlyFolder],
      };
      final totalSteps = folders.length + 1;
      var step = 0;
      for (final entry in folders.entries) {
        step++;
        if (mounted) {
          setState(() {
            _driveProgress = step / totalSteps;
            _driveProgressLabel = 'Step $step/$totalSteps: Scanning ${entry.key}...';
          });
        }
        final files = await GoogleDriveService.instance.listFilesInPath(entry.value);
        reports.add(
          _DriveFolderReport(
            label: entry.key,
            files: files
                .take(8)
                .map((f) => _DriveFileItem(
                      name: f.name ?? 'file',
                      sizeBytes: int.tryParse(f.size ?? '') ?? 0,
                    ))
                .toList(),
          ),
        );
      }
      step++;
      final msg =
          'Step $step/$totalSteps: Syncing profiles & audit logs from other devices...';
      if (mounted) {
        setState(() {
          _driveProgress = step / totalSteps;
          _driveProgressLabel = msg;
        });
      }
      // Pull device_profiles, audit_logs & shared users_directory.json from ALL 4 platforms!
      try {
        await MergeEngine.instance.syncAndMergeFromOtherDevices();
      } catch (_) {}
      final userCount = await AuditLogService.instance.syncUsersDirectoryWithDrive();
      final devices = await GoogleDriveService.instance.listDeviceSyncFolders();
      if (mounted) {
        setState(() {
          _driveReports = reports;
          _driveDevices = devices;
          _syncedUserCount = userCount;
          _driveProgress = 1.0;
          _driveProgressLabel = 'Completed! $userCount user/device(s) synced across Drive.';
        });
      }
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _driveProgressLabel = 'Error: $e');
        AppSnackbar.error(context, 'Drive check error: $e');
      }
    } finally {
      if (mounted) setState(() => _driveLoading = false);
    }
  }

  String _fmtBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _fmtIso(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  AppStatusTone _actionTone(String action) {
    return switch (action.toUpperCase()) {
      'CREATE' || 'INSERT' => AppStatusTone.success,
      'UPDATE' || 'EDIT' => AppStatusTone.info,
      'DELETE' => AppStatusTone.danger,
      'BACKUP' || 'SYNC' => AppStatusTone.warning,
      _ => AppStatusTone.neutral,
    };
  }

  @override
  Widget build(BuildContext context) {
    final visibleLogs = _actionFilter == 'ALL'
        ? _logs
        : _logs.where((l) => l.action.toUpperCase() == _actionFilter).toList();

    // Operator activity counts
    final byUser = <String, int>{};
    for (final l in _logs) {
      final key = '${l.userName} (${l.deviceId})';
      byUser[key] = (byUser[key] ?? 0) + 1;
    }

    // Merge all known device IDs separately (profiles + logs + Drive DeviceSync)
    final allDeviceIds = <String>{
      DeviceInfoUtils.deviceId,
      ..._profiles.map((p) => p.deviceId),
      ..._logs.map((l) => l.deviceId),
      ..._driveDevices,
    }.toList()
      ..sort();
    final profileMap = {for (final p in _profiles) p.deviceId: p};
    final actionCountByDevice = <String, int>{};
    for (final l in _logs) {
      actionCountByDevice[l.deviceId] = (actionCountByDevice[l.deviceId] ?? 0) + 1;
    }

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              Icon(Icons.admin_panel_settings_outlined, size: 20),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Developer Console',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: _load,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Color(0xFFCBD5E1),
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.analytics_outlined), text: 'Analytics & P&L'),
              Tab(icon: Icon(Icons.history_outlined), text: 'Audit Log'),
              Tab(icon: Icon(Icons.devices_outlined), text: 'Devices'),
              Tab(icon: Icon(Icons.cloud_outlined), text: 'Drive & Storage'),
              Tab(icon: Icon(Icons.badge_outlined), text: 'Operators & PIN'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // --- TAB 1: ANALYTICS, DAILY CHARTS & P&L ---
                  _buildAnalyticsTab(),

                  // --- TAB 2: AUDIT LOG ---
                  AppPageContainer(
                    title: 'User Activity Audit Trail',
                    subtitle: 'Kis user ne kab Add / Edit / Delete / Backup / Sync kiya',
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: ['ALL', 'CREATE', 'UPDATE', 'DELETE', 'BACKUP', 'SYNC'].map((f) {
                          return ChoiceChip(
                            label: Text(f),
                            selected: _actionFilter == f,
                            onSelected: (_) => setState(() => _actionFilter = f),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (visibleLogs.isEmpty)
                        const AppEmptyState(
                          icon: Icons.history_outlined,
                          title: 'No Audit Events Yet',
                          message:
                              'New Create, Update, Delete, Backup & Sync actions will appear here automatically.',
                        )
                      else
                        AppDataTable(
                          columnSpacing: 14,
                          columns: const ['Time', 'User', 'Device', 'Action', 'Table', 'Summary'],
                          rows: visibleLogs
                              .map((l) => [
                                    Text(_fmtIso(l.createdAt), style: const TextStyle(fontSize: 11.5)),
                                    Text(l.userName, style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(l.deviceId),
                                    AppStatusBadge(label: l.action, tone: _actionTone(l.action)),
                                    Text(l.tableName),
                                    Text(l.summary, softWrap: true),
                                  ])
                              .toList(),
                        ),
                      const SizedBox(height: AppSpacing.lg),
                      AppSectionCard(
                        title: 'Archive & Merge History (${_mergeLogs.length})',
                        icon: Icons.archive_outlined,
                        child: _mergeLogs.isEmpty
                            ? const Text('No archives created yet.')
                            : AppDataTable(
                                enableSearch: false,
                                columns: const ['Tier', 'Period', 'Records', 'Status', 'Created'],
                                rows: _mergeLogs
                                    .map((m) => [
                                          Text('${m['merge_tier']}'),
                                          Text('${m['period_key']}'),
                                          Text('${m['record_count']}'),
                                          AppStatusBadge(
                                            label: '${m['status']}',
                                            tone: m['status'] == 'uploaded'
                                                ? AppStatusTone.success
                                                : AppStatusTone.warning,
                                          ),
                                          Text(_fmtIso('${m['created_at'] ?? ""}')),
                                        ])
                                    .toList(),
                              ),
                      ),
                      if (_conflictLogs.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        AppSectionCard(
                          title: 'Sync Conflict Archive (${_conflictLogs.length})',
                          icon: Icons.warning_amber_outlined,
                          child: AppDataTable(
                            enableSearch: false,
                            columns: const ['Table', 'Winner Device', 'Loser Device', 'Detected'],
                            rows: _conflictLogs
                                .map((c) => [
                                      Text('${c['table_name']}'),
                                      Text('${c['winner_device_id']}'),
                                      Text('${c['loser_device_id']}'),
                                      Text(_fmtIso('${c['detected_at'] ?? ""}')),
                                    ])
                                .toList(),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // --- TAB 2: CONNECTED DEVICES & PRIVATE NICKNAMES ---
                  AppPageContainer(
                    title: 'Connected Devices (${allDeviceIds.length})',
                    subtitle: 'Private nicknames sirf aapko dikhte hain (kabhi sync/share nahi hote)',
                    children: [
                      const AppInfoBanner(
                        title: 'Owner-Only Device Manager',
                        message:
                            'Har device ka User Name, Phone Number, Platform, Last Seen & Total Actions yahan dikhta hai. Edit icon dabakar apna private nickname set karein.',
                        tone: AppStatusTone.info,
                        icon: Icons.devices_outlined,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppDataTable(
                        columnSpacing: 14,
                        columns: const [
                          'Private\nNickname',
                          'Device ID',
                          'User\nName',
                          'Phone\nNumber',
                          'Platform',
                          'Actions',
                          'Last\nActive',
                          'Set\nName',
                        ],
                        rows: allDeviceIds.map((devId) {
                          final prof = profileMap[devId];
                          final nick = _nicknames[devId] ?? '';
                          final acts = actionCountByDevice[devId] ?? 0;
                          final isThis = devId == DeviceInfoUtils.deviceId;
                          return [
                            nick.isNotEmpty
                                ? AppStatusBadge(label: nick, tone: AppStatusTone.success)
                                : const Text('—', style: TextStyle(color: AppColors.textMuted)),
                            Text(
                              isThis ? '$devId (This)' : devId,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(prof?.userName ?? '—'),
                            Text(prof?.phoneNumber.isNotEmpty == true ? prof!.phoneNumber : '—'),
                            Text(prof?.platform.isNotEmpty == true ? prof!.platform : '—'),
                            Text('$acts'),
                            Text(prof != null ? _fmtIso(prof.lastSeenAt) : '—'),
                            IconButton(
                              tooltip: 'Set Private Nickname',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _editNicknameDialog(devId),
                            ),
                          ];
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (_driveLoading || _driveProgressLabel.isNotEmpty) ...[
                        LinearProgressIndicator(value: _driveProgress),
                        const SizedBox(height: 6),
                        Text(
                          _driveProgressLabel,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      AppPrimaryButton(
                        label: 'Refresh Remote Drive Devices',
                        icon: Icons.cloud_sync_outlined,
                        isLoading: _driveLoading,
                        onPressed: _driveLoading ? null : _inspectDriveFiles,
                      ),
                    ],
                  ),

                  // --- TAB 3: DRIVE & STORAGE ---
                  AppPageContainer(
                    title: 'Google Drive Structure & Storage',
                    subtitle: '4-Tier clean folder layout + live local & cloud storage inspector',
                    children: [
                      if (_stats != null)
                        ResponsiveGrid(
                          minItemWidth: 200,
                          maxColumns: 3,
                          children: [
                            SummaryCard(
                              title: 'Live SQLite DB',
                              value: _fmtBytes(_stats!.liveDbBytes),
                              subtitle: 'Device: ${DeviceInfoUtils.deviceId}',
                              accentColor: AppColors.info,
                              icon: Icons.storage_outlined,
                            ),
                            SummaryCard(
                              title: 'Local Safe Backups',
                              value: _fmtBytes(_stats!.externalBackupBytes),
                              subtitle: '${_stats!.externalBackupFileCount} files in OM_MAVTAR_Backups',
                              accentColor: AppColors.profit,
                              icon: Icons.folder_copy_outlined,
                            ),
                            SummaryCard(
                              title: 'Total Audit Events',
                              value: '${_logs.length}',
                              subtitle: 'Conflicts: ${_conflictLogs.length} • Archives: ${_mergeLogs.length}',
                              accentColor: AppColors.warning,
                              icon: Icons.shield_outlined,
                            ),
                          ],
                        ),
                      const SizedBox(height: AppSpacing.lg),
                      AppSectionCard(
                        title: 'Google Drive 4-Tier Folder Structure',
                        subtitle: '1 clean consolidated file per period — past backups NEVER deleted',
                        icon: Icons.account_tree_outlined,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ResponsiveGrid(
                              minItemWidth: 210,
                              maxColumns: 5,
                              children: const [
                                _FolderTile(
                                  name: 'Daily',
                                  path: 'Daily/YYYY/MM/',
                                  desc: '1 file/day (upsert)',
                                  tone: AppStatusTone.success,
                                  icon: Icons.today_outlined,
                                ),
                                _FolderTile(
                                  name: 'Weekly',
                                  path: 'Weekly/YYYY/',
                                  desc: '1 file/week',
                                  tone: AppStatusTone.info,
                                  icon: Icons.date_range_outlined,
                                ),
                                _FolderTile(
                                  name: 'Monthly',
                                  path: 'Monthly/YYYY/',
                                  desc: '1 file/month',
                                  tone: AppStatusTone.warning,
                                  icon: Icons.calendar_month_outlined,
                                ),
                                _FolderTile(
                                  name: 'Yearly',
                                  path: 'Yearly/',
                                  desc: '1 file/year',
                                  tone: AppStatusTone.neutral,
                                  icon: Icons.event_note_outlined,
                                ),
                                _FolderTile(
                                  name: 'DeviceSync',
                                  path: 'DeviceSync/<ID>/',
                                  desc: 'Multi-device sync',
                                  tone: AppStatusTone.info,
                                  icon: Icons.devices_outlined,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            if (_driveLoading || _driveProgressLabel.isNotEmpty) ...[
                              LinearProgressIndicator(value: _driveProgress),
                              const SizedBox(height: 6),
                              Text(
                                _driveProgressLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                AppPrimaryButton(
                                  label: 'Inspect Live Google Drive Files',
                                  icon: Icons.cloud_sync_outlined,
                                  isLoading: _driveLoading,
                                  onPressed: _driveLoading ? null : _inspectDriveFiles,
                                ),
                                AppDangerButton(
                                  label: 'Fresh Init Google Drive (Move Old to Trash)',
                                  icon: Icons.cleaning_services_outlined,
                                  onPressed: _driveLoading
                                      ? null
                                      : () async {
                                          final ok = await AppConfirmDialog.show(
                                            context,
                                            title: 'Fresh Init Google Drive?',
                                            message:
                                                'Purani test backup files Google Drive Trash mein move ho jayengi (30 din recoverable). Phir clean Daily/Weekly/Monthly/Yearly folders recreate honge aur fresh data sync hoga.',
                                            confirmLabel: 'Move Old to Trash & Re-Init',
                                            destructive: true,
                                          );
                                          if (!ok) return;
                                          setState(() {
                                            _driveLoading = true;
                                            _driveProgress = 0.2;
                                            _driveProgressLabel = 'Moving old Drive backups to Trash...';
                                          });
                                          try {
                                            final n = await GoogleDriveService.instance
                                                .trashAllAndReinitFolders();
                                            await AuditLogService.instance
                                                .syncUsersDirectoryWithDrive();
                                            await AuditLogService.instance.log(
                                              action: 'BACKUP',
                                              table: 'google_drive',
                                              recordId: 'reinit',
                                              summary:
                                                  'Fresh Init complete — $n old item(s) moved to Drive Trash',
                                            );
                                            if (mounted) {
                                              setState(() {
                                                _driveReports = [];
                                                _driveProgress = 1.0;
                                                _driveProgressLabel =
                                                    'Fresh Init Complete! ($n old items moved to Drive Trash)';
                                              });
                                              AppSnackbar.success(
                                                context,
                                                'Google Drive fresh-initialized ($n old items in Trash)!',
                                              );
                                            }
                                          } catch (e) {
                                            if (mounted) {
                                              AppSnackbar.error(context, 'Fresh Init failed: $e');
                                            }
                                          } finally {
                                            if (mounted) setState(() => _driveLoading = false);
                                          }
                                        },
                                ),
                              ],
                            ),
                            if (_driveReports.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.md),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  AppStatusBadge(
                                    label: 'Synced Users: ${_syncedUserCount ?? _profiles.length}',
                                    tone: AppStatusTone.success,
                                    icon: Icons.people_outline,
                                  ),
                                  AppStatusBadge(
                                    label: 'DeviceSync: ${_driveDevices.isEmpty ? "None" : _driveDevices.join(", ")}',
                                    tone: AppStatusTone.info,
                                    icon: Icons.devices_outlined,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.md),
                              ..._driveReports.map((rep) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: 0.32),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Theme.of(context).dividerColor.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              const Icon(Icons.folder_outlined, size: 17),
                                              const SizedBox(width: 6),
                                              Text(
                                                rep.label,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                          AppStatusBadge(
                                            label: '${rep.files.length} file${rep.files.length == 1 ? "" : "s"}',
                                            tone: rep.files.isEmpty
                                                ? AppStatusTone.neutral
                                                : AppStatusTone.success,
                                          ),
                                        ],
                                      ),
                                      if (rep.files.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        const Divider(height: 1),
                                        const SizedBox(height: 6),
                                        ...rep.files.map((f) {
                                          final isJson = f.name.endsWith('.json');
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 4),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  isJson
                                                      ? Icons.data_object_outlined
                                                      : Icons.storage_outlined,
                                                  size: 16,
                                                  color: isJson ? AppColors.warning : AppColors.info,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    f.name,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                AppStatusBadge(
                                                  label: _fmtBytes(f.sizeBytes),
                                                  tone: AppStatusTone.neutral,
                                                ),
                                              ],
                                            ),
                                          );
                                        }),
                                      ],
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ],
                        ),
                      ),
                      if (_stats != null) ...[
                        const SizedBox(height: AppSpacing.lg),
                        AppSectionCard(
                          title: 'Live Database Row Counts',
                          icon: Icons.table_rows_outlined,
                          child: ResponsiveGrid(
                            minItemWidth: 190,
                            maxColumns: 5,
                            children: _stats!.tableRowCounts.entries
                                .map((e) => Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest
                                            .withValues(alpha: 0.35),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              e.key,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                          AppStatusBadge(
                                            label: '${e.value}',
                                            tone: e.value > 0 ? AppStatusTone.success : AppStatusTone.neutral,
                                          ),
                                        ],
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // --- TAB 3: OPERATORS & SECRET PIN ---
                  AppPageContainer(
                    title: 'Operators & Secret Console Security',
                    subtitle: 'Identify who edits data on this device & manage your Owner Dev PIN',
                    children: [
                      AppSectionCard(
                        title: 'Active Operator Identity (This Device)',
                        icon: Icons.person_outline,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppTextField(
                              label: 'Operator / Staff Name',
                              hint: 'e.g. Manav, Staff-1, Factory-PC',
                              controller: _operatorCtrl,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppPrimaryButton(
                              label: 'Save Operator Name',
                              icon: Icons.save_outlined,
                              onPressed: () async {
                                final name = _operatorCtrl.text.trim();
                                if (name.isEmpty) return;
                                await AuditLogService.instance.setActiveOperator(name);
                                if (mounted) {
                                  AppSnackbar.success(context, 'Operator set to "$name"!');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      if (byUser.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        AppSectionCard(
                          title: 'Activity Summary by User / Device',
                          icon: Icons.groups_outlined,
                          child: Column(
                            children: byUser.entries
                                .map((e) => AppStatRow(label: e.key, value: '${e.value} actions'))
                                .toList(),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      AppSectionCard(
                        title: 'Change Owner Dev Console PIN',
                        subtitle: 'Stored as salted SHA-256 hash on THIS device only',
                        icon: Icons.key_outlined,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppTextField(
                              label: 'New Owner Dev PIN (4–8 digits)',
                              controller: _newPinCtrl,
                              obscureText: true,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppPrimaryButton(
                              label: 'Update Owner PIN',
                              icon: Icons.lock_reset,
                              onPressed: () async {
                                final pin = _newPinCtrl.text.trim();
                                if (pin.length < 4) {
                                  AppSnackbar.warning(context, 'PIN must be at least 4 digits.');
                                  return;
                                }
                                await AuditLogService.instance.setOwnerPin(pin);
                                _newPinCtrl.clear();
                                if (mounted) {
                                  AppSnackbar.success(context, 'Owner Dev PIN updated!');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildAnalyticsTab() {
    final a = _analytics;
    if (a == null) {
      return const Center(child: Text('No analytics available.'));
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final designAccent = isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary;
    final hasProd = a.dailyProduction.any((e) => e.value > 0);
    final hasOrders = a.dailyOrders.any((e) => e.value > 0);

    return AppPageContainer(
      title: 'Owner Business Analytics & P&L',
      subtitle: 'Products, unique designs, daily progress charts, top sellers & improvement tips',
      children: [
        ResponsiveGrid(
          minItemWidth: 185,
          maxColumns: 6,
          children: [
            SummaryCard(
              title: 'Total Products',
              value: '${a.totalSkus} SKUs',
              subtitle: 'Out of Stock: ${a.outOfStockCount}',
              accentColor: AppColors.info,
              icon: Icons.inventory_2_outlined,
            ),
            SummaryCard(
              title: 'Unique Designs',
              value: '${a.uniqueDesigns}',
              subtitle: 'Active styles',
              accentColor: designAccent,
              icon: Icons.style_outlined,
            ),
            SummaryCard(
              title: 'Production (Inward)',
              value: '${a.totalProductionInward} pcs',
              subtitle: 'Silai Pend: ${a.silaiPending}',
              accentColor: AppColors.profit,
              icon: Icons.factory_outlined,
            ),
            SummaryCard(
              title: 'Orders (Outward)',
              value: '${a.totalOrdersOutward} pcs',
              subtitle: 'EMB Pend: ${a.embPending}',
              accentColor: AppColors.warning,
              icon: Icons.shopping_bag_outlined,
            ),
            SummaryCard(
              title: 'Stock Val. (2026)',
              value: MoneyUtils.formatPaise(a.stockValuation2026Paise),
              subtitle: 'Closing × 2026 Rate',
              accentColor: AppColors.info,
              icon: Icons.account_balance_wallet_outlined,
            ),
            SummaryCard(
              title: 'Est. Sales Revenue',
              value: MoneyUtils.formatPaise(a.estimatedRevenue2026Paise),
              subtitle: 'Sold × 2026 Rate',
              accentColor: AppColors.profit,
              icon: Icons.trending_up_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        ResponsiveGrid(
          minItemWidth: 420,
          maxColumns: 2,
          children: [
            AppSectionCard(
              title: 'Daily Production (Last 14 Days)',
              icon: Icons.factory_outlined,
              child: hasProd
                  ? AppBarChart(
                      barAreaHeight: 150,
                      minItemWidth: 38,
                      data: a.dailyProduction
                          .map((e) => ChartDatum(
                                label: e.key,
                                value: e.value.toDouble(),
                                valueText: e.value > 0 ? '${e.value}' : '',
                                color: AppColors.profit,
                              ))
                          .toList(),
                    )
                  : const AppEmptyState(
                      icon: Icons.bar_chart_outlined,
                      title: 'No Production Yet',
                      message: 'Fresh Inward add karte hi yahan 14-day progress bars dikhengi.',
                    ),
            ),
            AppSectionCard(
              title: 'Daily Orders / Sales (Last 14 Days)',
              icon: Icons.shopping_bag_outlined,
              child: hasOrders
                  ? AppBarChart(
                      barAreaHeight: 150,
                      minItemWidth: 38,
                      data: a.dailyOrders
                          .map((e) => ChartDatum(
                                label: e.key,
                                value: e.value.toDouble(),
                                valueText: e.value > 0 ? '${e.value}' : '',
                                color: AppColors.info,
                              ))
                          .toList(),
                    )
                  : const AppEmptyState(
                      icon: Icons.show_chart_outlined,
                      title: 'No Orders Yet',
                      message: 'Sales entries add karte hi yahan daily order bars dikhengi.',
                    ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Top Selling Products (Highest Orders)',
          icon: Icons.emoji_events_outlined,
          child: a.topProducts.isEmpty
              ? const Text('Sales entries add hone ke baad top sellers yahan dikhenge.')
              : AppDataTable(
                  enableSearch: false,
                  enablePagination: false,
                  columns: const ['SKU', 'Orders (pcs)', 'Est. Revenue (2026)'],
                  rows: a.topProducts
                      .map((p) => [
                            Text(p.skuCode, style: const TextStyle(fontWeight: FontWeight.w700)),
                            AppStatusBadge(label: '${p.soldQty} pcs', tone: AppStatusTone.success),
                            Text(MoneyUtils.formatPaise(p.revenuePaise)),
                          ])
                      .toList(),
                ),
        ),
        if (a.topChannels.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          AppSectionCard(
            title: 'Orders by Channel',
            icon: Icons.storefront_outlined,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: a.topChannels
                  .map((c) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border.all(color: Theme.of(context).dividerColor),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ChannelBadgeIcon(channel: c.key, size: 20),
                            const SizedBox(width: 6),
                            Text(
                              '${c.key}: ${c.value} pcs',
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                            ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Smart Improvement Suggestions (Kya Improve Karein?)',
          icon: Icons.lightbulb_outline,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: a.suggestions
                .map((s) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.arrow_right, size: 18),
                          const SizedBox(width: 4),
                          Expanded(child: Text(s, style: const TextStyle(fontSize: 13))),
                        ],
                      ),
                    ))
                .toList(),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'System Health & Error Diagnostics',
          subtitle: 'App v${AppConfig.appVersion} • DB Schema v${DbConstants.dbVersion}',
          icon: Icons.health_and_safety_outlined,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              AppSecondaryButton(
                label: 'View Error Logs',
                icon: Icons.article_outlined,
                onPressed: () async {
                  final logs = await AppErrorHandler.readRecentLogs();
                  if (!mounted) return;
                  await showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('System Error Logs (Last 40 lines)'),
                      content: SizedBox(
                        width: 620,
                        child: SingleChildScrollView(
                          child: SelectableText(
                            logs,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () async {
                            await AppErrorHandler.clearLogs();
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (mounted) AppSnackbar.success(context, 'Error logs cleared!');
                          },
                          child: const Text('Clear Logs'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FolderTile extends StatelessWidget {
  final String name;
  final String path;
  final String desc;
  final AppStatusTone tone;
  final IconData icon;

  const _FolderTile({
    required this.name,
    required this.path,
    required this.desc,
    required this.tone,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 6),
              AppStatusBadge(label: name, tone: tone),
            ],
          ),
          const SizedBox(height: 8),
          Text(path, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            desc,
            style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

