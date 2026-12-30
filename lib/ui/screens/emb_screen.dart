import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/pdf_challan_service.dart';
import '../widgets/widgets.dart';

enum _EmbFilter { all, pendingOnly, done }

/// Clean Embroidery Job-Work screen (replaces `emb` sheet) with KPI summary,
/// exact calendar days (fixes Excel DAYS360), and quick status filters.
class EmbScreen extends StatefulWidget {
  const EmbScreen({super.key});

  @override
  State<EmbScreen> createState() => _EmbScreenState();
}

class _EmbScreenState extends State<EmbScreen> {
  final _repo = StockRepository();
  final _challanCtrl = TextEditingController();
  final _poCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _colourCtrl = TextEditingController();
  final _partCtrl = TextEditingController(text: 'SUIT');
  final _qtyCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  String _partFilter = 'All';
  _EmbFilter _filter = _EmbFilter.all;

  List<EmbProgram> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _dateCtrl.text = AppDateUtils.toIsoDate(_selectedDate);
    _load();
  }

  @override
  void dispose() {
    _challanCtrl.dispose();
    _poCtrl.dispose();
    _skuCtrl.dispose();
    _colourCtrl.dispose();
    _partCtrl.dispose();
    _qtyCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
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
    final rows = await _repo.getEmbPrograms();
    if (!mounted) return;
    setState(() {
      _items = rows;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (_skuCtrl.text.trim().isEmpty || qty == null || qty <= 0) {
      AppSnackbar.warning(context, 'Enter SKU code and valid Issue Qty.');
      return;
    }
    await _repo.upsertEmbProgram(
      challanNo: _challanCtrl.text.trim().isEmpty ? 'CH-AUTO' : _challanCtrl.text.trim(),
      poNo: _poCtrl.text.trim(),
      issueDate: _selectedDate,
      skuCode: _skuCtrl.text.trim(),
      colour: _colourCtrl.text.trim(),
      part: _partCtrl.text.trim().isEmpty ? 'SUIT' : _partCtrl.text.trim(),
      issueQty: qty,
    );
    _challanCtrl.clear();
    _qtyCtrl.clear();
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'EMB issue saved!');
  }

  Future<void> _receiveDialog(EmbProgram e) async {
    final recvCtrl = TextEditingController(text: e.receivedQty.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update Received — ${e.skuCode}'),
        content: AppTextField(
          controller: recvCtrl,
          label: 'Total Received Pieces (Issued: ${e.issueQty})',
          keyboardType: TextInputType.number,
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Update', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    final newRecv = int.tryParse(recvCtrl.text.trim()) ?? e.receivedQty;
    recvCtrl.dispose();
    if (ok == true) {
      if (newRecv > e.issueQty) {
        final allow = await AppConfirmDialog.show(
          context,
          title: 'Over-Receive Warning',
          message: 'Received qty ($newRecv) exceeds issued qty (${e.issueQty}). Save anyway?',
          confirmLabel: 'Save Anyway',
        );
        if (!allow) return;
      }
      await _repo.upsertEmbProgram(
        embUuid: e.embUuid,
        challanNo: e.issueChallanNo,
        poNo: e.poNo,
        issueDate: DateTime.tryParse(e.issueDate) ?? DateTime.now(),
        skuCode: e.skuCode,
        colour: e.colour,
        part: e.part,
        issueQty: e.issueQty,
        receivedQty: newRecv < 0 ? 0 : newRecv,
        remark: e.remark,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'Received qty updated!');
    }
  }

  Future<void> _editEmbDialog(EmbProgram e) async {
    final challanCtrl = TextEditingController(text: e.issueChallanNo);
    final colourCtrl = TextEditingController(text: e.colour);
    final partCtrl = TextEditingController(text: e.part);
    final qtyCtrl = TextEditingController(text: e.issueQty.toString());
    final remarkCtrl = TextEditingController(text: e.remark ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit EMB — ${e.skuCode}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(controller: challanCtrl, label: 'Challan No.'),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: colourCtrl, label: 'Colour'),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: partCtrl, label: 'Part'),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: qtyCtrl, label: 'Issue Piece', keyboardType: TextInputType.number),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: remarkCtrl, label: 'Remark'),
            ],
          ),
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Save', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? e.issueQty;
    final challan = challanCtrl.text.trim();
    final colour = colourCtrl.text.trim();
    final part = partCtrl.text.trim();
    final remark = remarkCtrl.text.trim();
    challanCtrl.dispose();
    colourCtrl.dispose();
    partCtrl.dispose();
    qtyCtrl.dispose();
    remarkCtrl.dispose();
    if (ok == true && qty > 0) {
      await _repo.upsertEmbProgram(
        embUuid: e.embUuid,
        challanNo: challan.isEmpty ? e.issueChallanNo : challan,
        poNo: e.poNo,
        issueDate: DateTime.tryParse(e.issueDate) ?? DateTime.now(),
        skuCode: e.skuCode,
        colour: colour,
        part: part.isEmpty ? e.part : part,
        issueQty: qty,
        receivedQty: e.receivedQty,
        remark: remark,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'EMB challan updated!');
    }
  }

  Future<void> _deleteEmb(EmbProgram e) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete EMB Challan?',
      message: 'Move ${e.skuCode} (${e.issueChallanNo}) to Recycle Bin?',
      confirmLabel: 'Move to Trash',
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDeleteRecord(
      table: EmbProgram.tableName,
      idColumn: 'emb_uuid',
      idValue: e.embUuid,
    );
    await _load();
    if (mounted) AppSnackbar.warning(context, 'EMB challan moved to Trash.');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalIssued = _items.fold<int>(0, (s, e) => s + e.issueQty);
    final totalRecv = _items.fold<int>(0, (s, e) => s + e.receivedQty);
    final totalPend = _items.fold<int>(0, (s, e) => s + e.pendingQty);
    final pendCount = _items.where((e) => e.pendingQty > 0).length;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final parts = <String>{
      'All',
      ..._items.map((e) => e.part.trim().toUpperCase()).where((p) => p.isNotEmpty),
    }.toList()
      ..sort();
    final safePart = parts.contains(_partFilter) ? _partFilter : 'All';

    final visible = _items.where((e) {
      final statusOk = switch (_filter) {
        _EmbFilter.all => true,
        _EmbFilter.pendingOnly => e.pendingQty > 0,
        _EmbFilter.done => e.pendingQty <= 0,
      };
      if (!statusOk) return false;
      if (safePart != 'All' && e.part.trim().toUpperCase() != safePart) return false;
      return true;
    }).toList();

    return AppPageContainer(
      title: 'EMB Program (Job-Work)',
      subtitle: 'Pending = Issue − Received • Exact calendar days (fixes Excel DAYS360)',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Total Issued',
              value: '$totalIssued',
              subtitle: '${_items.length} challans',
              accentColor: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
              icon: Icons.auto_awesome_outlined,
              selected: _filter == _EmbFilter.all,
              onTap: () => setState(() => _filter = _EmbFilter.all),
            ),
            SummaryCard(
              title: 'Total Received',
              value: '$totalRecv',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.check_circle_outline,
              onTap: () => setState(() => _filter = _EmbFilter.done),
            ),
            SummaryCard(
              title: 'EMB Pending',
              value: '$totalPend',
              subtitle: '$pendCount pending challans',
              accentColor: totalPend > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: totalPend > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.pending_actions_outlined,
              onTap: () => setState(() => _filter = _EmbFilter.pendingOnly),
            ),
            SummaryCard(
              title: 'Completion %',
              value: totalIssued <= 0
                  ? '0%'
                  : '${((totalRecv / totalIssued) * 100).clamp(0, 100).toStringAsFixed(1)}%',
              accentColor: AppColors.info,
              tintBackground: AppColors.infoBg,
              icon: Icons.pie_chart_outline,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionCard(
          title: 'New EMB Issue',
          icon: Icons.add_circle_outline,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _challanCtrl, label: 'Challan No.'),
                  AppTextField(controller: _poCtrl, label: 'PO No.'),
                  AppTextField(controller: _skuCtrl, label: 'SKU Code', hint: 'e.g. 211-M'),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _colourCtrl, label: 'Colour'),
                  AppTextField(controller: _partCtrl, label: 'Part', hint: 'SUIT / LACE'),
                  AppTextField(controller: _qtyCtrl, label: 'Issue Qty', keyboardType: TextInputType.number),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                width: 200,
                child: AppTextField(
                  controller: _dateCtrl,
                  label: 'Issue Date',
                  readOnly: true,
                  prefixIcon: Icons.calendar_today_outlined,
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppPrimaryButton(label: 'Add EMB Issue', icon: Icons.add, onPressed: _save),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _filterBtn('All (${_items.length})', _EmbFilter.all),
            _filterBtn('Pending ($pendCount)', _EmbFilter.pendingOnly),
            _filterBtn('Done (${_items.length - pendCount})', _EmbFilter.done),
            SizedBox(
              width: 170,
              child: AppDropdownField<String>(
                label: 'Filter Part',
                value: safePart,
                items: parts.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                onChanged: (v) => setState(() => _partFilter = v ?? 'All'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          const AppEmptyState(
            icon: Icons.auto_awesome_outlined,
            title: 'No Matching EMB Challans',
            message: 'Adjust filter or add a new EMB issue above.',
          )
        else
          AppDataTable(
            minWidth: 940,
            columnSpacing: 16,
            horizontalMargin: 14,
            columns: const [
              'Issue\nDate',
              'Challan\nNo.',
              'SKU',
              'Part',
              'Issue\nPiece',
              'Received\nPiece',
              'Pending\nPiece',
              'Days',
              'Status',
              'Recv',
              'Actions',
            ],
            rows: visible.map((e) {
              final dt = DateTime.tryParse(e.issueDate) ?? DateTime.now();
              final days = InventoryFormulas.exactDaysElapsed(dt);
              return [
                Text(e.issueDate),
                Text(e.issueChallanNo),
                Text(e.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(e.part),
                Text('${e.issueQty}'),
                Text('${e.receivedQty}'),
                AppStatusBadge(
                  label: '${e.pendingQty}',
                  tone: e.pendingQty > 0 ? AppStatusTone.danger : AppStatusTone.success,
                ),
                AppStatusBadge(
                  label: e.pendingQty > 0 && days > 7 ? '${days}d OVERDUE' : '${days}d',
                  tone: e.pendingQty > 0 && days > 7
                      ? AppStatusTone.danger
                      : e.pendingQty > 0
                          ? AppStatusTone.warning
                          : AppStatusTone.neutral,
                ),
                AppStatusBadge(
                  label: e.status,
                  tone: e.status == 'DONE' ? AppStatusTone.success : AppStatusTone.warning,
                ),
                AppSecondaryButton(label: 'Receive', onPressed: () => _receiveDialog(e)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Print / Save PDF Challan',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      onPressed: () async {
                        final saved = await PdfChallanService.instance.generateAndSaveChallan(
                          stageTitle: 'EMB JOB-WORK CHALLAN',
                          challanNo: e.issueChallanNo,
                          partyName: e.poNo.isNotEmpty ? 'PO #${e.poNo}' : 'EMB Karigar',
                          issueDate: e.issueDate,
                          notes: e.remark ?? '',
                          context: context,
                          items: [
                            ChallanPdfItem(
                              sku: e.skuCode,
                              detail: '${e.colour} • ${e.part}',
                              givenQty: e.issueQty,
                              receivedQty: e.receivedQty,
                              pendingQty: e.pendingQty > 0 ? e.pendingQty : 0,
                            ),
                          ],
                        );
                        if (saved != null && mounted) {
                          AppSnackbar.success(context, 'Saved PDF: $saved');
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'Copy WhatsApp Reminder',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.chat_outlined,
                        size: 18,
                        color: e.pendingQty > 0
                            ? AppColors.profit
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () {
                        final msg = e.pendingQty > 0
                            ? 'Namaste, EMB Challan ${e.issueChallanNo} (${e.skuCode} - ${e.part}) ke ${e.pendingQty} pcs pending hain (Issued: ${e.issueDate}, Received: ${e.receivedQty}/${e.issueQty}, ${days} days elapsed). Kripya update share karein.'
                            : 'EMB Challan ${e.issueChallanNo} (${e.skuCode} - ${e.part}) complete received (${e.receivedQty}/${e.issueQty} pcs).';
                        Clipboard.setData(ClipboardData(text: msg));
                        AppSnackbar.success(context, 'WhatsApp reminder copied for ${e.issueChallanNo}!');
                      },
                    ),
                    AppRowActions(
                      onEdit: () => _editEmbDialog(e),
                      onDelete: () => _deleteEmb(e),
                    ),
                  ],
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }

  Widget _filterBtn(String label, _EmbFilter target) {
    return _filter == target
        ? AppPrimaryButton(label: label, onPressed: () => setState(() => _filter = target))
        : AppSecondaryButton(label: label, onPressed: () => setState(() => _filter = target));
  }
}
