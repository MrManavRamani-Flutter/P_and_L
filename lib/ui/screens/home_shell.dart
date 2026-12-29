import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/widgets.dart';
import 'data_preview_screen.dart';
import 'emb_screen.dart';
import 'inventory_screen.dart';
import 'inward_sales_screen.dart';
import 'monthly_cycle_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'silai_screen.dart';

/// Ultra-clean 6-tab navigation shell:
/// Stock • In / Sale • Silai • EMB • Excel Export • Settings
/// (Backup, Restore, Trash & Help are cleanly organized inside Settings!)
class HomeShell extends StatefulWidget {
  final VoidCallback onLockNow;

  const HomeShell({super.key, required this.onLockNow});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  int _settingsInitialTab = 0;

  @override
  void initState() {
    super.initState();
    AutoBackupScheduler.instance.refreshStatus();
    AuditLogService.instance.getActiveOperator();
  }

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );
  }

  String _profileInitial(String name) {
    final parts = name
        .replaceAll(RegExp(r'[^A-Za-z0-9\s]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String _shortFirstName(String name) {
    final parts = name
        .replaceAll(RegExp(r'[^A-Za-z0-9\s]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'Profile';
    // Skip single-letter prefix like "M - Ramani" -> show "Ramani"
    final meaningful = parts.firstWhere(
      (p) => p.length > 1,
      orElse: () => parts.last,
    );
    return meaningful;
  }

  void _openBackupSettings() {
    setState(() {
      _settingsInitialTab = 2; // Backup tab inside Settings
      _selectedIndex = 6;
    });
  }

  String _formatIsoShort(String? iso) {
    if (iso == null || iso.isEmpty) return 'Never backed up yet';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  Future<void> _showBackupNotificationsDialog() async {
    final sched = AutoBackupScheduler.instance;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.notifications_outlined, size: 20),
            SizedBox(width: 8),
            Text('Backup Status & Notifications'),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: sched.connectedNotifier,
                  builder: (_, connected, __) => AppInfoBanner(
                    title: connected ? 'Google Drive Connected' : 'Google Drive Not Connected',
                    message: connected
                        ? 'Cloud backup & multi-device sync ready hain.'
                        : 'Cloud backup on karne ke liye Backup tab mein connect karein.',
                    tone: connected ? AppStatusTone.success : AppStatusTone.warning,
                    icon: connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<String?>(
                  valueListenable: sched.lastBackupAtNotifier,
                  builder: (_, lastAt, __) => AppStatRow(
                    label: 'Last Backup',
                    value: _formatIsoShort(lastAt),
                  ),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: sched.intervalHoursNotifier,
                  builder: (_, hrs, __) => AppStatRow(
                    label: 'Auto-Backup Schedule',
                    value: hrs == 0 ? 'Manual Only' : 'Every $hrs hour${hrs == 1 ? "" : "s"}',
                  ),
                ),
                const Divider(height: 20),
                const Text(
                  'Recent Notifications',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<List<BackupNotificationItem>>(
                  valueListenable: sched.notificationsNotifier,
                  builder: (_, items, __) {
                    if (items.isEmpty) {
                      return Text(
                        'Abhi koi backup activity log nahi hai.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      );
                    }
                    return Column(
                      children: items.take(8).map((n) {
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
                                      '${n.title} • ${DateFormat('hh:mm a').format(n.time)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      n.detail,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.backup_outlined, size: 16),
            label: const Text('Backup Now'),
            onPressed: () {
              Navigator.of(ctx).pop();
              sched.runBackupIfChanged(reason: 'Header Quick Backup');
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.settings_outlined, size: 16),
            label: const Text('Open Backup Settings'),
            onPressed: () {
              Navigator.of(ctx).pop();
              _openBackupSettings();
            },
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  static const List<NavigationDestination> _destinations = [
    NavigationDestination(
      icon: Icon(Icons.inventory_2_outlined),
      selectedIcon: Icon(Icons.inventory_2),
      label: 'Stock',
    ),
    NavigationDestination(
      icon: Icon(Icons.swap_horiz_outlined),
      selectedIcon: Icon(Icons.swap_horiz),
      label: 'In / Sale',
    ),
    NavigationDestination(
      icon: Icon(Icons.content_cut_outlined),
      selectedIcon: Icon(Icons.content_cut),
      label: 'Silai',
    ),
    NavigationDestination(
      icon: Icon(Icons.auto_awesome_outlined),
      selectedIcon: Icon(Icons.auto_awesome),
      label: 'EMB',
    ),
    NavigationDestination(
      icon: Icon(Icons.calendar_month_outlined),
      selectedIcon: Icon(Icons.calendar_month),
      label: 'Monthly',
    ),
    NavigationDestination(
      icon: Icon(Icons.table_view_outlined),
      selectedIcon: Icon(Icons.table_view),
      label: 'Excel Export',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: AppStrings.navSettings,
    ),
  ];

  Widget _currentPage() {
    return switch (_selectedIndex) {
      0 => const InventoryScreen(),
      1 => const InwardSalesScreen(),
      2 => const SilaiScreen(),
      3 => const EmbScreen(),
      4 => const MonthlyCycleScreen(),
      5 => const DataPreviewScreen(),
      _ => SettingsScreen(
          key: ValueKey('settings_tab_$_settingsInitialTab'),
          onLockNow: widget.onLockNow,
          initialTabIndex: _settingsInitialTab,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: isWide ? AppSpacing.lg : AppSpacing.sm,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.textOnPrimary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              child: const Icon(
                Icons.inventory_2_outlined,
                color: AppColors.textOnPrimary,
                size: 18,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: ValueListenableBuilder<String>(
                valueListenable: AppBrandingService.instance.appNameNotifier,
                builder: (context, appName, _) => Text(
                  appName,
                  softWrap: true,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: AutoBackupScheduler.instance.connectedNotifier,
            builder: (context, connected, _) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _openBackupSettings,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: connected
                        ? AppColors.profit.withValues(alpha: 0.22)
                        : AppColors.warning.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: connected
                          ? const Color(0xFF6EE7B7).withValues(alpha: 0.7)
                          : const Color(0xFFFCD34D).withValues(alpha: 0.8),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                        size: 14,
                        color: connected ? const Color(0xFF6EE7B7) : const Color(0xFFFCD34D),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        connected ? 'Drive Connected' : 'Connect Drive',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: connected ? const Color(0xFF6EE7B7) : const Color(0xFFFCD34D),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AutoBackupScheduler.instance.connectedNotifier,
            builder: (context, connected, _) => ValueListenableBuilder<String?>(
              valueListenable: AutoBackupScheduler.instance.remoteUpdateNotifier,
              builder: (context, remoteNotice, _) {
                final showDot = !connected || remoteNotice != null;
                return IconButton(
                  tooltip: 'Backup Notifications',
                  onPressed: _showBackupNotificationsDialog,
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.notifications_outlined),
                      if (showDot)
                        Positioned(
                          right: -1,
                          top: -1,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: remoteNotice != null ? AppColors.profit : AppColors.warning,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: IconButton(
              tooltip: SecurityStrings.lockNow,
              icon: const Icon(Icons.lock_outline),
              onPressed: widget.onLockNow,
            ),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: MediaQuery.sizeOf(context).height - kToolbarHeight,
                    ),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        selectedIndex: _selectedIndex,
                        labelType: NavigationRailLabelType.all,
                        minWidth: 92,
                        groupAlignment: -0.95,
                        onDestinationSelected: (i) =>
                            setState(() => _selectedIndex = i),
                        destinations: _destinations
                            .map((d) => NavigationRailDestination(
                                  icon: d.icon,
                                  selectedIcon: d.selectedIcon,
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  label: Text(
                                    d.label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ))
                            .toList(),
                        trailing: Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: ValueListenableBuilder<String>(
                                valueListenable: AuditLogService.instance.operatorNameNotifier,
                                builder: (ctx, name, _) {
                                  final isDark = Theme.of(ctx).brightness == Brightness.dark;
                                  return Tooltip(
                                    message: 'My Profile ($name)',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: _openProfile,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CircleAvatar(
                                              radius: 18,
                                              backgroundColor: isDark
                                                  ? const Color(0xFF1E3A8A)
                                                  : AppColors.navyPrimary,
                                              child: Text(
                                                _profileInitial(name),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              _shortFirstName(name),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _currentPage()),
              ],
            )
          : _currentPage(),
      drawer: isWide
          ? null
          : Drawer(
              backgroundColor: Theme.of(context).colorScheme.surface,
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  DrawerHeader(
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const Icon(
                          Icons.inventory_2_outlined,
                          color: Colors.white,
                          size: 30,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ValueListenableBuilder<String>(
                          valueListenable: AppBrandingService.instance.appNameNotifier,
                          builder: (context, appName, _) => Text(
                            appName,
                            softWrap: true,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        const Text(
                          AppStrings.appTagline,
                          softWrap: true,
                          style: TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  ..._destinations.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final d = entry.value;
                    final selected = idx == _selectedIndex;
                    final theme = Theme.of(context);
                    final isDark = theme.brightness == Brightness.dark;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                        ),
                        selected: selected,
                        selectedTileColor: theme.colorScheme.primary
                            .withValues(alpha: isDark ? 0.28 : 0.12),
                        selectedColor: isDark ? Colors.white : theme.colorScheme.primary,
                        leading: selected ? d.selectedIcon : d.icon,
                        title: Text(
                          d.label,
                          style: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        onTap: () {
                          setState(() => _selectedIndex = idx);
                          Navigator.of(context).pop();
                        },
                      ),
                    );
                  }),
                  const Divider(height: 24),
                  ValueListenableBuilder<String>(
                    valueListenable: AuditLogService.instance.operatorNameNotifier,
                    builder: (ctx, name, _) {
                      final isDark = Theme.of(ctx).brightness == Brightness.dark;
                      return ListTile(
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: isDark ? const Color(0xFF1E3A8A) : AppColors.navyPrimary,
                          child: Text(
                            _profileInitial(name),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                          ),
                        ),
                        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: const Text('View / Edit Profile', style: TextStyle(fontSize: 11.5)),
                        onTap: () {
                          Navigator.of(context).pop();
                          _openProfile();
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }
}
