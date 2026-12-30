import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/pdf_challan_service.dart';
import '../widgets/widgets.dart';

enum _SilaiFilter { all, pendingOnly, done, repairing }

/// Clean Silai Program screen featuring:
/// - **Lot History with exact Date & Time** (every add/edit timestamp tracked!)
/// - **Edit & Delete individual lots**
/// - **Repairing Qty column** (click pill to update repairing items anytime)
/// - Unlimited lot receipts, shortage remarks, over-receive warning & filters.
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
  final _repairCtrl = TextEditingController(text: '0');
  final _timelineCtrl = TextEditingController(text: '7');
  final _notesCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  String _priority = 'Medium';
  String _priorityFilter = 'All';
  _SilaiFilter _filter = _SilaiFilter.all;

  List<SilaiProgramSummary> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _dateCtrl.text = AppDateUtils.toIsoDate(_selectedDate);
    _load();
  }

  @override
  void dispose() {
    _proNoCtrl.dispose();
    _partyCtrl.dispose();
    _skuCtrl.dispose();
    _qtyCtrl.dispose();
    _repairCtrl.dispose();
    _timelineCtrl.dispose();
    _notesCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  String _formatDateTime(String isoUtc) {
    final dt = DateTime.tryParse(isoUtc)?.toLocal();
    if (dt == null) return isoUtc;
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  String _shortDate(String isoDate) {
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return isoDate;
    return DateFormat('dd MMM').format(dt);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
        _dateCtrl.text = AppDateUtils.toIsoDate(picked);
      });
    }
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
    final rep = int.tryParse(_repairCtrl.text.trim()) ?? 0;
    if (_skuCtrl.text.trim().isEmpty || _partyCtrl.text.trim().isEmpty || qty == null || qty <= 0) {
      AppSnackbar.warning(context, 'Enter Party, SKU, and valid Qty.');
      return;
    }
    await _repo.addSilaiProgram(
      proDate: _selectedDate,
      proNo: _proNoCtrl.text.trim().isEmpty ? 'AUTO' : _proNoCtrl.text.trim(),
      partyName: _partyCtrl.text.trim(),
      priority: _priority,
      timelineDays: int.tryParse(_timelineCtrl.text.trim()) ?? 7,
      skuCode: _skuCtrl.text.trim(),
      qty: qty,
      repairingQty: rep < 0 ? 0 : rep,
      notes: _notesCtrl.text.trim(),
    );
    _proNoCtrl.clear();
    _qtyCtrl.clear();
    _repairCtrl.text = '0';
    _notesCtrl.clear();
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'Silai program added!');
  }

  Future<void> _addLotDialog(SilaiProgramSummary summary) async {
    final lotCtrl = TextEditingController();
    DateTime lotDate = DateTime.now();
    final dateCtrl = TextEditingController(text: AppDateUtils.toIsoDate(lotDate));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Lot — ${summary.program.skuCode}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(
              controller: lotCtrl,
              label: 'Received Qty (Pending: ${summary.pendingQty})',
              keyboardType: TextInputType.number,
              autofocus: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: dateCtrl,
              label: 'Lot Date (Time auto-saved)',
              readOnly: true,
              prefixIcon: Icons.calendar_today_outlined,
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: lotDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(DateTime.now().year + 2),
                );
                if (picked != null) {
                  lotDate = picked;
                  dateCtrl.text = AppDateUtils.toIsoDate(picked);
                }
              },
            ),
          ],
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Add Lot', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    final qty = int.tryParse(lotCtrl.text.trim()) ?? 0;
    lotCtrl.dispose();
    dateCtrl.dispose();

    if (ok == true && qty > 0) {
      if (qty > summary.pendingQty) {
        if (!mounted) return;
        final allow = await AppConfirmDialog.show(
          context,
          title: 'Over-Receive Warning',
          message: 'Entered qty ($qty) is more than pending qty (${summary.pendingQty}). Save anyway?',
          confirmLabel: 'Save Anyway',
        );
        if (!allow) return;
      }
      await _repo.addSilaiLot(
        silaiUuid: summary.program.silaiUuid,
        receivedQty: qty,
        date: lotDate,
      );
      await _load();
      if (mounted) {
        AppSnackbar.success(
          context,
          'Lot received ($qty pcs on ${AppDateUtils.toIsoDate(lotDate)})!',
        );
      }
    }
  }

  /// Shows complete Lot History with exact Date & Time of every add/edit,
  /// plus inline Edit & Delete buttons for every lot!
  Future<void> _showLotHistoryDialog(SilaiProgramSummary summary) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Lot History — ${summary.program.skuCode} (${summary.lots.length} Lots)'),
        content: SizedBox(
          width: 540,
          child: summary.lots.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Abhi koi lot receive nahi hua hai. "+ Lot" button se add karein.'),
                )
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: summary.lots.map((lot) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          border: Border.all(color: Theme.of(ctx).dividerColor),
                          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                        ),
                        child: Row(
                          children: [
                            AppStatusBadge(
                              label: 'LOT ${lot.lotNo}',
                              tone: AppStatusTone.info,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${lot.receivedQty} pcs  •  Date: ${lot.receivedDate}',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Updated: ${_formatDateTime(lot.updatedAt)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Theme.of(ctx).textTheme.bodySmall?.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AppRowActions(
                              onEdit: () async {
                                Navigator.of(ctx).pop();
                                await _editLotDialog(lot);
                              },
                              onDelete: () async {
                                Navigator.of(ctx).pop();
                                final confirm = await AppConfirmDialog.show(
                                  context,
                                  title: 'Delete LOT ${lot.lotNo}?',
                                  message: 'Remove ${lot.receivedQty} pcs received on ${lot.receivedDate}?',
                                  confirmLabel: 'Delete Lot',
                                  destructive: true,
                                );
                                if (!confirm) return;
                                await _repo.deleteSilaiLot(lot.lotUuid);
                                await _load();
                                if (mounted) AppSnackbar.warning(context, 'LOT ${lot.lotNo} removed.');
                              },
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
        ),
        actions: [
          AppSecondaryButton(
            label: 'Add New Lot',
            icon: Icons.add,
            onPressed: () {
              Navigator.of(ctx).pop();
              _addLotDialog(summary);
            },
          ),
          AppPrimaryButton(
            label: 'Close',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _editLotDialog(SilaiLot lot) async {
    final qtyCtrl = TextEditingController(text: lot.receivedQty.toString());
    DateTime lotDate = DateTime.tryParse(lot.receivedDate) ?? DateTime.now();
    final dateCtrl = TextEditingController(text: AppDateUtils.toIsoDate(lotDate));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit LOT ${lot.lotNo}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(controller: qtyCtrl, label: 'Received Qty', keyboardType: TextInputType.number),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: dateCtrl,
              label: 'Lot Date (Edit time auto-updates)',
              readOnly: true,
              prefixIcon: Icons.calendar_today_outlined,
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: lotDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(DateTime.now().year + 2),
                );
                if (picked != null) {
                  lotDate = picked;
                  dateCtrl.text = AppDateUtils.toIsoDate(picked);
                }
              },
            ),
          ],
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Update Lot', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );

    final qty = int.tryParse(qtyCtrl.text.trim()) ?? lot.receivedQty;
    qtyCtrl.dispose();
    dateCtrl.dispose();
    if (ok == true && qty >= 0) {
      await _repo.updateSilaiLot(
        lotUuid: lot.lotUuid,
        receivedQty: qty,
        receivedDate: lotDate,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'LOT ${lot.lotNo} updated with new timestamp!');
    }
  }

  Future<void> _updateRepairingDialog(SilaiProgramSummary s) async {
    final p = s.program;
    final ctrl = TextEditingController(text: p.repairingQty.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Repairing Qty — ${p.skuCode}'),
        content: AppTextField(
          controller: ctrl,
          label: 'Items Sent for Repairing (Given: ${p.qty})',
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Save Repairing', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    final qty = int.tryParse(ctrl.text.trim()) ?? p.repairingQty;
    ctrl.dispose();
    if (ok == true && qty >= 0) {
      await _repo.updateSilaiRepairingQty(silaiUuid: p.silaiUuid, repairingQty: qty);
      await _load();
      if (mounted) AppSnackbar.success(context, 'Repairing qty updated to $qty pcs!');
    }
  }

  Future<void> _editProgram(SilaiProgramSummary s) async {
    final p = s.program;
    final partyCtrl = TextEditingController(text: p.partyName);
    final qtyCtrl = TextEditingController(text: p.qty.toString());
    final repCtrl = TextEditingController(text: p.repairingQty.toString());
    final notesCtrl = TextEditingController(text: p.notes ?? '');
    String prio = p.priority;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Edit Silai — ${p.skuCode}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(controller: partyCtrl, label: 'Party Name'),
                const SizedBox(height: AppSpacing.sm),
                AppDropdownField<String>(
                  label: 'Priority',
                  value: ['Low', 'Medium', 'High', 'Urgent'].contains(prio) ? prio : 'Medium',
                  items: const [
                    DropdownMenuItem(value: 'Low', child: Text('Low')),
                    DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                    DropdownMenuItem(value: 'High', child: Text('High')),
                    DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                  ],
                  onChanged: (v) => setLocal(() => prio = v ?? prio),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: qtyCtrl, label: 'Given Qty', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: repCtrl, label: 'Repairing Qty', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: notesCtrl, label: 'Notes / Remark'),
              ],
            ),
          ),
          actions: [
            AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
            AppPrimaryButton(label: 'Save', onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      ),
    );
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? p.qty;
    final rep = int.tryParse(repCtrl.text.trim()) ?? p.repairingQty;
    final party = partyCtrl.text.trim();
    final notes = notesCtrl.text.trim();
    partyCtrl.dispose();
    qtyCtrl.dispose();
    repCtrl.dispose();
    notesCtrl.dispose();
    if (ok == true && qty > 0 && party.isNotEmpty) {
      await _repo.updateSilaiProgram(
        silaiUuid: p.silaiUuid,
        proDate: DateTime.tryParse(p.proDate) ?? DateTime.now(),
        proNo: p.proNo,
        partyName: party,
        priority: prio,
        timelineDays: p.timelineDays,
        skuCode: p.skuCode,
        qty: qty,
        repairingQty: rep < 0 ? 0 : rep,
        notes: notes,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'Silai program updated!');
    }
  }

  Future<void> _deleteProgram(SilaiProgramSummary s) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete Silai Program?',
      message: 'Move ${s.program.skuCode} (${s.program.partyName}) to Recycle Bin?',
      confirmLabel: 'Move to Trash',
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDeleteRecord(
      table: SilaiProgram.tableName,
      idColumn: 'silai_uuid',
      idValue: s.program.silaiUuid,
    );
    await _load();
    if (mounted) AppSnackbar.warning(context, 'Silai program moved to Trash.');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalGiven = _items.fold<int>(0, (s, i) => s + i.program.qty);
    final totalRecv = _items.fold<int>(0, (s, i) => s + i.totalReceived);
    final totalPend = _items.fold<int>(0, (s, i) => s + (i.pendingQty > 0 ? i.pendingQty : 0));
    final totalRepair = _items.fold<int>(0, (s, i) => s + i.program.repairingQty);
    final pendCount = _items.where((i) => i.pendingQty > 0).length;
    final repairCount = _items.where((i) => i.program.repairingQty > 0).length;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visible = _items.where((i) {
      final statusOk = switch (_filter) {
        _SilaiFilter.all => true,
        _SilaiFilter.pendingOnly => i.pendingQty > 0,
        _SilaiFilter.done => i.pendingQty <= 0,
        _SilaiFilter.repairing => i.program.repairingQty > 0,
      };
      if (!statusOk) return false;
      if (_priorityFilter != 'All' &&
          i.program.priority.toUpperCase() != _priorityFilter.toUpperCase()) {
        return false;
      }
      return true;
    }).toList();

    return AppPageContainer(
      title: 'Silai Program',
      subtitle: 'Tap Received cell to see exact Lot Dates & Times • Click Repairing pill to update',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        ResponsiveGrid(
          minItemWidth: 195,
          maxColumns: 5,
          children: [
            SummaryCard(
              title: 'Total Given Qty',
              value: '$totalGiven pcs',
              subtitle: '${_items.length} programs',
              accentColor: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
              icon: Icons.content_cut_outlined,
              selected: _filter == _SilaiFilter.all,
              onTap: () => setState(() => _filter = _SilaiFilter.all),
            ),
            SummaryCard(
              title: 'Total Received',
              value: '$totalRecv pcs',
              subtitle: '${_items.length - pendCount} completed',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.check_circle_outline,
              selected: _filter == _SilaiFilter.done,
              onTap: () => setState(() => _filter = _SilaiFilter.done),
            ),
            SummaryCard(
              title: 'Pending Qty',
              value: '$totalPend pcs',
              subtitle: '$pendCount open programs',
              accentColor: totalPend > 0 ? AppColors.warning : AppColors.profit,
              tintBackground: totalPend > 0 ? AppColors.warningBg : AppColors.profitBg,
              icon: Icons.pending_actions_outlined,
              selected: _filter == _SilaiFilter.pendingOnly,
              onTap: () => setState(() => _filter = _SilaiFilter.pendingOnly),
            ),
            SummaryCard(
              title: 'Repairing Qty',
              value: '$totalRepair pcs',
              subtitle: '$repairCount SKUs in repair',
              accentColor: totalRepair > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: totalRepair > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.build_outlined,
              selected: _filter == _SilaiFilter.repairing,
              onTap: () => setState(() => _filter = _SilaiFilter.repairing),
            ),
            SummaryCard(
              title: 'Completion %',
              value: totalGiven <= 0
                  ? '0%'
                  : '${((totalRecv / totalGiven) * 100).clamp(0, 100).toStringAsFixed(1)}%',
              subtitle: 'Received ÷ Given',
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
                minItemWidth: 185,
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
                minItemWidth: 170,
                maxColumns: 4,
                children: [
                  AppTextField(controller: _qtyCtrl, label: 'Given Qty', keyboardType: TextInputType.number),
                  AppTextField(controller: _repairCtrl, label: 'Repairing Qty', keyboardType: TextInputType.number),
                  AppTextField(controller: _timelineCtrl, label: 'Timeline (Days)', keyboardType: TextInputType.number),
                  AppTextField(controller: _notesCtrl, label: 'Notes / Short Remark', hint: 'e.g. 1 pis fabric ochu'),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 200,
                    child: AppTextField(
                      controller: _dateCtrl,
                      label: 'PRO Date',
                      readOnly: true,
                      prefixIcon: Icons.calendar_today_outlined,
                      onTap: _pickDate,
                    ),
                  ),
                  AppPrimaryButton(label: 'Add Silai Program', icon: Icons.add, onPressed: _saveProgram),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          width: 200,
          child: AppDropdownField<String>(
            label: 'Filter Priority',
            value: _priorityFilter,
            items: const [
              DropdownMenuItem(value: 'All', child: Text('All Priorities')),
              DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
              DropdownMenuItem(value: 'High', child: Text('High')),
              DropdownMenuItem(value: 'Medium', child: Text('Medium')),
              DropdownMenuItem(value: 'Low', child: Text('Low')),
            ],
            onChanged: (v) => setState(() => _priorityFilter = v ?? 'All'),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          const AppEmptyState(
            icon: Icons.content_cut_outlined,
            title: 'No Matching Silai Programs',
            message: 'Tap another KPI card, adjust Priority filter, or add a new program.',
          )
        else
          AppDataTable(
            minWidth: 1160,
            columnSpacing: 12,
            horizontalMargin: 12,
            columns: const [
              'PRO\nDate',
              'Given\nDate',
              'Days\nElapsed',
              'PRO\nNo.',
              'Party\nName',
              'Priority',
              'SKU',
              'Given\nQty',
              'Received\n(Lots / Date)',
              'Repairing\nQty',
              'Pending\nQty',
              'Notes /\nRemark',
              'Add\nLot',
              'Actions',
              'Follow\nUp',
            ],
            rows: visible.map((s) {
              final p = s.program;
              final latestLot = s.lots.isNotEmpty ? s.lots.last : null;
              final givenDt = DateTime.tryParse(p.givenDate) ??
                  DateTime.tryParse(p.proDate) ??
                  DateTime.now();
              final daysElapsed = InventoryFormulas.exactDaysElapsed(givenDt);
              final daysTone = s.pendingQty <= 0
                  ? AppStatusTone.success
                  : daysElapsed > p.timelineDays + 7
                      ? AppStatusTone.danger
                      : daysElapsed > p.timelineDays
                          ? AppStatusTone.warning
                          : AppStatusTone.info;
              return [
                Text(p.proDate),
                Text(p.givenDate),
                AppStatusBadge(label: '${daysElapsed}d', tone: daysTone),
                Text(p.proNo),
                Text(p.partyName),
                AppStatusBadge(
                  label: p.priority,
                  tone: p.priority == 'Urgent' ? AppStatusTone.danger : AppStatusTone.info,
                ),
                Text(p.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${p.qty}'),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _showLotHistoryDialog(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${s.totalReceived} (${s.lots.length} lots)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
                          ),
                        ),
                        if (latestLot != null)
                          Text(
                            _shortDate(latestLot.receivedDate),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: Theme.of(context).textTheme.bodySmall?.color,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _updateRepairingDialog(s),
                  child: AppStatusBadge(
                    label: '${p.repairingQty}',
                    tone: p.repairingQty > 0 ? AppStatusTone.danger : AppStatusTone.neutral,
                    icon: p.repairingQty > 0 ? Icons.build_outlined : null,
                  ),
                ),
                AppStatusBadge(
                  label: '${s.pendingQty}',
                  tone: s.pendingQty <= 0 ? AppStatusTone.success : AppStatusTone.warning,
                ),
                Text((p.notes?.isNotEmpty ?? false) ? p.notes! : '—'),
                AppSecondaryButton(label: '+ Lot', onPressed: () => _addLotDialog(s)),
                AppRowActions(
                  onEdit: () => _editProgram(s),
                  onDelete: () => _deleteProgram(s),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Print / Save PDF Challan',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      onPressed: () async {
                        final saved = await PdfChallanService.instance.generateAndSaveChallan(
                          stageTitle: 'SILAI PROGRAM CHALLAN',
                          challanNo: 'PRO-${p.proNo}',
                          partyName: p.partyName,
                          issueDate: p.givenDate,
                          notes: p.notes ?? '',
                          context: context,
                          items: [
                            ChallanPdfItem(
                              sku: p.skuCode,
                              detail: 'Priority: ${p.priority} • Timeline: ${p.timelineDays}d',
                              givenQty: p.qty,
                              receivedQty: s.totalReceived,
                              pendingQty: s.pendingQty > 0 ? s.pendingQty : 0,
                            ),
                          ],
                        );
                        if (saved != null && mounted) {
                          AppSnackbar.success(context, 'Saved PDF: $saved');
                        }
                      },
                    ),
                    IconButton(
                      tooltip: s.pendingQty > 0
                          ? 'Copy WhatsApp Follow-Up Reminder'
                          : 'Copy Completed Status',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.chat_outlined,
                        size: 18,
                        color: s.pendingQty > 0
                            ? AppColors.profit
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () {
                        final msg = s.pendingQty > 0
                            ? 'Namaste ${p.partyName}, PRO-${p.proNo} (${p.skuCode}) ke ${s.pendingQty} pcs Silai pending hain (Given: ${p.givenDate}, Received: ${s.totalReceived}/${p.qty}). Kripya update share karein.'
                            : 'Namaste ${p.partyName}, PRO-${p.proNo} (${p.skuCode}) complete received (${s.totalReceived}/${p.qty} pcs). Thank you!';
                        Clipboard.setData(ClipboardData(text: msg));
                        AppSnackbar.success(context, 'WhatsApp reminder copied for ${p.partyName}!');
                      },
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
