import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../services/backup/auto_backup_scheduler.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/export/daily_report_service.dart';
import '../../services/security/app_lock_service.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/app_snackbar.dart';
import 'backup_notifications_screen.dart';
import 'calculator_screen.dart';
import 'data_preview_screen.dart';
import 'emb_screen.dart';
import 'global_search_dialog.dart';
import 'inventory_screen.dart';
import 'inward_sales_screen.dart';
import 'monthly_cycle_screen.dart';
import 'production_manager_screen.dart';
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
    AppLockService.instance.refreshLockActiveNotifier();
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
      _selectedIndex = _destinations.length - 1;
    });
  }

  void _showBackupNotificationsDialog() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackupNotificationsScreen(
          onOpenBackupSettings: _openBackupSettings,
        ),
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
      icon: Icon(Icons.factory_outlined),
      selectedIcon: Icon(Icons.factory),
      label: 'Production',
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
      icon: Icon(Icons.calculate_outlined),
      selectedIcon: Icon(Icons.calculate),
      label: 'Calculator',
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
      4 => const ProductionManagerScreen(),
      5 => const MonthlyCycleScreen(),
      6 => const DataPreviewScreen(),
      7 => const CalculatorScreen(),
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
            ValueListenableBuilder<String?>(
              valueListenable: AppBrandingService.instance.logoPathNotifier,
              builder: (context, logoPath, _) {
                if (logoPath != null && File(logoPath).existsSync()) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    child: Image.file(
                      File(logoPath),
                      width: 30,
                      height: 30,
                      fit: BoxFit.cover,
                    ),
                  );
                }
                return Container(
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
                );
              },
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
          IconButton(
            tooltip: 'Quick Search (SKU, Party, Challan)',
            icon: const Icon(Icons.search),
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (_) => GlobalSearchDialog(
                  onNavigateToTab: (idx) => setState(() => _selectedIndex = idx),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Copy Daily WhatsApp Report',
            icon: const Icon(Icons.summarize_outlined),
            onPressed: () async {
              final report = await DailyReportService.instance.buildTodayWhatsAppSummary();
              await Clipboard.setData(ClipboardData(text: report));
              if (mounted) {
                AppSnackbar.success(context, 'Today\'s WhatsApp Report copied!');
              }
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AutoBackupScheduler.instance.connectedNotifier,
            builder: (context, connected, _) {
              if (!connected) return const SizedBox.shrink();
              return ValueListenableBuilder<bool>(
                valueListenable: AutoBackupScheduler.instance.isSyncingNotifier,
                builder: (context, syncing, _) => ValueListenableBuilder<int>(
                  valueListenable: AutoBackupScheduler.instance.pendingRestoreCountNotifier,
                  builder: (context, restoreCount, _) => ValueListenableBuilder<int>(
                    valueListenable: AutoBackupScheduler.instance.pendingBackupCountNotifier,
                    builder: (context, backupCount, _) {
                      if (restoreCount == 0 && backupCount == 0) {
                        return const SizedBox.shrink();
                      }
                      final bothPending = restoreCount > 0 && backupCount > 0;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (restoreCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: syncing
                                    ? null
                                    : () async {
                                        try {
                                          final msg = await AutoBackupScheduler.instance
                                              .restoreFromDriveNow();
                                          if (mounted) AppSnackbar.success(context, msg);
                                        } catch (e) {
                                          if (mounted) {
                                            AppSnackbar.error(context, 'Restore failed: $e');
                                          }
                                        }
                                      },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.info.withValues(alpha: 0.25),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: const Color(0xFF93C5FD).withValues(alpha: 0.8),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (syncing)
                                        const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFF93C5FD),
                                          ),
                                        )
                                      else
                                        const Icon(
                                          Icons.cloud_download_outlined,
                                          size: 14,
                                          color: Color(0xFF93C5FD),
                                        ),
                                      const SizedBox(width: 5),
                                      Text(
                                        bothPending
                                            ? '1. Restore ($restoreCount)'
                                            : 'Restore ($restoreCount)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF93C5FD),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (backupCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: syncing
                                    ? null
                                    : () async {
                                        try {
                                          final ok = await AutoBackupScheduler.instance
                                              .runBackupIfChanged(
                                            reason: 'Quick Top Bar Backup',
                                          );
                                          if (mounted) {
                                            if (ok) {
                                              AppSnackbar.success(
                                                context,
                                                'Backup uploaded to Google Drive!',
                                              );
                                            } else {
                                              AppSnackbar.info(
                                                context,
                                                AutoBackupScheduler.instance.statusNotifier.value,
                                              );
                                            }
                                          }
                                        } catch (e) {
                                          if (mounted) {
                                            AppSnackbar.error(context, 'Backup failed: $e');
                                          }
                                        }
                                      },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.warning.withValues(alpha: 0.25),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: const Color(0xFFFCD34D).withValues(alpha: 0.85),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (syncing)
                                        const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFFFCD34D),
                                          ),
                                        )
                                      else
                                        const Icon(
                                          Icons.cloud_upload_outlined,
                                          size: 14,
                                          color: Color(0xFFFCD34D),
                                        ),
                                      const SizedBox(width: 5),
                                      Text(
                                        bothPending
                                            ? '2. Backup ($backupCount)'
                                            : 'Backup ($backupCount)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFFCD34D),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              );
            },
          ),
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
            builder: (context, connected, _) => ValueListenableBuilder<int>(
              valueListenable: AutoBackupScheduler.instance.pendingRestoreCountNotifier,
              builder: (context, restoreCount, _) => ValueListenableBuilder<int>(
                valueListenable: AutoBackupScheduler.instance.pendingBackupCountNotifier,
                builder: (context, backupCount, _) {
                  final totalBadge = connected ? (restoreCount + backupCount) : 0;
                  final showDot = !connected;
                  return IconButton(
                    tooltip: connected
                        ? 'Backup Notifications ($backupCount backup, $restoreCount restore)'
                        : 'Backup Notifications (Drive Offline)',
                    onPressed: _showBackupNotificationsDialog,
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(Icons.notifications_outlined),
                        if (totalBadge > 0)
                          Positioned(
                            right: -6,
                            top: -5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                              decoration: BoxDecoration(
                                color: restoreCount > 0 ? AppColors.info : AppColors.warning,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                totalBadge > 99 ? '99+' : '$totalBadge',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          )
                        else if (showDot)
                          Positioned(
                            right: -1,
                            top: -1,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.warning,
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
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AppLockService.instance.lockActiveNotifier,
            builder: (context, lockActive, _) {
              if (!lockActive) return const SizedBox(width: AppSpacing.sm);
              return Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: IconButton(
                  tooltip: SecurityStrings.lockNow,
                  icon: const Icon(Icons.lock_outline),
                  onPressed: widget.onLockNow,
                ),
              );
            },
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
                        onDestinationSelected: (i) {
                          setState(() => _selectedIndex = i);
                          unawaited(AutoBackupScheduler.instance.refreshLocalChangeCount());
                        },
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
