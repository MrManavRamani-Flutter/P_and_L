import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/money_utils.dart';
import '../../services/inventory/monthly_cycle_service.dart';
import '../widgets/widgets.dart';

/// Monthly Stock Closing & Rollover Cycle + Year-Wise History Screen.
///
/// Workflow:
/// - Select a month (e.g. **`Dec, 2026`**) and click **"Close Month & Roll Over"**.
/// - Saves a permanent snapshot sheet (`Dec, 2026`) in SQLite + exports a
///   styled Excel workbook (`OM_MAVTAR_STOCK_Dec_2026.xlsx`) into `OM_MAVTAR_Backups`.
/// - Automatically sets **`Jan, 2027` Opening Stock = `Dec, 2026` Closing Office Inventory**!
/// - Browse **Year-Wise Totals** & **Month-by-Month Sheets** anytime.
class MonthlyCycleScreen extends StatefulWidget {
  const MonthlyCycleScreen({super.key});

  @override
  State<MonthlyCycleScreen> createState() => _MonthlyCycleScreenState();
}

class _MonthlyCycleScreenState extends State<MonthlyCycleScreen> {
  final _service = MonthlyCycleService.instance;

  int _closeYear = DateTime.now().year;
  int _closeMonth = DateTime.now().month;
  int _selectedYearFilter = DateTime.now().year;

  List<int> _years = [];
  List<MonthlyPeriodSummary> _periods = [];
  MonthlyPeriodSummary? _activeSheet;
  List<MonthlySkuSnapshot> _activeRows = [];

  bool _loading = true;
  bool _busy = false;
  String? _unclosedPrevLabel;

  static const List<String> _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final years = await _service.getAvailableYears();
    final safeYear = years.contains(_selectedYearFilter) ? _selectedYearFilter : years.first;
    final periods = await _service.getAllPeriodSummaries(yearFilter: safeYear);

    MonthlyPeriodSummary? active = _activeSheet;
    List<MonthlySkuSnapshot> activeRows = [];
    if (active != null && periods.any((p) => p.periodKey == active!.periodKey)) {
      active = periods.firstWhere((p) => p.periodKey == active!.periodKey);
      activeRows = await _service.getSnapshotsForPeriod(active.periodKey);
    } else if (periods.isNotEmpty) {
      active = periods.first;
      activeRows = await _service.getSnapshotsForPeriod(active.periodKey);
    } else {
      active = null;
    }

    // Check if previous month is still unclosed (reminder banner).
    final prevDate = DateTime(DateTime.now().year, DateTime.now().month - 1, 1);
    final prevKey = MonthlyCycleService.formatPeriodKey(prevDate.year, prevDate.month);
    final prevClosed = await _service.isPeriodClosed(prevKey);

