import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import 'backup_sync_screen.dart';
import 'dashboard_screen.dart';
import 'data_preview_screen.dart';
import 'expenses_screen.dart';
import 'pnl_screen.dart';
import 'production_entry_screen.dart';
import 'records_screen.dart';
import 'recycle_bin_screen.dart';
import 'settings_screen.dart';

/// Clean, responsive application shell:
/// - Wide Desktop (Windows / macOS): Polished left NavigationRail with brand mark
/// - Mobile (Android / iOS): Clean Drawer with branded header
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
      icon: Icon(Icons.dashboard_outlined),
      selectedIcon: Icon(Icons.dashboard),
      label: AppStrings.navHome,
    ),
    NavigationDestination(
      icon: Icon(Icons.add_box_outlined),
      selectedIcon: Icon(Icons.add_box),
      label: AppStrings.navEntry,
    ),
    NavigationDestination(
      icon: Icon(Icons.table_chart_outlined),
      selectedIcon: Icon(Icons.table_chart),
      label: AppStrings.navRecords,
    ),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long),
      label: AppStrings.navExpenses,
    ),
    NavigationDestination(
      icon: Icon(Icons.analytics_outlined),
      selectedIcon: Icon(Icons.analytics),
      label: AppStrings.navPnl,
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
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: AppStrings.navSettings,
    ),
  ];

  Widget _currentPage() {
    return switch (_selectedIndex) {
      0 => const DashboardScreen(),
      1 => const ProductionEntryScreen(),
      2 => const RecordsScreen(),
      3 => const ExpensesScreen(),
      4 => const PnlScreen(),
      5 => const DataPreviewScreen(),
      6 => const BackupSyncScreen(),
      7 => const RecycleBinScreen(),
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
                Icons.precision_manufacturing_outlined,
                color: AppColors.textOnPrimary,
                size: 18,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Flexible(
              child: Text(
                AppStrings.appName,
                softWrap: true,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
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
              backgroundColor: AppColors.surface,
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  const DrawerHeader(
                    decoration: BoxDecoration(color: AppColors.navyPrimary),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Icon(
                          Icons.precision_manufacturing_outlined,
                          color: AppColors.textOnPrimary,
                          size: 30,
                        ),
                        SizedBox(height: AppSpacing.sm),
                        Text(
                          AppStrings.appName,
                          softWrap: true,
                          style: TextStyle(
                            color: AppColors.textOnPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: AppSpacing.xs),
                        Text(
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
                        selectedTileColor: AppColors.accentSoft,
                        selectedColor: AppColors.navyPrimary,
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
