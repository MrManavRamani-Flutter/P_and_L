import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../services/export/pdf_challan_service.dart';
import '../../services/production/checking_press_service.dart';
import '../widgets/widgets.dart';

/// Modular **Checking & IN PRESS** Pipeline Tab embedded in Production Manager.
class CheckingPressTab extends StatefulWidget {
  const CheckingPressTab({super.key});

  @override
  State<CheckingPressTab> createState() => _CheckingPressTabState();
}

class _CheckingPressTabState extends State<CheckingPressTab> {
  final _svc = CheckingPressService.instance;
  List<CheckingPressItem> _items = [];
  bool _loading = true;
  String _search = '';
  String _stageFilter = 'All'; // All | CHECKING | PRESS
  String _statusFilter = 'All'; // All | PENDING | DONE

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _svc.listAll();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _openFormDialog({CheckingPressItem? existing}) async {
    String stage = existing?.stage ?? 'CHECKING';
    final chCtrl = TextEditingController(text: existing?.challanNo ?? '');
    final partyCtrl = TextEditingController(text: existing?.partyName ?? '');
    final skuCtrl = TextEditingController(text: existing?.skuCode ?? '');
    final qtyCtrl = TextEditingController(text: '${existing?.totalQty ?? 50}');
    final recvCtrl = TextEditingController(text: '${existing?.receivedQty ?? 0}');
    final dateCtrl = TextEditingController(
      text: existing?.issueDate ?? AppDateUtils.toIsoDate(DateTime.now()),
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String? err;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(existing == null ? 'Add Checking / Press Entry' : 'Edit ${existing.skuCode}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppDropdownField<String>(
                      label: 'Stage',
                      value: stage,
                      items: const [
                        DropdownMenuItem(value: 'CHECKING', child: Text('Checking')),
                        DropdownMenuItem(value: 'PRESS', child: Text('IN PRESS')),
                      ],
                      onChanged: (v) => setD(() => stage = v ?? 'CHECKING'),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: AppTextField(label: 'Challan No. *', controller: chCtrl)),
                      const SizedBox(width: 8),
                      Expanded(child: AppTextField(label: 'Date (YYYY-MM-DD)', controller: dateCtrl)),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(label: 'SKU Code *', controller: skuCtrl),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Party / Karigar Name *', controller: partyCtrl),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Total Pcs *',
                          controller: qtyCtrl,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppTextField(
                          label: 'Received Pcs',
                          controller: recvCtrl,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Notes / Remark', controller: notesCtrl),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (skuCtrl.text.trim().isEmpty || partyCtrl.text.trim().isEmpty) {
                    setD(() => err = 'SKU aur Party Name required hai.');
                    return;
                  }
                  if ((int.tryParse(qtyCtrl.text.trim()) ?? 0) <= 0) {
                    setD(() => err = 'Total Pcs 0 se zyada hona chahiye.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: Text(existing == null ? 'Save' : 'Update'),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final totalQty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
      final recvQty = int.tryParse(recvCtrl.text.trim()) ?? 0;
      if (existing == null) {
        await _svc.addItem(
          stage: stage,
          issueDate: dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
          challanNo: chCtrl.text.trim().isEmpty ? 'CH' : chCtrl.text.trim(),
          partyName: partyCtrl.text.trim(),
          skuCode: skuCtrl.text.trim(),
          totalQty: totalQty,
          receivedQty: recvQty,
          notes: notesCtrl.text.trim(),
        );
      } else {
        await _svc.updateItem(CheckingPressItem(
          itemUuid: existing.itemUuid,
          stage: stage,
          issueDate: dateCtrl.text.trim(),
          challanNo: chCtrl.text.trim(),
          partyName: partyCtrl.text.trim(),
          skuCode: skuCtrl.text.trim(),
          totalQty: totalQty,
          receivedQty: recvQty,
          status: (totalQty - recvQty) <= 0 ? 'DONE' : 'PENDING',
          notes: notesCtrl.text.trim(),
          deviceId: existing.deviceId,
          createdAt: existing.createdAt,
          updatedAt: existing.updatedAt,
        ));
      }
      await _load();
    } finally {
      chCtrl.dispose();
      partyCtrl.dispose();
      skuCtrl.dispose();
      qtyCtrl.dispose();
      recvCtrl.dispose();
      dateCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  Future<void> _moveToPress(CheckingPressItem item) async {
    final ctrl = TextEditingController(text: '${item.pendingQty}');
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Move to IN PRESS — ${item.skuCode}'),
          content: SizedBox(
            width: 340,
            child: AppTextField(
              label: 'Qty Checked & Moving to Press (Pend: ${item.pendingQty})',
              controller: ctrl,
              keyboardType: TextInputType.number,
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Move to Press')),
          ],
        ),
      );
      if (ok != true) return;
      final q = int.tryParse(ctrl.text.trim()) ?? 0;
      if (q <= 0) return;
      await _svc.moveCheckingToPress(item, q);
      await _load();
      if (mounted) AppSnackbar.success(context, 'Moved $q pcs to IN PRESS!');
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _exportPdf(CheckingPressItem item) async {
    try {
      final saved = await PdfChallanService.instance.generateAndSaveChallan(
        stageTitle: '${item.stage} CHALLAN',
        challanNo: item.challanNo,
        partyName: item.partyName,
        issueDate: item.issueDate,
        notes: item.notes,
        context: context,
        items: [
          ChallanPdfItem(
            sku: item.skuCode,
            detail: item.stage,
            givenQty: item.totalQty,
            receivedQty: item.receivedQty,
            pendingQty: item.pendingQty,
          ),
        ],
      );
      if (saved != null && mounted) AppSnackbar.success(context, 'Saved PDF: $saved');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'PDF export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final chkPend = _items.where((i) => i.stage == 'CHECKING').fold<int>(0, (s, i) => s + i.pendingQty);
    final pressPend = _items.where((i) => i.stage == 'PRESS').fold<int>(0, (s, i) => s + i.pendingQty);
    final doneTotal = _items.fold<int>(0, (s, i) => s + i.receivedQty);

    final filtered = _items.where((i) {
      if (_stageFilter != 'All' && i.stage != _stageFilter) return false;
      if (_statusFilter != 'All' && i.status != _statusFilter) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.toLowerCase();
        if (!'${i.skuCode} ${i.partyName} ${i.challanNo} ${i.notes}'.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return AppPageContainer(
      title: 'Checking & IN PRESS Pipeline',
      subtitle: 'Track pieces in Checking, move checked pieces to Press, & print PDF Challans',
      actions: [
        AppPrimaryButton(
          label: 'Add Checking / Press',
          icon: Icons.add,
          onPressed: () => _openFormDialog(),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 3,
          children: [
            SummaryCard(
              title: 'In Checking (Pending)',
              value: '$chkPend pcs',
              subtitle: '${_items.where((i) => i.stage == 'CHECKING' && i.pendingQty > 0).length} open batches',
              accentColor: AppColors.warning,
              icon: Icons.fact_check_outlined,
            ),
            SummaryCard(
              title: 'In Press (Pending)',
              value: '$pressPend pcs',
              subtitle: '${_items.where((i) => i.stage == 'PRESS' && i.pendingQty > 0).length} open batches',
              accentColor: AppColors.info,
              icon: Icons.iron_outlined,
            ),
            SummaryCard(
              title: 'Total Completed',
              value: '$doneTotal pcs',
              subtitle: '${_items.length} total records',
              accentColor: AppColors.profit,
              icon: Icons.check_circle_outline,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: AppTextField(
                label: 'Search SKU / Party / Challan',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            ...['All', 'CHECKING', 'PRESS'].map((st) => ChoiceChip(
                  label: Text(st == 'All' ? 'All Stages' : st),
                  selected: _stageFilter == st,
                  onSelected: (_) => setState(() => _stageFilter = st),
                )),
            ...['All', 'PENDING', 'DONE'].map((st) => ChoiceChip(
                  label: Text(st == 'All' ? 'All Status' : st),
                  selected: _statusFilter == st,
                  onSelected: (_) => setState(() => _statusFilter = st),
                )),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.fact_check_outlined,
            title: 'No Checking / Press Entries',
            message: 'Import Excel (Checking / IN PRESS sheets) or tap "Add Checking / Press".',
          )
        else
          AppDataTable(
            columns: const ['Stage', 'Date', 'Ch #', 'SKU', 'Party', 'Total', 'Recd', 'Pend', 'Status', 'Actions'],
            rows: filtered.map((i) {
              return [
                AppStatusBadge(
                  label: i.stage,
                  tone: i.stage == 'CHECKING' ? AppStatusTone.warning : AppStatusTone.info,
                ),
                Text(i.issueDate),
                Text('#${i.challanNo}'),
                Text(i.skuCode, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(i.partyName),
                Text('${i.totalQty}'),
                Text('${i.receivedQty}'),
                AppStatusBadge(
                  label: '${i.pendingQty}',
                  tone: i.pendingQty > 0 ? AppStatusTone.warning : AppStatusTone.success,
                ),
                AppStatusBadge(
                  label: i.status,
                  tone: i.status == 'DONE' ? AppStatusTone.success : AppStatusTone.info,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (i.stage == 'CHECKING' && i.pendingQty > 0)
                      AppSecondaryButton(
                        label: '→ Press',
                        onPressed: () => _moveToPress(i),
                      ),
                    IconButton(
                      tooltip: 'Print / Save PDF Challan',
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      onPressed: () => _exportPdf(i),
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _openFormDialog(existing: i),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                      onPressed: () async {
                        await _svc.softDelete(i);
                        await _load();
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

