import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';
import 'sku_ledger_screen.dart';

enum _StockFilter { all, outOfStock, lowStock, requirement, silaiPending, embPending }

/// Clean, compact Inventory Master screen matching the conditional highlighting
/// of `OM MAVTAR STOCK` Google Sheet — zero horizontal scroll on desktop!
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _repo = StockRepository();
  List<InventorySummaryRow> _rows = [];
  bool _loading = true;
  _StockFilter _filter = _StockFilter.all;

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

  /// Compact colored pill mimicking Google Sheet conditional formatting.
  Widget _cellPill(String text, Color fg, Color bg, {bool bold = true}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _stockCell(int stock) {
    if (stock <= 0) {
      return _cellPill('$stock', AppColors.loss, AppColors.lossBg);
    }
    if (stock <= 3) {
      return _cellPill('$stock', AppColors.warning, AppColors.warningBg);
    }
    return _cellPill('$stock', AppColors.profit, AppColors.profitBg);
  }

  Widget _ageCell(int? ageDays, double avgSale) {
    if (ageDays == null) return const Text('—', style: TextStyle(color: AppColors.textMuted));
    if (avgSale > 0 && ageDays <= 15) {
      return _cellPill('${ageDays}d', AppColors.loss, AppColors.lossBg);
    }
    if (ageDays <= 45) {
      return _cellPill('${ageDays}d', AppColors.warning, AppColors.warningBg);
    }
    if (ageDays >= 90) {
      return _cellPill('${ageDays}d', AppColors.profit, AppColors.profitBg);
    }
    return Text('${ageDays}d');
  }

  Widget _pReqCell(double pReq) {
    final label = pReq.toStringAsFixed(0);
    if (pReq > 0) {
      return _cellPill(label, AppColors.loss, AppColors.lossBg);
    }
    if (pReq.round() == 0) {
      return _cellPill('0', AppColors.warning, AppColors.warningBg);
    }
    return _cellPill(label, AppColors.profit, AppColors.profitBg);
  }

  Widget _pendingCell(int qty) {
    if (qty > 0) {
      return _cellPill('$qty', AppColors.warning, AppColors.warningBg);
    }
    return const Text('0', style: TextStyle(color: AppColors.textMuted));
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
                AppTextField(controller: openCtrl, label: 'Opening Stock', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: fabCtrl, label: 'Fabric Lead Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: workCtrl, label: 'Work Lead Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: silaiCtrl, label: 'Silai Lead Days', keyboardType: TextInputType.number)),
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

  String _compactInr(int paise) {
    final rupees = paise / 100.0;
    if (rupees >= 100000) return '₹${(rupees / 100000).toStringAsFixed(2)}L';
    if (rupees >= 1000) return '₹${rupees.toStringAsFixed(0)}';
    return '₹${rupees.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalOffice = _rows.fold<int>(0, (s, r) => s + r.officeInventory);
    final totalValuation26 = _rows.fold<int>(0, (s, r) => s + r.valuation2026Paise);
    final totalSilaiPend = _rows.fold<int>(0, (s, r) => s + r.silaiPending);
    final totalSilaiGiven = _rows.fold<int>(0, (s, r) => s + r.totalSilaiProgram);
    final totalEmbPend = _rows.fold<int>(0, (s, r) => s + r.embPending);
    final totalEmbIssued = _rows.fold<int>(0, (s, r) => s + r.totalEmbProgram);
    final emptyCount = _rows.where((r) => r.officeInventory <= 0).length;
    final lowCount = _rows.where((r) => r.officeInventory > 0 && r.officeInventory <= 3).length;
    final reorderRows = _rows.where((r) => r.productionRequirement > 0);
    final reorderCount = reorderRows.length;
    final reorderTotalPcs = reorderRows.fold<double>(0, (s, r) => s + r.productionRequirement).ceil();
    final emptyPct = _rows.isEmpty ? 0.0 : (emptyCount / _rows.length) * 100;
    final lowPct = _rows.isEmpty ? 0.0 : (lowCount / _rows.length) * 100;

    final silaiPendCount = _rows.where((r) => r.silaiPending > 0).length;
    final embPendCount = _rows.where((r) => r.embPending > 0).length;

    final visible = switch (_filter) {
      _StockFilter.all => _rows,
      _StockFilter.outOfStock => _rows.where((r) => r.officeInventory <= 0).toList(),
      _StockFilter.lowStock => _rows.where((r) => r.officeInventory > 0 && r.officeInventory <= 3).toList(),
      _StockFilter.requirement => _rows.where((r) => r.productionRequirement > 0).toList(),
      _StockFilter.silaiPending => _rows.where((r) => r.silaiPending > 0).toList(),
      _StockFilter.embPending => _rows.where((r) => r.embPending > 0).toList(),
    };

    return AppPageContainer(
      title: 'Stock Master',
      subtitle: '${_rows.length} SKUs  •  Tap any card below to filter  •  Red = Out / Requirement  •  Amber = Low / Pending  •  Green = Healthy',
      maxWidth: 1600,
      onRefresh: _load,
      actions: [
        AppPrimaryButton(
          label: 'Add SKU',
          icon: Icons.add,
          onPressed: () => _openSkuDialog(),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 185,
          maxColumns: 6,
          children: [
            SummaryCard(
              title: 'Office Stock',
              value: '$totalOffice pcs',
              subtitle: '${_rows.length} SKUs • Val ${_compactInr(totalValuation26)}',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.inventory_2_outlined,
              selected: _filter == _StockFilter.all,
              onTap: () => setState(() => _filter = _StockFilter.all),
            ),
            SummaryCard(
              title: 'Out of Stock',
              value: '$emptyCount SKUs',
              subtitle: 'Stock = 0 pcs (${emptyPct.toStringAsFixed(1)}%)',
              accentColor: emptyCount > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: emptyCount > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.error_outline,
              selected: _filter == _StockFilter.outOfStock,
              onTap: () => setState(() => _filter = _StockFilter.outOfStock),
            ),
            SummaryCard(
              title: 'Low Stock',
              value: '$lowCount SKUs',
              subtitle: 'Stock 1–3 pcs (${lowPct.toStringAsFixed(1)}%)',
              accentColor: lowCount > 0 ? AppColors.warning : AppColors.profit,
              tintBackground: lowCount > 0 ? AppColors.warningBg : AppColors.profitBg,
              icon: Icons.inventory_outlined,
              selected: _filter == _StockFilter.lowStock,
              onTap: () => setState(() => _filter = _StockFilter.lowStock),
            ),
            SummaryCard(
              title: 'Requirement',
              value: '$reorderCount SKUs',
              subtitle: 'Total Req: +$reorderTotalPcs pcs',
              accentColor: reorderCount > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: reorderCount > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.warning_amber_rounded,
              selected: _filter == _StockFilter.requirement,
              onTap: () => setState(() => _filter = _StockFilter.requirement),
            ),
            SummaryCard(
              title: 'Silai Pending',
              value: '$totalSilaiPend pcs',
              subtitle: '$silaiPendCount SKUs • Given: $totalSilaiGiven',
              accentColor: AppColors.warning,
              tintBackground: AppColors.warningBg,
              icon: Icons.content_cut_outlined,
              selected: _filter == _StockFilter.silaiPending,
              onTap: () => setState(() => _filter = _StockFilter.silaiPending),
            ),
            SummaryCard(
              title: 'EMB Pending',
              value: '$totalEmbPend pcs',
              subtitle: '$embPendCount SKUs • Issued: $totalEmbIssued',
              accentColor: AppColors.info,
              tintBackground: AppColors.infoBg,
              icon: Icons.auto_awesome_outlined,
              selected: _filter == _StockFilter.embPending,
              onTap: () => setState(() => _filter = _StockFilter.embPending),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          AppEmptyState(
            icon: Icons.check_circle_outline,
            title: _rows.isEmpty ? 'No SKUs Added Yet' : 'All Clear!',
            message: _rows.isEmpty
                ? 'Tap "Add SKU" to create your first item.'
                : 'No SKUs match this alert filter right now.',
          )
        else
          AppDataTable(
            minWidth: 980,
            columnSpacing: 14,
            horizontalMargin: 12,
            columns: const [
              'SKU',
              'Opening\nStock',
              'Fresh\nInward',
              'Return\nInward',
              'Outward\nSale',
              'Office\nInventory',
              'Last 30\nDays Sale',
              'Avg Sale\n/ Day',
              'Stock\nAge',
              'Lead\nDays',
              'Silai\nPending',
              'EMB\nPending',
              'Production\nReq.',
              'Valuation\n2026',
              'Actions',
            ],
            rows: visible.map((r) {
              return [
                Text(
                  r.sku.skuCode,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5),
                ),
                Text('${r.sku.openingStock}'),
                Text('${r.freshInward}'),
                Text('${r.returnInward}'),
                Text('${r.currentMonthOutward}'),
                _stockCell(r.officeInventory),
                Text('${r.last30DaysSale}'),
                Text(r.avgSalePerDay.toStringAsFixed(1)),
                _ageCell(r.stockAgeDays, r.avgSalePerDay),
                Text('${r.leadDays}d'),
                _pendingCell(r.silaiPending),
                _pendingCell(r.embPending),
                _pReqCell(r.productionRequirement),
                Text(_compactInr(r.valuation2026Paise)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'SKU Ledger',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        Icons.menu_book_outlined,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF93C5FD)
                            : AppColors.slateSecondary,
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => SkuLedgerScreen(summary: r)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit SKU',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Theme.of(context).colorScheme.primary,
                      ),
                      onPressed: () => _openSkuDialog(r),
                    ),
                  ],
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}
