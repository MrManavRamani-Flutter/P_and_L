import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../services/branding/app_branding_service.dart';
import 'backup_sync_screen.dart';
import 'data_preview_screen.dart';
import 'emb_screen.dart';
import 'help_screen.dart';
import 'inventory_screen.dart';
import 'inward_sales_screen.dart';
import 'recycle_bin_screen.dart';
import 'settings_screen.dart';
import 'silai_screen.dart';

/// Clean, uncluttered responsive navigation shell focused on Part 1
/// (OM MAVTAR STOCK) + core Backup, Viewer, Recycle Bin & Security Settings.
class HomeShell extends StatefulWidget {
  final VoidCallback onLockNow;

  const HomeShell({super.key, required this.onLockNow});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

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
      icon: Icon(Icons.preview_outlined),
      selectedIcon: Icon(Icons.preview),
      label: AppStrings.navViewer,
    ),
    NavigationDestination(
      icon: Icon(Icons.cloud_sync_outlined),
      selectedIcon: Icon(Icons.cloud_sync),
      label: AppStrings.navBackup,
    ),
    NavigationDestination(
      icon: Icon(Icons.restore_from_trash_outlined),
      selectedIcon: Icon(Icons.restore_from_trash),
      label: 'Trash',
    ),
    NavigationDestination(
      icon: Icon(Icons.help_outline),
      selectedIcon: Icon(Icons.help),
      label: 'Help',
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
      4 => const DataPreviewScreen(),
      5 => const BackupSyncScreen(),
      6 => const RecycleBinScreen(),
      7 => const HelpScreen(),
      _ => SettingsScreen(onLockNow: widget.onLockNow),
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
                        minWidth: 78,
                        groupAlignment: -0.95,
                        onDestinationSelected: (i) =>
                            setState(() => _selectedIndex = i),
                        destinations: _destinations
                            .map((d) => NavigationRailDestination(
                                  icon: d.icon,
                                  selectedIcon: d.selectedIcon,
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  label: Text(d.label),
                                ))
                            .toList(),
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
                        selectedTileColor: theme.colorScheme.primary.withValues(alpha: isDark ? 0.28 : 0.12),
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
                ],
              ),
            ),
    );
  }
}
