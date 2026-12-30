import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../services/export/pdf_invoice_service.dart';
import '../widgets/widgets.dart';

/// Dedicated **Rate & Production Calculator** section:
/// 1. Stitch & Rate Calculator (Document v2.1 formula + step-by-step breakdown)
/// 2. Reverse Rate Calculator (Target Amount -> Required Rate / 1,000 stitches)
/// 3. Production Cost, Profit % & GST Calculator (Per-piece & Batch P&L)
/// 4. Fabric & Meter Consumption Calculator (Front/Back/Sleeve/Bottom/Dupatta/Inner)
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  // Tab 1: Stitch & Rate
  final _stitchCtrl = TextEditingController(text: '300000');
  final _rateCtrl = TextEditingController(text: '1.25');
  final _headsCtrl = TextEditingController(text: '12');
  final _discCtrl = TextEditingController(text: '0');
  final _rejCtrl = TextEditingController(text: '0');

  // Tab 2: Reverse Rate
  final _revTargetCtrl = TextEditingController(text: '4500');
  final _revStitchCtrl = TextEditingController(text: '300000');
  final _revHeadsCtrl = TextEditingController(text: '12');

  // Tab 3: Cost, Profit & GST
  final _fabMetCtrl = TextEditingController(text: '2.5');
  final _fabRateCtrl = TextEditingController(text: '120');
  final _embCostCtrl = TextEditingController(text: '85');
  final _silaiCostCtrl = TextEditingController(text: '70');
  final _labourCtrl = TextEditingController(text: '25');
  final _packCtrl = TextEditingController(text: '20');
  final _profitPctCtrl = TextEditingController(text: '20');
  final _gstPctCtrl = TextEditingController(text: '5');
  final _batchQtyCtrl = TextEditingController(text: '100');

  // Tab 4: Fabric Meter Calc
  final _mFrontCtrl = TextEditingController(text: '1.0');
  final _mBackCtrl = TextEditingController(text: '1.0');
  final _mSleeveCtrl = TextEditingController(text: '0.5');
  final _mBottomCtrl = TextEditingController(text: '2.0');
  final _mDupCtrl = TextEditingController(text: '2.25');
  final _mInnerCtrl = TextEditingController(text: '0');
  final _mPcsCtrl = TextEditingController(text: '100');
  final _mWasteCtrl = TextEditingController(text: '3');
  final _mRateCtrl = TextEditingController(text: '120');

  @override
  void dispose() {
    for (final c in [
      _stitchCtrl,
      _rateCtrl,
      _headsCtrl,
      _discCtrl,
      _rejCtrl,
      _revTargetCtrl,
      _revStitchCtrl,
      _revHeadsCtrl,
      _fabMetCtrl,
      _fabRateCtrl,
      _embCostCtrl,
      _silaiCostCtrl,
      _labourCtrl,
      _packCtrl,
      _profitPctCtrl,
      _gstPctCtrl,
      _batchQtyCtrl,
      _mFrontCtrl,
      _mBackCtrl,
      _mSleeveCtrl,
      _mBottomCtrl,
      _mDupCtrl,
      _mInnerCtrl,
      _mPcsCtrl,
      _mWasteCtrl,
      _mRateCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _posDouble(TextEditingController c) {
    final v = double.tryParse(c.text.trim()) ?? 0;
    return v < 0 ? 0 : v;
  }

  int _posInt(TextEditingController c) {
    final v = (double.tryParse(c.text.trim()) ?? 0).round();
    return v < 0 ? 0 : v;
  }

  Future<void> _copyText(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AppSnackbar.success(context, '$label copied to clipboard!');
  }

  Future<void> _openGstInvoiceDialog({
    required int qty,
    required double rateExclGst,
    required double gstPercent,
  }) async {
    final invNoCtrl = TextEditingController(text: 'INV-${DateTime.now().millisecondsSinceEpoch % 10000}');
    final buyerCtrl = TextEditingController();
    final buyerGstinCtrl = TextEditingController();
    final sellerGstinCtrl = TextEditingController();
    final itemCtrl = TextEditingController(text: 'Embroidered Suit / Kurti Batch');
    final hsnCtrl = TextEditingController(text: '6204');
    bool igst = false;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Text('Generate GST Tax Invoice PDF'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppTextField(label: 'Invoice No. *', controller: invNoCtrl),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Buyer / Party Name *', controller: buyerCtrl),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: AppTextField(label: 'Buyer GSTIN (opt)', controller: buyerGstinCtrl)),
                      const SizedBox(width: 8),
                      Expanded(child: AppTextField(label: 'Your GSTIN (opt)', controller: sellerGstinCtrl)),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(flex: 2, child: AppTextField(label: 'Item Description', controller: itemCtrl)),
                      const SizedBox(width: 8),
                      Expanded(child: AppTextField(label: 'HSN Code', controller: hsnCtrl)),
                    ]),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('Interstate IGST (${gstPercent.toStringAsFixed(1)}%) instead of CGST+SGST'),
                      value: igst,
                      onChanged: (v) => setD(() => igst = v ?? false),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (buyerCtrl.text.trim().isEmpty) return;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('Save Invoice PDF'),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final saved = await PdfInvoiceService.instance.generateAndSaveInvoice(
        invoiceNo: invNoCtrl.text.trim(),
        invoiceDate: AppDateUtils.toIsoDate(DateTime.now()),
        buyerName: buyerCtrl.text.trim(),
        buyerGstin: buyerGstinCtrl.text.trim(),
        sellerGstin: sellerGstinCtrl.text.trim(),
        itemDescription: itemCtrl.text.trim().isEmpty ? 'Embroidered Garment' : itemCtrl.text.trim(),
        hsnCode: hsnCtrl.text.trim().isEmpty ? '6204' : hsnCtrl.text.trim(),
        qty: qty,
        unitRate: rateExclGst,
        gstPercent: gstPercent,
        isInterstateIgst: igst,
      );
      if (saved != null && mounted) AppSnackbar.success(context, 'Saved GST Invoice: $saved');
    } finally {
      invNoCtrl.dispose();
      buyerCtrl.dispose();
      buyerGstinCtrl.dispose();
      sellerGstinCtrl.dispose();
      itemCtrl.dispose();
      hsnCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: isDark
                  ? Theme.of(context).colorScheme.surface
                  : Theme.of(context).colorScheme.primary,
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? Theme.of(context).colorScheme.outlineVariant
                      : Colors.transparent,
                ),
              ),
            ),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: Colors.white,
              unselectedLabelColor:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFFCBD5E1),
              labelStyle: const TextStyle(fontWeight: FontWeight.w700),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
              indicatorColor: isDark ? const Color(0xFF60A5FA) : Colors.white,
              indicatorWeight: 3,
              tabs: const [
                Tab(icon: Icon(Icons.calculate_outlined, size: 18), text: 'Stitch & Rate'),
                Tab(icon: Icon(Icons.swap_vert_outlined, size: 18), text: 'Reverse Rate'),
                Tab(icon: Icon(Icons.currency_rupee_outlined, size: 18), text: 'Cost & GST'),
                Tab(icon: Icon(Icons.straighten_outlined, size: 18), text: 'Fabric Meter'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildStitchRateTab(),
                _buildReverseRateTab(),
                _buildCostGstTab(),
                _buildFabricMeterTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 1. STITCH & RATE CALCULATOR ---
  Widget _buildStitchRateTab() {
    final totalStitch = _posInt(_stitchCtrl);
    final rateRupees = _posDouble(_rateCtrl);
    final ratePaise = MoneyUtils.rupeesToPaise(rateRupees);
    final heads = _posInt(_headsCtrl);
    final discPaise = MoneyUtils.rupeesToPaise(_posDouble(_discCtrl));
    final rejPaise = MoneyUtils.rupeesToPaise(_posDouble(_rejCtrl));

    final res = MoneyUtils.calculateProduction(
      totalStitch: totalStitch,
      ratePaise: ratePaise,
      heads: heads,
      discountPaise: discPaise,
      rejectionPaise: rejPaise,
    );
    final unroundedTotal = (totalStitch / 1000.0) * rateRupees * heads;
    final roundingDiff = unroundedTotal - MoneyUtils.paiseToRupees(res.finalAmountPaise);

    final shareText = [
      'OM MAVTAR — Stitch Rate Calculation',
      'Total Stitch: $totalStitch',
      'Final Stitch (÷1000): ${res.finalStitch.toStringAsFixed(2)}',
      'Rate / 1000 Stitch: ₹${rateRupees.toStringAsFixed(2)}',
      'Amount (1 Head): ${MoneyUtils.formatPaise(res.amountPerHeadPaise)}',
      'Heads: $heads',
      'Gross Amount: ${MoneyUtils.formatPaise(res.finalAmountPaise)}',
      if (discPaise > 0) 'Discount: −${MoneyUtils.formatPaise(discPaise)}',
      if (rejPaise > 0) 'Rejection: −${MoneyUtils.formatPaise(rejPaise)}',
      'Net Payable: ${MoneyUtils.formatPaise(res.adjustedRevenuePaise)}',
    ].join('\n');

    return AppPageContainer(
      title: 'Stitch & Rate Calculator',
      subtitle: 'Exact Document v2.1 formula: (Total Stitch ÷ 1,000) × Rate × Heads',
      actions: [
        AppSecondaryButton(
          label: 'Copy Breakdown',
          icon: Icons.copy_outlined,
          onPressed: () => _copyText('Stitch Calculation', shareText),
        ),
        AppSecondaryButton(
          label: 'Reset',
          icon: Icons.restart_alt,
          onPressed: () => setState(() {
            _stitchCtrl.text = '300000';
            _rateCtrl.text = '1.25';
            _headsCtrl.text = '12';
            _discCtrl.text = '0';
            _rejCtrl.text = '0';
          }),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Final Stitch',
              value: res.finalStitch.toStringAsFixed(2),
              subtitle: '$totalStitch ÷ 1,000',
              accentColor: AppColors.info,
              icon: Icons.auto_awesome_outlined,
            ),
            SummaryCard(
              title: 'Amount / Head',
              value: MoneyUtils.formatPaise(res.amountPerHeadPaise),
              subtitle: '${res.finalStitch.toStringAsFixed(2)} × ₹${rateRupees.toStringAsFixed(2)}',
              accentColor: AppColors.warning,
              icon: Icons.looks_one_outlined,
            ),
            SummaryCard(
              title: 'Gross Amount',
              value: MoneyUtils.formatPaise(res.finalAmountPaise),
              subtitle: '$heads Heads × ${MoneyUtils.formatPaise(res.amountPerHeadPaise)}',
              accentColor: AppColors.navyPrimary,
              icon: Icons.calculate_outlined,
            ),
            SummaryCard(
              title: 'Net Adjusted Amount',
              value: MoneyUtils.formatPaise(res.adjustedRevenuePaise),
              subtitle: (discPaise > 0 || rejPaise > 0)
                  ? 'After Disc/Rej deductions'
                  : 'No deductions applied',
              accentColor: res.adjustedRevenuePaise >= 0 ? AppColors.profit : AppColors.loss,
              icon: Icons.payments_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Inputs (Negative values automatically treated as 0)',
          icon: Icons.tune_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 190,
                maxColumns: 3,
                children: [
                  AppTextField(
                    label: 'Total Stitch',
                    hint: 'e.g. 300000',
                    controller: _stitchCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                  ),
                  AppTextField(
                    label: 'Rate (₹ per 1,000 Stitches)',
                    hint: 'e.g. 1.25',
                    controller: _rateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                  AppTextField(
                    label: 'Machine Heads',
                    hint: 'e.g. 12',
                    controller: _headsCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                  ),
                  AppTextField(
                    label: 'Discount (₹)',
                    controller: _discCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                  AppTextField(
                    label: 'Rejection Deduction (₹)',
                    controller: _rejCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in [12, 15, 18, 20, 24])
                    ActionChip(
                      label: Text('$preset Heads'),
                      onPressed: () => setState(() => _headsCtrl.text = '$preset'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Step-by-Step Formula Breakdown',
          icon: Icons.functions_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppStatRow(
                label: '1. Final Stitch ($totalStitch ÷ 1,000)',
                value: res.finalStitch.toStringAsFixed(3),
              ),
              AppStatRow(
                label: '2. Per-Head Amount (rounded to nearest paisa)',
                value: MoneyUtils.formatPaise(res.amountPerHeadPaise),
              ),
              AppStatRow(
                label: '3. Gross Total ($heads Heads × ${MoneyUtils.formatPaise(res.amountPerHeadPaise)})',
                value: MoneyUtils.formatPaise(res.finalAmountPaise),
              ),
              AppStatRow(
                label: '4. Unrounded Exact Reference vs Rounded Diff',
                value: '₹${unroundedTotal.toStringAsFixed(2)} (diff: ₹${roundingDiff.abs().toStringAsFixed(2)})',
              ),
              const Divider(),
              AppStatRow(
                label: '5. Final Net Payable',
                value: MoneyUtils.formatPaise(res.adjustedRevenuePaise),
                emphasize: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- 2. REVERSE RATE CALCULATOR ---
  Widget _buildReverseRateTab() {
    final targetAmt = _posDouble(_revTargetCtrl);
    final stitch = _posInt(_revStitchCtrl);
    final heads = _posInt(_revHeadsCtrl);
    final finalStitch = stitch / 1000.0;
    final denom = finalStitch * heads;
    final reqRate = denom > 0 ? targetAmt / denom : 0.0;
    final perHead = heads > 0 ? targetAmt / heads : 0.0;

    final shareText = [
      'OM MAVTAR — Reverse Rate Calculation',
      'Target Total: ₹${targetAmt.toStringAsFixed(2)}',
      'Total Stitch: $stitch (${finalStitch.toStringAsFixed(2)}k)',
      'Heads: $heads',
      'Required Rate / 1000 Stitch: ₹${reqRate.toStringAsFixed(2)}',
      'Amount / Head: ₹${perHead.toStringAsFixed(2)}',
    ].join('\n');

    return AppPageContainer(
      title: 'Reverse Rate Calculator',
      subtitle: 'Target Amount se required Rate per 1,000 Stitches nikaalein',
      actions: [
        AppSecondaryButton(
          label: 'Copy Result',
          icon: Icons.copy_outlined,
          onPressed: () => _copyText('Reverse Rate', shareText),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 3,
          children: [
            SummaryCard(
              title: 'Required Rate / 1,000',
              value: '₹${reqRate.toStringAsFixed(2)}',
              subtitle: 'Exact: ₹${reqRate.toStringAsFixed(4)}',
              accentColor: AppColors.profit,
              icon: Icons.price_check_outlined,
            ),
            SummaryCard(
              title: 'Amount / Head',
              value: '₹${perHead.toStringAsFixed(2)}',
              subtitle: '₹${targetAmt.toStringAsFixed(0)} ÷ $heads Heads',
              accentColor: AppColors.info,
              icon: Icons.looks_one_outlined,
            ),
            SummaryCard(
              title: 'Final Stitch',
              value: finalStitch.toStringAsFixed(2),
              subtitle: '$stitch ÷ 1,000',
              accentColor: AppColors.warning,
              icon: Icons.auto_awesome_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Target Inputs',
          icon: Icons.tune_outlined,
          child: ResponsiveGrid(
            minItemWidth: 200,
            maxColumns: 3,
            children: [
              AppTextField(
                label: 'Target Total Amount (₹)',
                controller: _revTargetCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Total Stitch',
                controller: _revStitchCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Machine Heads',
                controller: _revHeadsCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- 3. PRODUCTION COST, PROFIT % & GST CALCULATOR ---
  Widget _buildCostGstTab() {
    final fabM = _posDouble(_fabMetCtrl);
    final fabRate = _posDouble(_fabRateCtrl);
    final fabCost = fabM * fabRate;
    final emb = _posDouble(_embCostCtrl);
    final silai = _posDouble(_silaiCostCtrl);
    final labour = _posDouble(_labourCtrl);
    final pack = _posDouble(_packCtrl);
    final totalCostPerPc = fabCost + emb + silai + labour + pack;

    final profitPct = _posDouble(_profitPctCtrl);
    final profitPerPc = totalCostPerPc * (profitPct / 100.0);
    final sellExclGst = totalCostPerPc + profitPerPc;

    final gstPct = _posDouble(_gstPctCtrl);
    final gstAmtPerPc = sellExclGst * (gstPct / 100.0);
    final finalBillPerPc = sellExclGst + gstAmtPerPc;

    final batchQty = _posInt(_batchQtyCtrl);
    final batchCost = totalCostPerPc * batchQty;
    final batchProfit = profitPerPc * batchQty;
    final batchBill = finalBillPerPc * batchQty;

    final shareText = [
      'OM MAVTAR — Production Costing & Selling Rate',
      'Fabric: $fabM m × ₹${fabRate.toStringAsFixed(0)} = ₹${fabCost.toStringAsFixed(2)}',
      'EMB: ₹${emb.toStringAsFixed(2)} | Silai: ₹${silai.toStringAsFixed(2)}',
      'Labour + Packing: ₹${(labour + pack).toStringAsFixed(2)}',
      'Total Cost / pc: ₹${totalCostPerPc.toStringAsFixed(2)}',
      'Profit (${profitPct.toStringAsFixed(1)}%): ₹${profitPerPc.toStringAsFixed(2)}',
      'Selling Rate (Excl. GST): ₹${sellExclGst.toStringAsFixed(2)}',
      'Final Bill (Incl. ${gstPct.toStringAsFixed(1)}% GST): ₹${finalBillPerPc.toStringAsFixed(2)}',
      'Batch ($batchQty pcs): Cost ₹${batchCost.toStringAsFixed(0)} | Profit ₹${batchProfit.toStringAsFixed(0)}',
    ].join('\n');

    return AppPageContainer(
      title: 'Production Cost, Profit & GST',
      subtitle: 'Fabric + EMB + Silai + Labour + Packing → Selling Price & Batch P&L',
      actions: [
        AppSecondaryButton(
          label: 'Copy Costing',
          icon: Icons.copy_outlined,
          onPressed: () => _copyText('Production Costing', shareText),
        ),
        AppPrimaryButton(
          label: 'GST Invoice PDF',
          icon: Icons.picture_as_pdf_outlined,
          onPressed: () => _openGstInvoiceDialog(
            qty: batchQty > 0 ? batchQty : 1,
            rateExclGst: sellExclGst,
            gstPercent: gstPct,
          ),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Total Cost / Pc',
              value: '₹${totalCostPerPc.toStringAsFixed(2)}',
              subtitle: 'Fabric: ₹${fabCost.toStringAsFixed(0)}',
              accentColor: AppColors.info,
              icon: Icons.inventory_2_outlined,
            ),
            SummaryCard(
              title: 'Selling (Excl. GST)',
              value: '₹${sellExclGst.toStringAsFixed(2)}',
              subtitle: '+₹${profitPerPc.toStringAsFixed(2)} profit (${profitPct.toStringAsFixed(0)}%)',
              accentColor: AppColors.profit,
              icon: Icons.sell_outlined,
            ),
            SummaryCard(
              title: 'Final Bill (Incl. GST)',
              value: '₹${finalBillPerPc.toStringAsFixed(2)}',
              subtitle: 'GST ${gstPct.toStringAsFixed(1)}%: ₹${gstAmtPerPc.toStringAsFixed(2)}',
              accentColor: AppColors.warning,
              icon: Icons.receipt_long_outlined,
            ),
            SummaryCard(
              title: 'Batch Profit ($batchQty pcs)',
              value: '₹${batchProfit.toStringAsFixed(0)}',
              subtitle: 'Bill: ₹${batchBill.toStringAsFixed(0)}',
              accentColor: AppColors.profit,
              icon: Icons.trending_up_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Per-Piece Cost & Margin Inputs',
          icon: Icons.tune_outlined,
          child: ResponsiveGrid(
            minItemWidth: 180,
            maxColumns: 3,
            children: [
              AppTextField(
                label: 'Fabric Meters / Pc',
                controller: _fabMetCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Fabric Rate (₹/m)',
                controller: _fabRateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'EMB Job-Work (₹/pc)',
                controller: _embCostCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Silai / Stitching (₹/pc)',
                controller: _silaiCostCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Checking / Press / Labour (₹)',
                controller: _labourCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Packing / Misc (₹)',
                controller: _packCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Target Profit (%)',
                controller: _profitPctCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'GST (%)',
                controller: _gstPctCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Batch Qty (pcs)',
                controller: _batchQtyCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- 4. FABRIC & PRODUCTION METER CALCULATOR ---
  Widget _buildFabricMeterTab() {
    final perPc = _posDouble(_mFrontCtrl) +
        _posDouble(_mBackCtrl) +
        _posDouble(_mSleeveCtrl) +
        _posDouble(_mBottomCtrl) +
        _posDouble(_mDupCtrl) +
        _posDouble(_mInnerCtrl);
    final pcs = _posInt(_mPcsCtrl);
    final wastePct = _posDouble(_mWasteCtrl);
    final rate = _posDouble(_mRateCtrl);
    final netM = perPc * pcs;
    final totalWithWaste = netM * (1 + wastePct / 100.0);
    final estCost = totalWithWaste * rate;

    final shareText = [
      'OM MAVTAR — Fabric Meter Requirement',
      'Meters / Pc: ${perPc.toStringAsFixed(2)} m',
      'Planned Pcs: $pcs',
      'Net Fabric: ${netM.toStringAsFixed(2)} m',
      'With ${wastePct.toStringAsFixed(1)}% Wastage: ${totalWithWaste.toStringAsFixed(2)} m',
      'Est. Fabric Cost (@ ₹${rate.toStringAsFixed(0)}/m): ₹${estCost.toStringAsFixed(0)}',
    ].join('\n');

    return AppPageContainer(
      title: 'Fabric & Meter Calculator',
      subtitle: 'Front + Back + Sleeve + Bottom + Dupatta + Inner consumption with wastage',
      actions: [
        AppSecondaryButton(
          label: 'Copy Requirement',
          icon: Icons.copy_outlined,
          onPressed: () => _copyText('Fabric Meter Calc', shareText),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Meters / Piece',
              value: '${perPc.toStringAsFixed(2)} m',
              subtitle: 'All 6 components',
              accentColor: AppColors.info,
              icon: Icons.straighten_outlined,
            ),
            SummaryCard(
              title: 'Net Fabric',
              value: '${netM.toStringAsFixed(2)} m',
              subtitle: '$pcs pcs × ${perPc.toStringAsFixed(2)} m',
              accentColor: AppColors.navyPrimary,
              icon: Icons.layers_outlined,
            ),
            SummaryCard(
              title: 'Total (+Wastage)',
              value: '${totalWithWaste.toStringAsFixed(2)} m',
              subtitle: 'Includes ${wastePct.toStringAsFixed(1)}% wastage',
              accentColor: AppColors.warning,
              icon: Icons.add_chart_outlined,
            ),
            SummaryCard(
              title: 'Est. Fabric Cost',
              value: '₹${estCost.toStringAsFixed(0)}',
              subtitle: '@ ₹${rate.toStringAsFixed(0)}/m',
              accentColor: AppColors.profit,
              icon: Icons.currency_rupee_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Component Consumption & Batch Size',
          icon: Icons.tune_outlined,
          child: ResponsiveGrid(
            minItemWidth: 180,
            maxColumns: 3,
            children: [
              AppTextField(
                label: 'Front (m)',
                controller: _mFrontCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Back (m)',
                controller: _mBackCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Sleeve (m)',
                controller: _mSleeveCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Bottom (m)',
                controller: _mBottomCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Dupatta (m)',
                controller: _mDupCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Inner (m)',
                controller: _mInnerCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Planned Pcs',
                controller: _mPcsCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Wastage (%)',
                controller: _mWasteCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                label: 'Fabric Rate (₹/m)',
                controller: _mRateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
