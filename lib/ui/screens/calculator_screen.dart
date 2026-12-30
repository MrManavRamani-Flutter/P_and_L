import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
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

  // Tab 5: Mavtar Design Costing (Buying vs Selling)
  final _dcDesignCtrl = TextEditingController(text: 'OM-10018');
  final _dcPannoCtrl = TextEditingController(text: '56');
  final _dcWspCtrl = TextEditingController(text: '700');
  final _dcTopFabCtrl = TextEditingController(text: 'Glass Roman');
  final _dcBotFabCtrl = TextEditingController(text: 'Glass Roman');
  final _dcDupFabCtrl = TextEditingController(text: 'Chanderi jacquard');
  final _dcColorsCtrl = TextEditingController(text: 'Pink, Yellow, Teal');
  final List<({String label, TextEditingController bAvg, TextEditingController bRate, TextEditingController sAvg, TextEditingController sRate})> _dcRows = [
    (label: 'Top Avg', bAvg: TextEditingController(text: '1.40'), bRate: TextEditingController(text: '58'), sAvg: TextEditingController(text: '1.50'), sRate: TextEditingController(text: '68')),
    (label: 'Bottom / Plazzo', bAvg: TextEditingController(text: '1.50'), bRate: TextEditingController(text: '58'), sAvg: TextEditingController(text: '1.50'), sRate: TextEditingController(text: '68')),
    (label: 'Dupatta', bAvg: TextEditingController(text: '2.35'), bRate: TextEditingController(text: '28'), sAvg: TextEditingController(text: '2.25'), sRate: TextEditingController(text: '32.60')),
    (label: 'Handwork / Dup Work', bAvg: TextEditingController(text: '0'), bRate: TextEditingController(text: '0'), sAvg: TextEditingController(text: '0'), sRate: TextEditingController(text: '0')),
    (label: 'Dying', bAvg: TextEditingController(text: '1.00'), bRate: TextEditingController(text: '14'), sAvg: TextEditingController(text: '1.00'), sRate: TextEditingController(text: '15.21')),
    (label: 'Work', bAvg: TextEditingController(text: '1.00'), bRate: TextEditingController(text: '165'), sAvg: TextEditingController(text: '1.00'), sRate: TextEditingController(text: '185')),
    (label: 'Stitching', bAvg: TextEditingController(text: '1.00'), bRate: TextEditingController(text: '130'), sAvg: TextEditingController(text: '1.00'), sRate: TextEditingController(text: '141.30')),
    (label: 'Inner', bAvg: TextEditingController(text: '0.70'), bRate: TextEditingController(text: '21.50'), sAvg: TextEditingController(text: '0.70'), sRate: TextEditingController(text: '23.36')),
    (label: 'Other / Extra', bAvg: TextEditingController(text: '1.00'), bRate: TextEditingController(text: '60'), sAvg: TextEditingController(text: '1.00'), sRate: TextEditingController(text: '60')),
  ];
  List<Map<String, dynamic>> _savedCostings = [];

  @override
  void initState() {
    super.initState();
    _loadSavedCostings();
  }

  Future<void> _loadSavedCostings() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: ['mavtar_design_costings_v1'],
        limit: 1,
      );
      if (rows.isNotEmpty && mounted) {
        final decoded = jsonDecode(rows.first['setting_value'] as String) as List<dynamic>;
        setState(() {
          _savedCostings = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveCurrentCosting() async {
    final name = _dcDesignCtrl.text.trim();
    if (name.isEmpty) return;
    final entry = <String, dynamic>{
      'design': name,
      'panno': _dcPannoCtrl.text.trim(),
      'wsp': _dcWspCtrl.text.trim(),
      'topFab': _dcTopFabCtrl.text.trim(),
      'botFab': _dcBotFabCtrl.text.trim(),
      'dupFab': _dcDupFabCtrl.text.trim(),
      'colors': _dcColorsCtrl.text.trim(),
      'rows': _dcRows
          .map((r) => {
                'bAvg': r.bAvg.text.trim(),
                'bRate': r.bRate.text.trim(),
                'sAvg': r.sAvg.text.trim(),
                'sRate': r.sRate.text.trim(),
              })
          .toList(),
    };
    final next = _savedCostings.where((e) => e['design'] != name).toList()..insert(0, entry);
    final db = await AppDatabase.instance.database;
    await db.insert(
      DbConstants.tableAppSettings,
      {
        'setting_key': 'mavtar_design_costings_v1',
        'setting_value': jsonEncode(next),
        'updated_at': AppDateUtils.nowIsoUtc(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (mounted) {
      setState(() => _savedCostings = next);
      AppSnackbar.success(context, 'Saved costing for "$name"!');
    }
  }

  void _applyCostingMap(Map<String, dynamic> m) {
    _dcDesignCtrl.text = '${m['design'] ?? ''}';
    _dcPannoCtrl.text = '${m['panno'] ?? '56'}';
    _dcWspCtrl.text = '${m['wsp'] ?? '700'}';
    _dcTopFabCtrl.text = '${m['topFab'] ?? ''}';
    _dcBotFabCtrl.text = '${m['botFab'] ?? ''}';
    _dcDupFabCtrl.text = '${m['dupFab'] ?? ''}';
    _dcColorsCtrl.text = '${m['colors'] ?? ''}';
    final rows = (m['rows'] as List?) ?? const [];
    for (var i = 0; i < _dcRows.length && i < rows.length; i++) {
      final r = rows[i] as Map;
      _dcRows[i].bAvg.text = '${r['bAvg'] ?? '0'}';
      _dcRows[i].bRate.text = '${r['bRate'] ?? '0'}';
      _dcRows[i].sAvg.text = '${r['sAvg'] ?? '0'}';
      _dcRows[i].sRate.text = '${r['sRate'] ?? '0'}';
    }
    setState(() {});
  }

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
      _dcDesignCtrl,
      _dcPannoCtrl,
      _dcWspCtrl,
      _dcTopFabCtrl,
      _dcBotFabCtrl,
      _dcDupFabCtrl,
      _dcColorsCtrl,
      for (final r in _dcRows) ...[r.bAvg, r.bRate, r.sAvg, r.sRate],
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
      length: 5,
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
                Tab(icon: Icon(Icons.design_services_outlined, size: 18), text: 'Design Costing'),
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
                _buildDesignCostingTab(),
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

  Widget _buildDesignCostingTab() {
    double buyingTotal = 0;
    double sellingTotal = 0;
    for (final r in _dcRows) {
      buyingTotal += _posDouble(r.bAvg) * _posDouble(r.bRate);
      sellingTotal += _posDouble(r.sAvg) * _posDouble(r.sRate);
    }
    final wsp = _posDouble(_dcWspCtrl);
    final profitBuy = wsp - buyingTotal;
    final marginBuyPct = buyingTotal > 0 ? (profitBuy / buyingTotal) * 100 : 0.0;
    final profitSell = wsp - sellingTotal;

    const presets = <Map<String, dynamic>>[
      {
        'design': 'OM-10018 (Glass Roman)',
        'panno': '56',
        'wsp': '700',
        'topFab': 'Glass Roman',
        'botFab': 'Glass Roman',
        'dupFab': 'Chanderi jacquard',
        'colors': 'Pink, Yellow, Teal',
        'rows': [
          {'bAvg': '1.40', 'bRate': '58', 'sAvg': '1.50', 'sRate': '68'},
          {'bAvg': '1.50', 'bRate': '58', 'sAvg': '1.50', 'sRate': '68'},
          {'bAvg': '2.35', 'bRate': '28', 'sAvg': '2.25', 'sRate': '32.60'},
          {'bAvg': '0', 'bRate': '0', 'sAvg': '0', 'sRate': '0'},
          {'bAvg': '1.00', 'bRate': '14', 'sAvg': '1.00', 'sRate': '15.21'},
          {'bAvg': '1.00', 'bRate': '165', 'sAvg': '1.00', 'sRate': '185'},
          {'bAvg': '1.00', 'bRate': '130', 'sAvg': '1.00', 'sRate': '141.30'},
          {'bAvg': '0.70', 'bRate': '21.50', 'sAvg': '0.70', 'sRate': '23.36'},
          {'bAvg': '1.00', 'bRate': '60', 'sAvg': '1.00', 'sRate': '60'},
        ],
      },
      {
        'design': '121-A-B-C',
        'panno': '56',
        'wsp': '750',
        'topFab': 'Roman',
        'botFab': 'Roman',
        'dupFab': 'Organza',
        'colors': 'Multi',
        'rows': [
          {'bAvg': '1.75', 'bRate': '65', 'sAvg': '1.75', 'sRate': '65'},
          {'bAvg': '1.20', 'bRate': '57', 'sAvg': '1.20', 'sRate': '57'},
          {'bAvg': '1.00', 'bRate': '95', 'sAvg': '1.00', 'sRate': '95'},
          {'bAvg': '0', 'bRate': '0', 'sAvg': '0', 'sRate': '0'},
          {'bAvg': '1.00', 'bRate': '12', 'sAvg': '1.00', 'sRate': '12'},
          {'bAvg': '1.00', 'bRate': '140', 'sAvg': '1.00', 'sRate': '140'},
          {'bAvg': '1.00', 'bRate': '120', 'sAvg': '1.00', 'sRate': '120'},
          {'bAvg': '2.00', 'bRate': '21', 'sAvg': '2.00', 'sRate': '21'},
          {'bAvg': '1.00', 'bRate': '30', 'sAvg': '1.00', 'sRate': '30'},
        ],
      },
      {
        'design': 'Beads-02',
        'panno': '56',
        'wsp': '650',
        'topFab': 'Roman',
        'botFab': 'Roman',
        'dupFab': 'Silk',
        'colors': 'Yellow, Blue, Green, Grey',
        'rows': [
          {'bAvg': '1.45', 'bRate': '66', 'sAvg': '1.80', 'sRate': '60'},
          {'bAvg': '1.20', 'bRate': '66', 'sAvg': '1.20', 'sRate': '60'},
          {'bAvg': '1.00', 'bRate': '42', 'sAvg': '1.10', 'sRate': '60'},
          {'bAvg': '0', 'bRate': '0', 'sAvg': '1.00', 'sRate': '40'},
          {'bAvg': '1.00', 'bRate': '14', 'sAvg': '1.00', 'sRate': '0'},
          {'bAvg': '1.00', 'bRate': '80', 'sAvg': '1.00', 'sRate': '95'},
          {'bAvg': '1.00', 'bRate': '130', 'sAvg': '1.00', 'sRate': '130'},
          {'bAvg': '1.42', 'bRate': '21', 'sAvg': '1.42', 'sRate': '21'},
          {'bAvg': '1.00', 'bRate': '20', 'sAvg': '1.00', 'sRate': '20'},
        ],
      },
    ];

    return AppPageContainer(
      title: 'Mavtar Design-Wise Costing (Buying vs Selling)',
      subtitle: 'AVG × Rate breakdown matching Mavtar Costing Sheet — save & compare designs',
      maxWidth: 1400,
      actions: [
        AppSecondaryButton(
          label: 'Copy Summary',
          icon: Icons.copy_outlined,
          onPressed: () => _copyText(
            'Design Costing',
            '${_dcDesignCtrl.text} | Buying: ₹${buyingTotal.toStringAsFixed(2)} | '
            'Selling Cost: ₹${sellingTotal.toStringAsFixed(2)} | WSP: ₹${wsp.toStringAsFixed(0)} | '
            'Margin: ₹${profitBuy.toStringAsFixed(2)} (${marginBuyPct.toStringAsFixed(1)}%)',
          ),
        ),
        AppPrimaryButton(
          label: 'Save Design',
          icon: Icons.save_outlined,
          onPressed: _saveCurrentCosting,
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'BUYING Total',
              value: '₹${buyingTotal.toStringAsFixed(2)}',
              subtitle: _dcDesignCtrl.text,
              accentColor: AppColors.profit,
              icon: Icons.shopping_cart_outlined,
            ),
            SummaryCard(
              title: 'SELLING Cost Total',
              value: '₹${sellingTotal.toStringAsFixed(2)}',
              subtitle: 'Quoted / Selling sheet',
              accentColor: AppColors.loss,
              icon: Icons.sell_outlined,
            ),
            SummaryCard(
              title: 'WSP (Wholesale)',
              value: '₹${wsp.toStringAsFixed(0)}',
              subtitle: 'Diff vs Selling: ₹${profitSell.toStringAsFixed(2)}',
              accentColor: AppColors.info,
              icon: Icons.currency_rupee_outlined,
            ),
            SummaryCard(
              title: 'Net Margin (vs Buying)',
              value: '₹${profitBuy.toStringAsFixed(2)}',
              subtitle: '${marginBuyPct.toStringAsFixed(1)}% markup',
              accentColor: profitBuy >= 0 ? AppColors.profit : AppColors.loss,
              icon: Icons.trending_up_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Mavtar Presets:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
            ...presets.map(
              (p) => ActionChip(
                label: Text('${p['design']}'),
                onPressed: () => _applyCostingMap(p),
              ),
            ),
            if (_savedCostings.isNotEmpty) ...[
              const SizedBox(width: 8),
              const Text('Saved:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              ..._savedCostings.map(
                (s) => ActionChip(
                  avatar: const Icon(Icons.bookmark_outline, size: 15),
                  label: Text('${s['design']}'),
                  onPressed: () => _applyCostingMap(s),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionCard(
          title: 'Design Details & Fabrics',
          icon: Icons.info_outline,
          child: ResponsiveGrid(
            minItemWidth: 180,
            maxColumns: 4,
            children: [
              AppTextField(label: 'Design No.', controller: _dcDesignCtrl, onChanged: (_) => setState(() {})),
              AppTextField(label: 'Panno', controller: _dcPannoCtrl),
              AppTextField(label: 'WSP (₹)', controller: _dcWspCtrl, keyboardType: TextInputType.number, onChanged: (_) => setState(() {})),
              AppTextField(label: 'Colors', controller: _dcColorsCtrl),
              AppTextField(label: 'Top Fabric', controller: _dcTopFabCtrl),
              AppTextField(label: 'Bottom Fabric', controller: _dcBotFabCtrl),
              AppTextField(label: 'Dupatta Fabric', controller: _dcDupFabCtrl),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionCard(
          title: 'Item-Wise Costing Breakdown (Buying vs Selling)',
          icon: Icons.table_chart_outlined,
          child: AppDataTable(
            columnSpacing: 12,
            horizontalMargin: 10,
            columns: const [
              'Item',
              'Buy Avg',
              'Buy Rate',
              'Buy Total',
              'Sell Avg',
              'Sell Rate',
              'Sell Total',
            ],
            rows: _dcRows.map((r) {
              final bt = _posDouble(r.bAvg) * _posDouble(r.bRate);
              final st = _posDouble(r.sAvg) * _posDouble(r.sRate);
              return [
                Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                SizedBox(
                  width: 78,
                  child: TextField(
                    controller: r.bAvg,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 82,
                  child: TextField(
                    controller: r.bRate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Text('₹${bt.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(
                  width: 78,
                  child: TextField(
                    controller: r.sAvg,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 82,
                  child: TextField(
                    controller: r.sRate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Text('₹${st.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ];
            }).toList(),
          ),
        ),
      ],
    );
  }
}
