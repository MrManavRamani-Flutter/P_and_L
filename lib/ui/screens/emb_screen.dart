import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

/// Simple Embroidery Job-Work screen (replaces `emb` sheet).
/// Fixes Excel's DAYS360 bug using exact calendar days elapsed!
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

  List<EmbProgram> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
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
    super.dispose();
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
      issueDate: DateTime.now(),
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
      await _repo.upsertEmbProgram(
        embUuid: e.embUuid,
        challanNo: e.issueChallanNo,
        poNo: e.poNo,
        issueDate: DateTime.tryParse(e.issueDate) ?? DateTime.now(),
        skuCode: e.skuCode,
        colour: e.colour,
        part: e.part,
        issueQty: e.issueQty,
        receivedQty: newRecv,
        remark: e.remark,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'Received qty updated!');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return AppPageContainer(
      title: 'EMB Program (Job-Work)',
      subtitle: 'Pending = Issue − Received • Exact calendar days (fixes Excel DAYS360)',
      onRefresh: _load,
      children: [
        AppSectionCard(
          title: 'New EMB Issue',
          icon: Icons.auto_awesome_outlined,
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
              const SizedBox(height: AppSpacing.md),
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 3,
                children: [
                  AppTextField(controller: _colourCtrl, label: 'Colour'),
                  AppTextField(controller: _partCtrl, label: 'Part', hint: 'SUIT / LACE'),
                  AppTextField(controller: _qtyCtrl, label: 'Issue Qty', keyboardType: TextInputType.number),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              AppPrimaryButton(label: 'Add EMB Issue', icon: Icons.add, onPressed: _save),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_items.isEmpty)
          const AppEmptyState(
            icon: Icons.auto_awesome_outlined,
            title: 'No EMB Issues Yet',
            message: 'Add an embroidery challan above to track pending pieces & days.',
          )
        else
          AppDataTable(
            columns: const ['Issue Date', 'Challan', 'SKU', 'Part', 'Issued', 'Recv.', 'Pending', 'Days', 'Status', 'Update'],
            rows: _items.map((e) {
              final dt = DateTime.tryParse(e.issueDate) ?? DateTime.now();
              final days = InventoryFormulas.exactDaysElapsed(dt);
              return [
                Text(e.issueDate),
                Text(e.issueChallanNo),
                Text(e.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(e.part),
                Text('${e.issueQty}'),
                Text('${e.receivedQty}'),
                Text('${e.pendingQty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${days}d'),
                AppStatusBadge(
                  label: e.status,
                  tone: e.status == 'DONE' ? AppStatusTone.success : AppStatusTone.warning,
                ),
                AppSecondaryButton(label: 'Receive', onPressed: () => _receiveDialog(e)),
              ];
            }).toList(),
          ),
      ],
    );
  }
}

