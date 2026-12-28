import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

/// Simple Silai Program screen with UNLIMITED lot receipts (replaces `silai program`).
class SilaiScreen extends StatefulWidget {
  const SilaiScreen({super.key});

  @override
  State<SilaiScreen> createState() => _SilaiScreenState();
}

class _SilaiScreenState extends State<SilaiScreen> {
  final _repo = StockRepository();
  final _proNoCtrl = TextEditingController();
  final _partyCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _timelineCtrl = TextEditingController(text: '7');
  String _priority = 'Medium';

  List<SilaiProgramSummary> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _proNoCtrl.dispose();
    _partyCtrl.dispose();
    _skuCtrl.dispose();
    _qtyCtrl.dispose();
    _timelineCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await _repo.getSilaiSummaries();
    if (!mounted) return;
    setState(() {
      _items = rows;
      _loading = false;
    });
  }

  Future<void> _saveProgram() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (_skuCtrl.text.trim().isEmpty || _partyCtrl.text.trim().isEmpty || qty == null || qty <= 0) {
      AppSnackbar.warning(context, 'Enter Party, SKU, and valid Qty.');
      return;
    }
    await _repo.addSilaiProgram(
      proDate: DateTime.now(),
      proNo: _proNoCtrl.text.trim().isEmpty ? 'AUTO' : _proNoCtrl.text.trim(),
      partyName: _partyCtrl.text.trim(),
      priority: _priority,
      timelineDays: int.tryParse(_timelineCtrl.text.trim()) ?? 7,
      skuCode: _skuCtrl.text.trim(),
      qty: qty,
    );
    _proNoCtrl.clear();
    _qtyCtrl.clear();
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'Silai program added!');
  }

  Future<void> _addLotDialog(SilaiProgramSummary summary) async {
    final lotCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Lot — ${summary.program.skuCode}'),
        content: AppTextField(
          controller: lotCtrl,
          label: 'Received Qty (Pending: ${summary.pendingQty})',
          keyboardType: TextInputType.number,
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Add Lot', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    final qty = int.tryParse(lotCtrl.text.trim()) ?? 0;
    lotCtrl.dispose();
    if (ok == true && qty > 0) {
      await _repo.addSilaiLot(silaiUuid: summary.program.silaiUuid, receivedQty: qty);
      await _load();
      if (mounted) AppSnackbar.success(context, 'Lot received ($qty pcs)! Pending auto-updated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return AppPageContainer(
      title: 'Silai Program (Unlimited Lots)',
      subtitle: 'Pending Qty = Given Qty − SUM(all received lots)',
      onRefresh: _load,
      children: [
        AppSectionCard(
          title: 'New Silai Program',
          icon: Icons.content_cut_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 200,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _proNoCtrl, label: 'PRO No.', hint: 'e.g. 2224'),
                  AppTextField(controller: _partyCtrl, label: 'Party Name', hint: 'e.g. Radhe Creation'),
                  AppDropdownField<String>(
                    label: 'Priority',
                    value: _priority,
                    items: const [
                      DropdownMenuItem(value: 'Low', child: Text('Low')),
                      DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                      DropdownMenuItem(value: 'High', child: Text('High')),
                      DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                    ],
                    onChanged: (v) => setState(() => _priority = v ?? 'Medium'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ResponsiveGrid(
                minItemWidth: 200,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _skuCtrl, label: 'SKU Code', hint: 'e.g. 211-M'),
                  AppTextField(controller: _qtyCtrl, label: 'Given Qty', keyboardType: TextInputType.number),
                  AppTextField(controller: _timelineCtrl, label: 'Timeline (Days)', keyboardType: TextInputType.number),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              AppPrimaryButton(label: 'Add Silai Program', icon: Icons.add, onPressed: _saveProgram),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_items.isEmpty)
          const AppEmptyState(
            icon: Icons.content_cut_outlined,
            title: 'No Silai Programs Yet',
            message: 'Add a program above and track unlimited received lots effortlessly.',
          )
        else
          AppDataTable(
            columns: const ['Date', 'PRO', 'Party', 'Priority', 'SKU', 'Given', 'Lots Recv.', 'Pending', 'Add Lot'],
            rows: _items.map((s) {
              final p = s.program;
              return [
                Text(p.proDate),
                Text(p.proNo),
                Text(p.partyName),
                AppStatusBadge(
                  label: p.priority,
                  tone: p.priority == 'Urgent' ? AppStatusTone.danger : AppStatusTone.info,
                ),
                Text(p.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${p.qty}'),
                Text('${s.totalReceived} (${s.lots.length} lots)'),
                AppStatusBadge(
                  label: '${s.pendingQty}',
                  tone: s.pendingQty <= 0 ? AppStatusTone.success : AppStatusTone.warning,
                ),
                AppSecondaryButton(
                  label: '+ Lot',
                  onPressed: () => _addLotDialog(s),
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}

