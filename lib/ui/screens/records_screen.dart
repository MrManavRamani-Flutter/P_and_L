import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/models.dart';
import '../../data/repositories/production_repository.dart';
import '../widgets/widgets.dart';

/// Excel-format Production Records table with progress bar, Edit dialog & Soft Delete.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  final _repo = ProductionRepository();
  List<ProductionEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final range = AppDateUtils.monthRange(DateTime.now());
    final rows = await _repo.getByDateRange(range.startIso, range.endIso);
    if (!mounted) return;
    setState(() {
      _entries = rows;
      _loading = false;
    });
  }

  Future<void> _edit(ProductionEntry entry) async {
    final designCtrl = TextEditingController(text: entry.designNo);
    final stitchCtrl = TextEditingController(text: entry.totalStitch.toString());
    final rateCtrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(entry.ratePaise).toStringAsFixed(2),
    );
    final headsCtrl = TextEditingController(text: entry.heads.toString());
    final paidCtrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(entry.paidAmountPaise).toStringAsFixed(2),
    );
    String status = entry.paymentStatus;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Edit Entry — ${entry.designNo}', softWrap: true),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(controller: designCtrl, label: ProductionStrings.designNo),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: stitchCtrl,
                  label: ProductionStrings.totalStitch,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: rateCtrl,
                  label: ProductionStrings.rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: headsCtrl,
                  label: ProductionStrings.heads,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppDropdownField<String>(
                  label: 'Payment Status',
                  value: status,
                  items: const [
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'partial', child: Text('Partial')),
                    DropdownMenuItem(value: 'paid', child: Text('Paid')),
                  ],
                  onChanged: (v) => setDialogState(() => status = v ?? status),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(
                  controller: paidCtrl,
                  label: 'Paid Amount (₹)',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ],
            ),
          ),
          actions: [
            AppSecondaryButton(
              label: AppStrings.cancel,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            AppPrimaryButton(
              label: AppStrings.update,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _repo.saveEntry(
        recordUuid: entry.recordUuid,
        date: DateTime.tryParse(entry.entryDate) ?? DateTime.now(),
        partyUuid: entry.partyUuid,
        designNo: designCtrl.text.trim(),
        machineUuid: entry.machineUuid,
        entryType: entry.entryType,
        totalStitch: int.tryParse(stitchCtrl.text.trim()) ?? entry.totalStitch,
        rateRupees: double.tryParse(rateCtrl.text.trim()) ??
            MoneyUtils.paiseToRupees(entry.ratePaise),
        heads: int.tryParse(headsCtrl.text.trim()) ?? entry.heads,
        discountRupees: MoneyUtils.paiseToRupees(entry.discountPaise),
        rejectionRupees: MoneyUtils.paiseToRupees(entry.rejectionPaise),
        otherIncomeRupees: MoneyUtils.paiseToRupees(entry.otherIncomePaise),
        paymentStatus: status,
        paidAmountRupees: double.tryParse(paidCtrl.text.trim()) ?? 0,
        notes: entry.notes,
      );
      await _load();
      if (mounted) {
        AppSnackbar.success(context, 'Entry "${designCtrl.text.trim()}" updated!');
      }
    }

    designCtrl.dispose();
    stitchCtrl.dispose();
    rateCtrl.dispose();
    headsCtrl.dispose();
    paidCtrl.dispose();
  }

  Future<void> _delete(ProductionEntry entry) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete Entry ${entry.designNo}?',
      message: AppStrings.softDeleteNote,
      confirmLabel: AppStrings.delete,
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDelete(entry.recordUuid);
    await _load();
    if (!mounted) return;
    AppSnackbar.info(context, ProductionStrings.entryDeleted);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalRev = _entries.fold<int>(0, (sum, e) => sum + e.netRevenuePaise);
    final totalPaid = _entries.fold<int>(0, (sum, e) => sum + e.paidAmountPaise);
    final ratio = totalRev <= 0 ? 0.0 : totalPaid / totalRev;

    return AppPageContainer(
      title: ProductionStrings.recordsTitle,
      subtitle: ProductionStrings.recordsSubtitle,
      onRefresh: _load,
      actions: [
        AppSecondaryButton(
          label: AppStrings.refresh,
          icon: Icons.refresh,
          onPressed: _load,
        ),
      ],
      children: [
        AppSectionCard(
          title: ProductionStrings.collectionProgressTitle,
          icon: Icons.payments_outlined,
          child: AppProgressBar(
            label: 'Collected vs Total Revenue',
            valueText:
                '${(ratio * 100).toStringAsFixed(1)}% (${MoneyUtils.formatPaise(totalPaid)} / ${MoneyUtils.formatPaise(totalRev)})',
            progress: ratio,
            color: AppColors.profit,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_entries.isEmpty)
          const AppEmptyState(
            icon: Icons.table_chart_outlined,
            title: ProductionStrings.emptyRecordsTitle,
            message: ProductionStrings.emptyRecordsMessage,
          )
        else
          AppDataTable(
            columns: const [
              'No.',
              'Date',
              'Design',
              'Type',
              'Stitch',
              'Heads',
              'Final Amount',
              'Paid',
              'Status',
              'Actions',
            ],
            rows: _entries.asMap().entries.map((entry) {
              final idx = entry.key + 1;
              final e = entry.value;
              return [
                Text('$idx', softWrap: true),
                Text(e.entryDate, softWrap: true),
                Text(e.designNo, softWrap: true),
                Text(e.entryType.toUpperCase(), softWrap: true),
                Text(e.totalStitch.toString(), softWrap: true),
                Text(e.heads.toString(), softWrap: true),
                Text(
                  MoneyUtils.formatPaise(e.netRevenuePaise),
                  softWrap: true,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.navyPrimary,
                  ),
                ),
                Text(MoneyUtils.formatPaise(e.paidAmountPaise), softWrap: true),
                AppStatusBadge(
                  label: e.paymentStatus.toUpperCase(),
                  tone: e.paymentStatus == 'paid'
                      ? AppStatusTone.success
                      : AppStatusTone.warning,
                ),
                AppRowActions(
                  onEdit: () => _edit(e),
                  onDelete: () => _delete(e),
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}
