import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

enum _SilaiFilter { all, pendingOnly, done }

/// Clean Silai Program screen with UNLIMITED lot receipts, shortage remarks
/// (column O from Excel screenshots), KPI cards & quick status filters.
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
  final _notesCtrl = TextEditingController();
  String _priority = 'Medium';
  _SilaiFilter _filter = _SilaiFilter.all;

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
    _notesCtrl.dispose();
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
      notes: _notesCtrl.text.trim(),
    );
    _proNoCtrl.clear();
    _qtyCtrl.clear();
    _notesCtrl.clear();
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

    final totalGiven = _items.fold<int>(0, (s, i) => s + i.program.qty);
    final totalRecv = _items.fold<int>(0, (s, i) => s + i.totalReceived);
    final totalPend = _items.fold<int>(0, (s, i) => s + i.pendingQty);
    final pendCount = _items.where((i) => i.pendingQty > 0).length;

    final visible = switch (_filter) {
      _SilaiFilter.all => _items,
      _SilaiFilter.pendingOnly => _items.where((i) => i.pendingQty > 0).toList(),
      _SilaiFilter.done => _items.where((i) => i.pendingQty <= 0).toList(),
    };

    return AppPageContainer(
      title: 'Silai Program',
      subtitle: 'Unlimited lot receipts • Shortage & damage notes preserved',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Total Given Qty',
              value: '$totalGiven',
              subtitle: '${_items.length} programs',
              accentColor: AppColors.navyPrimary,
              icon: Icons.content_cut_outlined,
              onTap: () => setState(() => _filter = _SilaiFilter.all),
            ),
            SummaryCard(
              title: 'Total Received',
              value: '$totalRecv',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.check_circle_outline,
              onTap: () => setState(() => _filter = _SilaiFilter.done),
            ),
            SummaryCard(
              title: 'Pending Qty',
              value: '$totalPend',
              subtitle: '$pendCount open programs',
              accentColor: totalPend > 0 ? AppColors.warning : AppColors.profit,
              tintBackground: totalPend > 0 ? AppColors.warningBg : AppColors.profitBg,
              icon: Icons.pending_actions_outlined,
              onTap: () => setState(() => _filter = _SilaiFilter.pendingOnly),
            ),
            SummaryCard(
              title: 'Completion %',
              value: totalGiven <= 0
                  ? '0%'
                  : '${((totalRecv / totalGiven) * 100).clamp(0, 100).toStringAsFixed(1)}%',
              accentColor: AppColors.info,
              tintBackground: AppColors.infoBg,
              icon: Icons.pie_chart_outline,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionCard(
          title: 'New Silai Program',
          icon: Icons.add_circle_outline,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 4,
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
                  AppTextField(controller: _skuCtrl, label: 'SKU Code', hint: 'e.g. 211-M'),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _qtyCtrl, label: 'Given Qty', keyboardType: TextInputType.number),
                  AppTextField(controller: _timelineCtrl, label: 'Timeline (Days)', keyboardType: TextInputType.number),
                  AppTextField(controller: _notesCtrl, label: 'Notes / Short Remark', hint: 'e.g. 1 pis fabric ochu'),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              AppPrimaryButton(label: 'Add Silai Program', icon: Icons.add, onPressed: _saveProgram),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _filterBtn('All (${_items.length})', _SilaiFilter.all),
            _filterBtn('Pending ($pendCount)', _SilaiFilter.pendingOnly),
            _filterBtn('Completed (${_items.length - pendCount})', _SilaiFilter.done),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          const AppEmptyState(
            icon: Icons.content_cut_outlined,
            title: 'No Matching Silai Programs',
            message: 'Adjust filter or add a new Silai program above.',
          )
        else
          AppDataTable(
            minWidth: 940,
            columnSpacing: 16,
            horizontalMargin: 14,
            columns: const [
              'PRO\nDate',
              'PRO\nNo.',
              'Party\nName',
              'Priority',
              'SKU',
              'Given\nQty',
              'Received\n(Lots)',
              'Pending\nQty',
              'Notes /\nRemark',
              'Add\nLot',
            ],
            rows: visible.map((s) {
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
                Text('${s.totalReceived} (${s.lots.length})'),
                AppStatusBadge(
                  label: '${s.pendingQty}',
                  tone: s.pendingQty <= 0 ? AppStatusTone.success : AppStatusTone.warning,
                ),
                Text((p.notes?.isNotEmpty ?? false) ? p.notes! : '—'),
                AppSecondaryButton(label: '+ Lot', onPressed: () => _addLotDialog(s)),
              ];
            }).toList(),
          ),
      ],
    );
  }

  Widget _filterBtn(String label, _SilaiFilter target) {
    return _filter == target
        ? AppPrimaryButton(label: label, onPressed: () => setState(() => _filter = target))
        : AppSecondaryButton(label: label, onPressed: () => setState(() => _filter = target));
  }
}