    if (!mounted) return;
    setState(() {
      _years = years;
      _selectedYearFilter = safeYear;
      _periods = periods;
      _activeSheet = active;
      _activeRows = activeRows;
      _unclosedPrevLabel = prevClosed
          ? null
          : MonthlyCycleService.formatPeriodLabel(prevDate.year, prevDate.month);
      _loading = false;
    });
  }

  Future<void> _performCloseMonth() async {
    final periodKey = MonthlyCycleService.formatPeriodKey(_closeYear, _closeMonth);
    final currentLabel = MonthlyCycleService.formatPeriodLabel(_closeYear, _closeMonth);
    final next = MonthlyCycleService.nextMonth(_closeYear, _closeMonth);
    final nextLabel = MonthlyCycleService.formatPeriodLabel(next.year, next.month);

    final alreadyClosed = await _service.isPeriodClosed(periodKey);
    if (!mounted) return;

    final ok = await AppConfirmDialog.show(
      context,
      title: alreadyClosed
          ? 'Re-Close "$currentLabel"? (Already Closed)'
          : 'Close "$currentLabel" & Start "$nextLabel"?',
      message: alreadyClosed
          ? '"$currentLabel" pehle se closed hai! Dobara close karne par snapshot overwrite hoga aur "$nextLabel" ka Opening Stock dubara carry-forward hoga.'
          : 'This will:\n1. Save the complete "$currentLabel" stock snapshot.\n2. Automatically set "$nextLabel" Opening Stock = "$currentLabel" Closing Office Inventory.\n3. Save an uninstall-safe Excel copy in OM_MAVTAR_Backups/Monthly_Sheets/$_closeYear/.',
      confirmLabel: alreadyClosed ? 'Re-Close & Overwrite' : 'Close & Roll Over',
      destructive: alreadyClosed,
    );
    if (!ok) return;

    setState(() => _busy = true);
    try {
      final result = await _service.closeMonthAndRollover(
        year: _closeYear,
        month: _closeMonth,
      );
      _selectedYearFilter = _closeYear;
      _activeSheet = result.summary;
      await _load();
      if (!mounted) return;
      AppSnackbar.success(
        context,
        '✓ "$currentLabel" closed (${result.summary.skuCount} SKUs). "$nextLabel" Opening Stock updated!',
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Month closing failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPeriodSheet(MonthlyPeriodSummary period) async {
    final rows = await _service.getSnapshotsForPeriod(period.periodKey);
    if (!mounted) return;
    setState(() {
      _activeSheet = period;
      _activeRows = rows;
    });
  }

  Future<void> _exportPeriod(MonthlyPeriodSummary period) async {
    try {
      final file = await _service.exportMonthWithSaveDialog(
        periodKey: period.periodKey,
        periodLabel: period.periodLabel,
      );
      if (!mounted || file == null) return;
      AppSnackbar.success(context, 'Exported "${period.periodLabel}": ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Export failed: $e');
    }
  }

  Future<void> _editSnapshotRow(MonthlySkuSnapshot row) async {
    final openCtrl = TextEditingController(text: row.openingStock.toString());
    final freshCtrl = TextEditingController(text: row.freshInward.toString());
    final retCtrl = TextEditingController(text: row.returnInward.toString());
    final outCtrl = TextEditingController(text: row.outwardSale.toString());

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${row.periodLabel} — ${row.skuCode}'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppInfoBanner(
                  title: 'Auto-Cascade Update',
                  message:
                      'Save karte hi is month ka Closing Inventory aur aage ke sabhi months / Current Month ka Opening Stock apne aap sync ho jaayega.',
                  tone: AppStatusTone.info,
                  icon: Icons.sync,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(controller: openCtrl, label: 'Opening Stock', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: freshCtrl, label: 'Fresh Inward', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: retCtrl, label: 'Return Inward', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: outCtrl, label: 'Outward Sale', keyboardType: TextInputType.number),
              ],
            ),
          ),
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Save & Cascade', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );

    final newOpen = int.tryParse(openCtrl.text.trim()) ?? row.openingStock;
    final newFresh = int.tryParse(freshCtrl.text.trim()) ?? row.freshInward;
    final newRet = int.tryParse(retCtrl.text.trim()) ?? row.returnInward;
    final newOut = int.tryParse(outCtrl.text.trim()) ?? row.outwardSale;
    openCtrl.dispose();
    freshCtrl.dispose();
    retCtrl.dispose();
    outCtrl.dispose();

    if (ok == true) {
      final res = await _service.updateSnapshotAndCascade(
        periodKey: row.periodKey,
        skuCode: row.skuCode,
        openingStock: newOpen,
        freshInward: newFresh,
        returnInward: newRet,
        outwardSale: newOut,
      );
      await _load();
      if (mounted) {
        AppSnackbar.success(
          context,
          'Updated ${row.skuCode}! Synced ${res.updatedMonths} month(s) • Current Opening = ${res.newClosingStock} pcs.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentLabel = MonthlyCycleService.formatPeriodLabel(_closeYear, _closeMonth);
    final next = MonthlyCycleService.nextMonth(_closeYear, _closeMonth);
    final nextLabel = MonthlyCycleService.formatPeriodLabel(next.year, next.month);

    final yrFresh = _periods.fold<int>(0, (s, p) => s + p.freshInward);
    final yrReturn = _periods.fold<int>(0, (s, p) => s + p.returnInward);
    final yrOutward = _periods.fold<int>(0, (s, p) => s + p.outwardSale);
    final yrLatestClosing = _periods.isNotEmpty ? _periods.first.closingStock : 0;

    return AppPageContainer(
      title: 'Monthly Closing & Year-Wise Sheets',
      subtitle: 'Auto-rollover: Last month closing Office Inventory → Next month Opening Stock',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        if (_unclosedPrevLabel != null) ...[
          AppInfoBanner(
            title: 'Monthly Closing Reminder',
            message:
                'Last month ("$_unclosedPrevLabel") is not closed yet. Close it to save its snapshot and carry forward exact Opening Stock!',
            tone: AppStatusTone.warning,
            icon: Icons.notifications_active_outlined,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppSectionCard(
          title: 'Close Month & Generate New Sheet',
          subtitle: '"$currentLabel" ka Office Inventory → "$nextLabel" ka Opening Stock ban jaayega',
          icon: Icons.calendar_month_outlined,
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 170,
                child: AppDropdownField<int>(
                  label: 'Month',
                  value: _closeMonth,
                  items: List.generate(
                    12,
                    (i) => DropdownMenuItem(value: i + 1, child: Text(_monthNames[i])),
                  ),
                  onChanged: (v) => setState(() => _closeMonth = v ?? _closeMonth),
                ),
              ),
              SizedBox(
                width: 130,
                child: AppDropdownField<int>(
                  label: 'Year',
                  value: _closeYear,
                  items: [
                    for (var y = DateTime.now().year - 1; y <= DateTime.now().year + 3; y++)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (v) => setState(() => _closeYear = v ?? _closeYear),
                ),
              ),
              AppPrimaryButton(
                label: 'Close $currentLabel → $nextLabel',
                icon: Icons.check_circle_outline,
                isLoading: _busy,
                onPressed: _busy ? null : _performCloseMonth,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Year $_selectedYearFilter Fresh Inward',
              value: '$yrFresh pcs',
              subtitle: '${_periods.length} closed months',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.move_to_inbox_outlined,
            ),
            SummaryCard(
              title: 'Year $_selectedYearFilter Return Inward',
              value: '$yrReturn pcs',
              subtitle: 'Total customer returns',
              accentColor: AppColors.warning,
              tintBackground: AppColors.warningBg,
              icon: Icons.assignment_return_outlined,
            ),
            SummaryCard(
              title: 'Year $_selectedYearFilter Outward Sale',
              value: '$yrOutward pcs',
              subtitle: 'Across all 12 portals',
              accentColor: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
              icon: Icons.shopping_bag_outlined,
            ),
            SummaryCard(
              title: 'Latest Closing Stock',
              value: '$yrLatestClosing pcs',
              subtitle: _periods.isNotEmpty ? _periods.first.periodLabel : 'No closed month yet',
              accentColor: AppColors.info,
              tintBackground: AppColors.infoBg,
              icon: Icons.inventory_2_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Year-Wise Monthly Sheets ($_selectedYearFilter)',
          icon: Icons.view_list_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                child: AppDropdownField<int>(
                  label: 'Filter Year',
                  value: _selectedYearFilter,
                  items: _years.map((y) => DropdownMenuItem(value: y, child: Text('$y'))).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _selectedYearFilter = v);
                    _load();
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_periods.isEmpty)
                const AppEmptyState(
                  icon: Icons.calendar_today_outlined,
                  title: 'No Closed Monthly Sheets Yet',
                  message:
                      'Select a month above and click "Close Month" to generate your first permanent monthly sheet (e.g. Dec, 2026) and roll over opening stock to next month.',
                )
              else
                AppDataTable(
                  columnSpacing: 14,
                  horizontalMargin: 12,
                  columns: const [
                    'Month\nSheet',
                    'SKUs',
                    'Opening\nStock',
                    'Fresh\nInward',
                    'Return\nInward',
                    'Outward\nSale',
                    'Closing\nInventory',
                    'MoM Sale\nTrend',
                    'Valuation\n2026',
                    'View /\nExport',
                  ],
                  rows: _periods.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final p = entry.value;
                    final selected = _activeSheet?.periodKey == p.periodKey;
                    // Compare against previous (older) period in list (descending order)
                    final prev = (idx + 1 < _periods.length) ? _periods[idx + 1] : null;
                    Widget momWidget = const Text('—');
                    if (prev != null && prev.outwardSale > 0) {
                      final diffPct = ((p.outwardSale - prev.outwardSale) / prev.outwardSale) * 100;
                      final up = diffPct >= 0;
                      momWidget = AppStatusBadge(
                        label: '${up ? "▲ +" : "▼ "}${diffPct.toStringAsFixed(0)}%',
                        tone: up ? AppStatusTone.success : AppStatusTone.danger,
                      );
                    }
                    return [
                      Text(
                        p.periodLabel,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? (isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary)
                              : null,
                        ),
                      ),
                      Text('${p.skuCount}'),
                      Text('${p.openingStock}'),
                      Text('${p.freshInward}'),
                      Text('${p.returnInward}'),
                      Text('${p.outwardSale}'),
                      AppStatusBadge(label: '${p.closingStock}', tone: AppStatusTone.success),
                      momWidget,
                      Text(MoneyUtils.formatPaise(p.valuation2026Paise)),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppSecondaryButton(
                            label: 'View',
                            onPressed: () => _openPeriodSheet(p),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Export ${p.periodLabel} Excel',
                            icon: const Icon(Icons.download_outlined, size: 20),
                            onPressed: () => _exportPeriod(p),
                          ),
                        ],
                      ),
                    ];
                  }).toList(),
                ),
            ],
          ),
        ),
        if (_activeSheet != null && _activeRows.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Builder(
            builder: (ctx) {
              final fast = [..._activeRows]
                ..sort((a, b) => b.outwardSale.compareTo(a.outwardSale));
              final topFast = fast.where((r) => r.outwardSale > 0).take(5).toList();
              final slow = [..._activeRows]
                ..sort((a, b) => b.closingStock.compareTo(a.closingStock));
              final topSlow = slow.where((r) => r.outwardSale == 0 && r.closingStock > 0).take(5).toList();
              return AppSectionCard(
                title: 'Monthly Insights — ${_activeSheet!.periodLabel}',
                icon: Icons.insights_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (topFast.isNotEmpty) ...[
                      const Text('Top 5 Fast-Moving SKUs (Highest Sale)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: topFast
                            .map((r) => AppStatusBadge(
                                  label: '${r.skuCode}: ${r.outwardSale} sold',
                                  tone: AppStatusTone.success,
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (topSlow.isNotEmpty) ...[
                      const Text('Top 5 Slow / Dead Stock SKUs (0 Sale, High Closing)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: topSlow
                            .map((r) => AppStatusBadge(
                                  label: '${r.skuCode}: ${r.closingStock} pcs idle',
                                  tone: AppStatusTone.warning,
                                ))
                            .toList(),
                      ),
                    ] else
                      const Text('No zero-sale idle SKUs in this month.', style: TextStyle(fontSize: 12)),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSectionCard(
            title: 'Sheet Snapshot: ${_activeSheet!.periodLabel} (${_activeRows.length} SKUs)',
            subtitle: 'Immutable closing snapshot — exact data saved at month-end',
            icon: Icons.table_chart_outlined,
            child: AppDataTable(
              minWidth: 920,
              columnSpacing: 14,
              horizontalMargin: 12,
              columns: const [
                'SKU',
                'Opening\nStock',
                'Fresh\nInward',
                'Return\nInward',
                'Outward\nSale',
                'Closing\nInventory',
                'Silai\nPending',
                'EMB\nPending',
                'Valuation\n2026',
                'Edit',
              ],
              rows: _activeRows.map((x) {
                return [
                  Text(x.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${x.openingStock}'),
                  Text('${x.freshInward}'),
                  Text('${x.returnInward}'),
                  Text('${x.outwardSale}'),
                  AppStatusBadge(
                    label: '${x.closingStock}',
                    tone: x.closingStock <= 0 ? AppStatusTone.danger : AppStatusTone.success,
                  ),
                  Text('${x.silaiPending}'),
                  Text('${x.embPending}'),
                  Text(MoneyUtils.formatPaise(x.valuation2026Paise)),
                  AppRowActions(onEdit: () => _editSnapshotRow(x)),
                ];
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}
