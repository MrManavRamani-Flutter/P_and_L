import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';
import 'sku_ledger_screen.dart';

/// Clean, easy-to-read Inventory Master screen (replaces `INVENTORY DATA` + `sku name`).
/// User only enters SKU & Opening Stock — every formula auto-calculates!
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _repo = StockRepository();
  List<InventorySummaryRow> _rows = [];
  bool _loading = true;
  bool _reorderOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await _repo.getInventoryDashboard();
    if (!mounted) return;
    setState(() {
      _rows = data;
      _loading = false;
    });
  }

  Future<void> _openSkuDialog([InventorySummaryRow? existing]) async {
    final skuCtrl = TextEditingController(text: existing?.sku.skuCode ?? '');
    final styleCtrl = TextEditingController(text: existing?.sku.styleCode ?? '');
    final sizeCtrl = TextEditingController(text: existing?.sku.size ?? '');
    final openCtrl = TextEditingController(text: (existing?.sku.openingStock ?? 0).toString());
    final fabCtrl = TextEditingController(text: (existing?.sku.fabricLeadDays ?? 10).toString());
    final workCtrl = TextEditingController(text: (existing?.sku.workLeadDays ?? 10).toString());
    final silaiCtrl = TextEditingController(text: (existing?.sku.silaiLeadDays ?? 10).toString());
    final p25Ctrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(existing?.sku.price2025Paise ?? 0).toStringAsFixed(2),
    );
    final p26Ctrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(existing?.sku.price2026Paise ?? 0).toStringAsFixed(2),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add New SKU' : 'Edit SKU — ${existing.sku.skuCode}'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(controller: skuCtrl, label: 'SKU Code', hint: 'e.g. OM-102-M'),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: styleCtrl, label: 'Style Code')),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: AppTextField(controller: sizeCtrl, label: 'Size', hint: 'M / L / XL')),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: openCtrl,
                  label: 'Opening Stock',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: fabCtrl, label: 'Fabric Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: workCtrl, label: 'Work Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: silaiCtrl, label: 'Silai Days', keyboardType: TextInputType.number)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: p25Ctrl, label: 'Price 2025 (₹)', keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: AppTextField(controller: p26Ctrl, label: 'Price 2026 (₹)', keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Save SKU', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );

    if (ok == true && skuCtrl.text.trim().isNotEmpty) {
      await _repo.upsertSku(
        skuUuid: existing?.sku.skuUuid,
        skuCode: skuCtrl.text.trim(),
        styleCode: styleCtrl.text.trim(),
        size: sizeCtrl.text.trim(),
        openingStock: int.tryParse(openCtrl.text.trim()) ?? 0,
        fabricLeadDays: int.tryParse(fabCtrl.text.trim()) ?? 10,
        workLeadDays: int.tryParse(workCtrl.text.trim()) ?? 10,
        silaiLeadDays: int.tryParse(silaiCtrl.text.trim()) ?? 10,
        price2025Rupees: double.tryParse(p25Ctrl.text.trim()) ?? 0,
        price2026Rupees: double.tryParse(p26Ctrl.text.trim()) ?? 0,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'SKU saved cleanly!');
    }

    skuCtrl.dispose();
    styleCtrl.dispose();
    sizeCtrl.dispose();
    openCtrl.dispose();
    fabCtrl.dispose();
    workCtrl.dispose();
    silaiCtrl.dispose();
    p25Ctrl.dispose();
    p26Ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalOffice = _rows.fold<int>(0, (s, r) => s + r.officeInventory);
    final totalSilaiPend = _rows.fold<int>(0, (s, r) => s + r.silaiPending);
    final totalEmbPend = _rows.fold<int>(0, (s, r) => s + r.embPending);
    final reorderCount = _rows.where((r) => r.productionRequirement > 0).length;
    final visible = _reorderOnly
        ? _rows.where((r) => r.productionRequirement > 0).toList()
        : _rows;

    return AppPageContainer(
      title: 'Stock Master (Inventory)',
      subtitle: 'Auto-calculated from Inward, Sales, Silai & EMB — zero Excel bugs',
      onRefresh: _load,
      actions: [
        AppSecondaryButton(
          label: _reorderOnly ? 'Showing Reorder Only' : 'Filter: Reorder Only',
          icon: Icons.filter_alt_outlined,
          onPressed: () => setState(() => _reorderOnly = !_reorderOnly),
        ),
        AppPrimaryButton(
          label: 'Add SKU',
          icon: Icons.add,
          onPressed: () => _openSkuDialog(),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 210,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Office Inventory',
              value: totalOffice.toString(),
              subtitle: '${_rows.length} active SKUs',
              accentColor: AppColors.navyPrimary,
              icon: Icons.inventory_2_outlined,
            ),
            SummaryCard(
              title: 'Need Reorder (P req > 0)',
              value: reorderCount.toString(),
              subtitle: 'Tap Filter to view',
              accentColor: reorderCount > 0 ? AppColors.loss : AppColors.profit,
              icon: Icons.warning_amber_rounded,
            ),
            SummaryCard(
              title: 'Silai Pending',
              value: totalSilaiPend.toString(),
              subtitle: 'Across all open lots',
              accentColor: AppColors.warning,
              icon: Icons.content_cut_outlined,
            ),
            SummaryCard(
              title: 'EMB Pending',
              value: totalEmbPend.toString(),
              subtitle: 'Issued − Received',
              accentColor: AppColors.slateSecondary,
              icon: Icons.auto_awesome_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (visible.isEmpty)
          AppEmptyState(
            icon: Icons.inventory_2_outlined,
            title: _rows.isEmpty ? 'No SKUs Added Yet' : 'No Reorder Required',
            message: _rows.isEmpty
                ? 'Tap "Add SKU" to create your first item. All stock & reorder numbers calculate automatically.'
                : 'Great! Every SKU currently has sufficient stock + pending pipeline.',
            action: _rows.isEmpty
                ? AppPrimaryButton(label: 'Add First SKU', icon: Icons.add, onPressed: () => _openSkuDialog())
                : null,
          )
        else
          AppDataTable(
            minWidth: 1050,
            columns: const [
              'SKU',
              'Opening',
              'Fresh In',
              'Return In',
              'Sales',
              'Office Stock',
              '30d Sale',
              'Avg/Day',
              'Age (Days)',
              'Lead',
              'Silai Pend.',
              'EMB Pend.',
              'P req.',
              'Val 2026',
              'Ledger / Edit',
            ],
            rows: visible.map((r) {
              final needOrder = r.productionRequirement > 0;
              return [
                Text(r.sku.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${r.sku.openingStock}'),
                Text('${r.freshInward}'),
                Text('${r.returnInward}'),
                Text('${r.currentMonthOutward}'),
                Text(
                  '${r.officeInventory}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.navyPrimary),
                ),
                Text('${r.last30DaysSale}'),
                Text(r.avgSalePerDay.toStringAsFixed(2)),
                Text(r.stockAgeDays == null ? '—' : '${r.stockAgeDays}d'),
                Text('${r.leadDays}d'),
                Text('${r.silaiPending}'),
                Text('${r.embPending}'),
                AppStatusBadge(
                  label: r.productionRequirement.toStringAsFixed(0),
                  tone: needOrder ? AppStatusTone.danger : AppStatusTone.success,
                ),
                Text(MoneyUtils.formatPaise(r.valuation2026Paise)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'View SKU Ledger',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.menu_book_outlined, size: 19, color: AppColors.slateSecondary),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SkuLedgerScreen(summary: r),
                        ),
                      ),
                    ),
                    AppRowActions(onEdit: () => _openSkuDialog(r)),
                  ],
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}

