import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/repositories/machine_repository.dart';
import '../../data/repositories/production_repository.dart';
import '../widgets/widgets.dart';

class ProductionEntryScreen extends StatefulWidget {
  const ProductionEntryScreen({super.key});

  @override
  State<ProductionEntryScreen> createState() => _ProductionEntryScreenState();
}

class _ProductionEntryScreenState extends State<ProductionEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _designCtrl = TextEditingController();
  final _machineCtrl = TextEditingController(text: 'M-01');
  final _stitchCtrl = TextEditingController(text: '300000');
  final _rateCtrl = TextEditingController(text: '1.25');
  final _headsCtrl = TextEditingController(text: '12');
  final _discountCtrl = TextEditingController(text: '0');
  final _rejectionCtrl = TextEditingController(text: '0');
  final _otherIncomeCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');

  final _prodRepo = ProductionRepository();
  final _machineRepo = MachineRepository();

  String _entryType = 'normal';
  String _paymentStatus = 'pending';
  ProductionCalculationResult? _preview;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _recalculate();
  }

  @override
  void dispose() {
    _designCtrl.dispose();
    _machineCtrl.dispose();
    _stitchCtrl.dispose();
    _rateCtrl.dispose();
    _headsCtrl.dispose();
    _discountCtrl.dispose();
    _rejectionCtrl.dispose();
    _otherIncomeCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  void _recalculate() {
    final stitch = int.tryParse(_stitchCtrl.text.trim()) ?? 0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    final heads = int.tryParse(_headsCtrl.text.trim()) ?? 0;
    final discount = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    final rejection = double.tryParse(_rejectionCtrl.text.trim()) ?? 0.0;
    setState(() {
      _preview = MoneyUtils.calculateProduction(
        totalStitch: stitch,
        ratePaise: MoneyUtils.rupeesToPaise(rate),
        heads: heads,
        discountPaise: MoneyUtils.rupeesToPaise(discount),
        rejectionPaise: MoneyUtils.rupeesToPaise(rejection),
      );
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final machine = await _machineRepo.upsert(
        machineNo: _machineCtrl.text.trim(),
        name: 'Machine ${_machineCtrl.text.trim()}',
        defaultHeads: int.tryParse(_headsCtrl.text.trim()) ?? 12,
      );
      await _prodRepo.saveEntry(
        date: DateTime.now(),
        designNo: _designCtrl.text.trim(),
        machineUuid: machine.machineUuid,
        entryType: _entryType,
        totalStitch: int.tryParse(_stitchCtrl.text.trim()) ?? 0,
        rateRupees: double.tryParse(_rateCtrl.text.trim()) ?? 0,
        heads: int.tryParse(_headsCtrl.text.trim()) ?? 0,
        discountRupees: double.tryParse(_discountCtrl.text.trim()) ?? 0,
        rejectionRupees: double.tryParse(_rejectionCtrl.text.trim()) ?? 0,
        otherIncomeRupees: double.tryParse(_otherIncomeCtrl.text.trim()) ?? 0,
        paymentStatus: _paymentStatus,
        paidAmountRupees: double.tryParse(_paidCtrl.text.trim()) ?? 0,
      );
      if (!mounted) return;
      AppSnackbar.success(context, ProductionStrings.entrySaved);
      _designCtrl.clear();
      _discountCtrl.text = '0';
      _rejectionCtrl.text = '0';
      _otherIncomeCtrl.text = '0';
      _paidCtrl.text = '0';
      _recalculate();
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Failed to save entry: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final otherPaise = MoneyUtils.rupeesToPaise(
      double.tryParse(_otherIncomeCtrl.text.trim()) ?? 0,
    );
    final adjustedNetPaise = (_preview?.adjustedRevenuePaise ?? 0) + otherPaise;

    return AppPageContainer(
      title: ProductionStrings.entryTitle,
      subtitle: ProductionStrings.entrySubtitle,
      children: [
        AppSectionCard(
          title: ProductionStrings.entryDetailsTitle,
          subtitle: ProductionStrings.entryDetailsSubtitle,
          icon: Icons.edit_note_outlined,
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                ResponsiveGrid(
                  minItemWidth: 240,
                  maxColumns: 3,
                  children: [
                    AppTextField(
                      controller: _designCtrl,
                      label: ProductionStrings.designNo,
                      hint: ProductionStrings.designHint,
                      prefixIcon: Icons.tag,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? ProductionStrings.designRequired
                          : null,
                    ),
                    AppTextField(
                      controller: _machineCtrl,
                      label: ProductionStrings.machineNo,
                      hint: ProductionStrings.machineHint,
                      prefixIcon: Icons.precision_manufacturing_outlined,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? ProductionStrings.machineRequired
                          : null,
                    ),
                    AppDropdownField<String>(
                      label: ProductionStrings.entryType,
                      value: _entryType,
                      items: const [
                        DropdownMenuItem(value: 'normal', child: Text('Normal Production')),
                        DropdownMenuItem(value: 'sample', child: Text('Sample')),
                        DropdownMenuItem(value: 'rework', child: Text('Rework')),
                        DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                      ],
                      onChanged: (v) => setState(() => _entryType = v ?? 'normal'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                ResponsiveGrid(
                  minItemWidth: 200,
                  maxColumns: 3,
                  children: [
                    AppTextField(
                      controller: _stitchCtrl,
                      label: ProductionStrings.totalStitch,
                      hint: 'e.g. 300000',
                      prefixIcon: Icons.format_list_numbered,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _recalculate(),
                    ),
                    AppTextField(
                      controller: _rateCtrl,
                      label: ProductionStrings.rate,
                      hint: 'e.g. 1.25',
                      prefixIcon: Icons.currency_rupee,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => _recalculate(),
                    ),
                    AppTextField(
                      controller: _headsCtrl,
                      label: ProductionStrings.heads,
                      hint: 'e.g. 12',
                      prefixIcon: Icons.grid_view_outlined,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _recalculate(),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                ResponsiveGrid(
                  minItemWidth: 180,
                  maxColumns: 4,
                  children: [
                    AppTextField(
                      controller: _otherIncomeCtrl,
                      label: 'Other Income (₹)',
                      prefixIcon: Icons.add_circle_outline,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => _recalculate(),
                    ),
                    AppTextField(
                      controller: _discountCtrl,
                      label: 'Discount (₹)',
                      prefixIcon: Icons.discount_outlined,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => _recalculate(),
                    ),
                    AppTextField(
                      controller: _rejectionCtrl,
                      label: 'Rejection (₹)',
                      prefixIcon: Icons.remove_circle_outline,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => _recalculate(),
                    ),
                    AppTextField(
                      controller: _paidCtrl,
                      label: 'Paid Amount (₹)',
                      prefixIcon: Icons.payments_outlined,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppDropdownField<String>(
                  label: 'Payment Status',
                  value: _paymentStatus,
                  items: const [
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'partial', child: Text('Partial')),
                    DropdownMenuItem(value: 'paid', child: Text('Paid')),
                  ],
                  onChanged: (v) => setState(() => _paymentStatus = v ?? 'pending'),
                ),
                const SizedBox(height: AppSpacing.lg),
                Align(
                  alignment: Alignment.centerLeft,
                  child: AppPrimaryButton(
                    label: _saving ? ProductionStrings.saving : ProductionStrings.saveEntry,
                    icon: Icons.save_outlined,
                    isLoading: _saving,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_preview != null) ...[
          const SizedBox(height: AppSpacing.lg),
          AppInfoBanner(
            title: ProductionStrings.calcTitle,
            message: _preview!.explanationText,
            tone: AppStatusTone.info,
            icon: Icons.calculate_outlined,
          ),
          const SizedBox(height: AppSpacing.md),
          AppSectionCard(
            title: ProductionStrings.amountSummaryTitle,
            icon: Icons.receipt_outlined,
            backgroundColor: AppColors.surfaceMuted,
            child: Column(
              children: [
                AppStatRow(
                  label: 'Final Stitch (Total ÷ 1,000)',
                  value: _preview!.finalStitch.toStringAsFixed(2),
                ),
                const Divider(),
                AppStatRow(
                  label: 'Amount per Head',
                  value: MoneyUtils.formatPaise(_preview!.amountPerHeadPaise),
                ),
                const Divider(),
                AppStatRow(
                  label: 'Adjusted Net Revenue (with Other / Discount / Rejection)',
                  value: MoneyUtils.formatPaise(adjustedNetPaise),
                  emphasize: true,
                  valueColor: AppColors.navyPrimary,
                  backgroundColor: AppColors.accentSoft,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
