import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

/// Simple unified screen for:
/// - Fresh Inward (`Fresh Inward` sheet)
/// - Return Inward (`Return Inward` sheet)
/// - Daily Portal Sales across all 12 channels (`DAILY PORTAL SALES` sheet)
class InwardSalesScreen extends StatefulWidget {
  const InwardSalesScreen({super.key});

  @override
  State<InwardSalesScreen> createState() => _InwardSalesScreenState();
}

class _InwardSalesScreenState extends State<InwardSalesScreen> {
  final _repo = StockRepository();
  final _skuCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _mode = 'portal_sale'; // 'fresh_inward' | 'return_inward' | 'portal_sale'
  String _channel = InventoryFormulas.salesChannels.first;
  List<StockMovement> _movements = [];
  List<PortalSale> _sales = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _skuCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final movs = await _repo.getRecentMovements();
    final sales = await _repo.getRecentSales();
    if (!mounted) return;
    setState(() {
      _movements = movs;
      _sales = sales;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final sku = _skuCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (sku.isEmpty || qty == null || qty <= 0) {
      AppSnackbar.warning(context, 'Enter valid SKU code and quantity (> 0).');
      return;
    }
    if (_mode == 'portal_sale') {
      await _repo.addPortalSale(
        date: DateTime.now(),
        skuCode: sku,
        channel: _channel,
        qty: qty,
      );
    } else {
      await _repo.addStockMovement(
        date: DateTime.now(),
        skuCode: sku,
        movementType: _mode,
        qty: qty,
        notes: _notesCtrl.text.trim(),
      );
    }
    _qtyCtrl.clear();
    _notesCtrl.clear();
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'Saved! Stock Master auto-updated.');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return AppPageContainer(
      title: 'Inward & Daily Sales',
      subtitle: 'Enter Fresh Inward, Return Inward, or 12-Channel Portal Sales easily',
      onRefresh: _load,
      children: [
        AppSectionCard(
          title: 'Quick Entry',
          icon: Icons.bolt_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 220,
                maxColumns: 3,
                children: [
                  AppDropdownField<String>(
                    label: 'Entry Type',
                    value: _mode,
                    items: const [
                      DropdownMenuItem(value: 'portal_sale', child: Text('Daily Portal Sale')),
                      DropdownMenuItem(value: 'fresh_inward', child: Text('Fresh Inward')),
                      DropdownMenuItem(value: 'return_inward', child: Text('Return Inward')),
                    ],
                    onChanged: (v) => setState(() => _mode = v ?? 'portal_sale'),
                  ),
                  AppTextField(
                    controller: _skuCtrl,
                    label: 'SKU Code',
                    hint: 'e.g. OM-102-M',
                    prefixIcon: Icons.qr_code_2_outlined,
                  ),
                  AppTextField(
                    controller: _qtyCtrl,
                    label: 'Quantity',
                    hint: 'e.g. 15',
                    prefixIcon: Icons.numbers,
                    keyboardType: TextInputType.number,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (_mode == 'portal_sale')
                AppDropdownField<String>(
                  label: 'Sales Channel (12 Portals)',
                  value: _channel,
                  items: InventoryFormulas.salesChannels
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setState(() => _channel = v ?? _channel),
                )
              else
                AppTextField(
                  controller: _notesCtrl,
                  label: 'Notes (Optional)',
                  hint: 'Party / challan reference',
                ),
              const SizedBox(height: AppSpacing.md),
              AppPrimaryButton(
                label: 'Save Entry',
                icon: Icons.save_outlined,
                onPressed: _save,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_mode == 'portal_sale')
          AppSectionCard(
            title: 'Recent Portal Sales (${_sales.length})',
            icon: Icons.shopping_bag_outlined,
            child: _sales.isEmpty
                ? const AppEmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'No Sales Recorded',
                    message: 'Add daily portal sales above.',
                  )
                : AppDataTable(
                    columnSpacing: 18,
                    horizontalMargin: 14,
                    columns: const ['Sale\nDate', 'SKU', 'Sales\nChannel', 'Quantity'],
                    rows: _sales
                        .map((s) => [
                              Text(s.saleDate),
                              Text(s.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                              AppStatusBadge(label: s.channel, tone: AppStatusTone.info),
                              Text('${s.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            ])
                        .toList(),
                  ),
          )
        else
          AppSectionCard(
            title: 'Recent Inward Entries (${_movements.length})',
            icon: Icons.move_to_inbox_outlined,
            child: _movements.isEmpty
                ? const AppEmptyState(
                    icon: Icons.move_to_inbox_outlined,
                    title: 'No Inward Entries',
                    message: 'Add Fresh Inward or Return Inward entries above.',
                  )
                : AppDataTable(
                    columnSpacing: 18,
                    horizontalMargin: 14,
                    columns: const ['Movement\nDate', 'Movement\nType', 'SKU', 'Quantity', 'Notes'],
                    rows: _movements
                        .map((m) => [
                              Text(m.movementDate),
                              AppStatusBadge(
                                label: m.movementType == 'fresh_inward' ? 'FRESH' : 'RETURN',
                                tone: m.movementType == 'fresh_inward'
                                    ? AppStatusTone.success
                                    : AppStatusTone.warning,
                              ),
                              Text(m.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${m.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text((m.notes?.isNotEmpty ?? false) ? m.notes! : '—'),
                            ])
                        .toList(),
                  ),
          ),
      ],
    );
  }
}

