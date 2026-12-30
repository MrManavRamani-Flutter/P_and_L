import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart' as xl;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';
import '../widgets/widgets.dart';

/// Dedicated **Mavtar Design-Wise Costing** section matching
/// `Mavtar costing design wise (1).xlsx`:
/// - Design Photo attachment, Costing Date, Panno, WSP, Fabrics, Lengths & Colors
/// - Side-by-side **BUYING** vs **SELLING** (`Avg × Rate = Total`)
/// - Saved Designs Library (Search, Load, Edit, Delete, Import `.xlsx`)
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  static const String _kStorageKey = 'mavtar_design_costings_v2';

  final _designCtrl = TextEditingController(text: 'OM-10018');
  final _dateCtrl = TextEditingController(text: AppDateUtils.toIsoDate(DateTime.now()));
  final _pannoCtrl = TextEditingController(text: '56');
  final _wspCtrl = TextEditingController(text: '700');
  final _topFabCtrl = TextEditingController(text: 'Glass Roman');
  final _botFabCtrl = TextEditingController(text: 'Glass Roman');
  final _dupFabCtrl = TextEditingController(text: 'Chanderi jacquard');
  final _topLenCtrl = TextEditingController(text: '35');
  final _botLenCtrl = TextEditingController(text: '39');
  final _dupLenCtrl = TextEditingController(text: '2.2');
  final _colorsCtrl = TextEditingController(text: 'Pink, Yellow, Teal');
  final _searchCtrl = TextEditingController();

  String? _photoPath;

  final List<({String label, TextEditingController bAvg, TextEditingController bRate, TextEditingController sAvg, TextEditingController sRate})> _rows = [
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

  List<Map<String, dynamic>> _savedDesigns = [];

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    for (final c in [
      _designCtrl,
      _dateCtrl,
      _pannoCtrl,
      _wspCtrl,
      _topFabCtrl,
      _botFabCtrl,
      _dupFabCtrl,
      _topLenCtrl,
      _botLenCtrl,
      _dupLenCtrl,
      _colorsCtrl,
      _searchCtrl,
      for (final r in _rows) ...[r.bAvg, r.bRate, r.sAvg, r.sRate],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _val(TextEditingController c) {
    final v = double.tryParse(c.text.trim()) ?? 0;
    return v < 0 ? 0 : v;
  }

  Future<void> _loadSaved() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [_kStorageKey],
        limit: 1,
      );
      if (rows.isNotEmpty && mounted) {
        final decoded = jsonDecode(rows.first['setting_value'] as String) as List<dynamic>;
        setState(() {
          _savedDesigns = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _persistList(List<Map<String, dynamic>> list) async {
    final db = await AppDatabase.instance.database;
    await db.insert(
      DbConstants.tableAppSettings,
      {
        'setting_key': _kStorageKey,
        'setting_value': jsonEncode(list),
        'updated_at': AppDateUtils.nowIsoUtc(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (mounted) setState(() => _savedDesigns = list);
  }

  Future<void> _saveCurrentDesign() async {
    final design = _designCtrl.text.trim();
    if (design.isEmpty) {
      AppSnackbar.error(context, 'Design No. enter karein.');
      return;
    }
    double buyTot = 0;
    double sellTot = 0;
    for (final r in _rows) {
      buyTot += _val(r.bAvg) * _val(r.bRate);
      sellTot += _val(r.sAvg) * _val(r.sRate);
    }
    final entry = <String, dynamic>{
      'design': design,
      'date': _dateCtrl.text.trim(),
      'photoPath': _photoPath,
      'panno': _pannoCtrl.text.trim(),
      'wsp': _wspCtrl.text.trim(),
      'topFab': _topFabCtrl.text.trim(),
      'botFab': _botFabCtrl.text.trim(),
      'dupFab': _dupFabCtrl.text.trim(),
      'topLen': _topLenCtrl.text.trim(),
      'botLen': _botLenCtrl.text.trim(),
      'dupLen': _dupLenCtrl.text.trim(),
      'colors': _colorsCtrl.text.trim(),
      'buyingTotal': buyTot,
      'sellingTotal': sellTot,
      'rows': _rows
          .map((r) => {
                'bAvg': r.bAvg.text.trim(),
                'bRate': r.bRate.text.trim(),
                'sAvg': r.sAvg.text.trim(),
                'sRate': r.sRate.text.trim(),
              })
          .toList(),
    };
    final next = _savedDesigns.where((e) => '${e['design']}'.toLowerCase() != design.toLowerCase()).toList()
      ..insert(0, entry);
    await _persistList(next);
    if (mounted) AppSnackbar.success(context, 'Saved design costing "$design"!');
  }

  void _applyMap(Map<String, dynamic> m) {
    _designCtrl.text = '${m['design'] ?? ''}';
    _dateCtrl.text = '${m['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}';
    _photoPath = m['photoPath'] as String?;
    _pannoCtrl.text = '${m['panno'] ?? '56'}';
    _wspCtrl.text = '${m['wsp'] ?? '700'}';
    _topFabCtrl.text = '${m['topFab'] ?? ''}';
    _botFabCtrl.text = '${m['botFab'] ?? ''}';
    _dupFabCtrl.text = '${m['dupFab'] ?? ''}';
    _topLenCtrl.text = '${m['topLen'] ?? ''}';
    _botLenCtrl.text = '${m['botLen'] ?? ''}';
    _dupLenCtrl.text = '${m['dupLen'] ?? ''}';
    _colorsCtrl.text = '${m['colors'] ?? ''}';
    final rows = (m['rows'] as List?) ?? const [];
    for (var i = 0; i < _rows.length && i < rows.length; i++) {
      final r = rows[i] as Map;
      _rows[i].bAvg.text = '${r['bAvg'] ?? '0'}';
      _rows[i].bRate.text = '${r['bRate'] ?? '0'}';
      _rows[i].sAvg.text = '${r['sAvg'] ?? '0'}';
      _rows[i].sRate.text = '${r['sRate'] ?? '0'}';
    }
    setState(() {});
  }

  Future<void> _pickPhoto() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Design Image', extensions: ['png', 'jpg', 'jpeg', 'webp']),
      ],
    );
    if (file == null) return;
    final base = await AppDatabase.instance.getAppStorageDir();
    final dir = Directory(p.join(base.path, 'costing_photos'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final safeName = '${DateTime.now().millisecondsSinceEpoch}_${p.basename(file.path)}';
    final copied = await File(file.path).copy(p.join(dir.path, safeName));
    if (mounted) setState(() => _photoPath = copied.path);
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _dateCtrl.text = AppDateUtils.toIsoDate(picked));
    }
  }

  Future<void> _importCostingExcel() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Costing Excel', extensions: ['xlsx']),
      ],
    );
    if (file == null) return;
    try {
      final bytes = await File(file.path).readAsBytes();
      final workbook = xl.Excel.decodeBytes(bytes);
      final imported = <Map<String, dynamic>>[];
      final today = AppDateUtils.toIsoDate(DateTime.now());

      for (final sheet in workbook.tables.values) {
        final rows = sheet.rows;
        for (var r = 0; r < rows.length; r++) {
          final row = rows[r];
          String cell(int c) => (c >= 0 && c < row.length) ? (row[c]?.value?.toString().trim() ?? '') : '';
          // Detect design header block where col E (4) has "Item" in next row (r+1)
          if (r + 1 < rows.length && cell(5).toLowerCase().contains('avg') && cell(4).isNotEmpty) {
            final designName = cell(4);
            if (designName.toLowerCase() == 'buying' || designName.toLowerCase() == 'selling') continue;
            final items = <Map<String, String>>[];
            double bSum = 0;
            double sSum = 0;
            for (var k = 2; k <= 10 && r + k < rows.length; k++) {
              final rr = rows[r + k];
              String c2(int idx) => (idx < rr.length) ? (rr[idx]?.value?.toString().trim() ?? '') : '';
              final lbl = c2(4).toLowerCase();
              if (lbl.isEmpty || lbl == 'color') break;
              final bA = double.tryParse(c2(5)) ?? 0;
              final bR = double.tryParse(c2(6)) ?? 0;
              final sA = double.tryParse(c2(10)) ?? bA;
              final sR = double.tryParse(c2(11)) ?? bR;
              bSum += bA * bR;
              sSum += sA * sR;
              items.add({
                'bAvg': bA.toString(),
                'bRate': bR.toString(),
                'sAvg': sA.toString(),
                'sRate': sR.toString(),
              });
            }
            if (items.isNotEmpty) {
              while (items.length < 9) {
                items.add({'bAvg': '0', 'bRate': '0', 'sAvg': '0', 'sRate': '0'});
              }
              imported.add({
                'design': designName,
                'date': today,
                'panno': '56',
                'wsp': '700',
                'topFab': '',
                'botFab': '',
                'dupFab': '',
                'topLen': '',
                'botLen': '',
                'dupLen': '',
                'colors': '',
                'buyingTotal': bSum,
                'sellingTotal': sSum,
                'rows': items.take(9).toList(),
              });
            }
          }
        }
      }

      if (imported.isEmpty) {
        if (mounted) AppSnackbar.warning(context, 'Excel mein koi design costing block nahi mila.');
        return;
      }
      final merged = List<Map<String, dynamic>>.from(_savedDesigns);
      for (final item in imported) {
        merged.removeWhere((e) => '${e['design']}'.toLowerCase() == '${item['design']}'.toLowerCase());
        merged.insert(0, item);
      }
      await _persistList(merged);
      _applyMap(imported.first);
      if (mounted) AppSnackbar.success(context, 'Imported ${imported.length} design(s) from Excel!');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Excel import failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    double buyingTotal = 0;
    double sellingTotal = 0;
    for (final r in _rows) {
      buyingTotal += _val(r.bAvg) * _val(r.bRate);
      sellingTotal += _val(r.sAvg) * _val(r.sRate);
    }
    final wsp = _val(_wspCtrl);
    final profitBuy = wsp - buyingTotal;
    final marginBuyPct = buyingTotal > 0 ? (profitBuy / buyingTotal) * 100 : 0.0;
    final profitSell = wsp - sellingTotal;

    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredSaved = q.isEmpty
        ? _savedDesigns
        : _savedDesigns.where((d) {
            return '${d['design']} ${d['topFab']} ${d['colors']} ${d['date']}'.toLowerCase().contains(q);
          }).toList();

    return AppPageContainer(
      title: 'Mavtar Design-Wise Costing',
      subtitle: 'Design Photo, Date, Buying vs Selling Rate Breakdown & Saved Costings',
      maxWidth: 1450,
      actions: [
        AppSecondaryButton(
          label: 'Import Costing Excel',
          icon: Icons.upload_file_outlined,
          onPressed: _importCostingExcel,
        ),
        AppSecondaryButton(
          label: 'Copy Summary',
          icon: Icons.copy_outlined,
          onPressed: () async {
            final txt =
                '${_designCtrl.text} (${_dateCtrl.text}) | Buying: ₹${buyingTotal.toStringAsFixed(2)} | '
                'Selling Cost: ₹${sellingTotal.toStringAsFixed(2)} | WSP: ₹${wsp.toStringAsFixed(0)} | '
                'Margin: ₹${profitBuy.toStringAsFixed(2)} (${marginBuyPct.toStringAsFixed(1)}%)';
            await Clipboard.setData(ClipboardData(text: txt));
            if (mounted) AppSnackbar.success(context, 'Costing summary copied!');
          },
        ),
        AppPrimaryButton(
          label: 'Save Design',
          icon: Icons.save_outlined,
          onPressed: _saveCurrentDesign,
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
              subtitle: '${_designCtrl.text} • ${_dateCtrl.text}',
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
        AppSectionCard(
          title: 'Design Photo, Date & Fabric Details',
          icon: Icons.design_services_outlined,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  Container(
                    width: 130,
                    height: 155,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Theme.of(context).dividerColor),
                      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    ),
                    child: (_photoPath != null && File(_photoPath!).existsSync())
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: Image.file(File(_photoPath!), fit: BoxFit.cover),
                          )
                        : const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.image_outlined, size: 32),
                                SizedBox(height: 6),
                                Text('No Photo', style: TextStyle(fontSize: 11.5)),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                  AppSecondaryButton(
                    label: _photoPath == null ? 'Add Photo' : 'Change Photo',
                    icon: Icons.add_photo_alternate_outlined,
                    onPressed: _pickPhoto,
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: ResponsiveGrid(
                  minItemWidth: 165,
                  maxColumns: 4,
                  children: [
                    AppTextField(label: 'Design No.', controller: _designCtrl, onChanged: (_) => setState(() {})),
                    AppTextField(
                      label: 'Costing Date',
                      controller: _dateCtrl,
                      readOnly: true,
                      prefixIcon: Icons.calendar_today_outlined,
                      onTap: _pickDate,
                    ),
                    AppTextField(label: 'Panno', controller: _pannoCtrl),
                    AppTextField(
                      label: 'WSP (₹)',
                      controller: _wspCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                    ),
                    AppTextField(label: 'Top Fabric', controller: _topFabCtrl),
                    AppTextField(label: 'Bottom Fabric', controller: _botFabCtrl),
                    AppTextField(label: 'Dupatta Fabric', controller: _dupFabCtrl),
                    AppTextField(label: 'Colors', controller: _colorsCtrl),
                    AppTextField(label: 'Top Length', controller: _topLenCtrl),
                    AppTextField(label: 'Bottom Length', controller: _botLenCtrl),
                    AppTextField(label: 'Dupatta Length', controller: _dupLenCtrl),
                  ],
                ),
              ),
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
            rows: _rows.map((r) {
              final bt = _val(r.bAvg) * _val(r.bRate);
              final st = _val(r.sAvg) * _val(r.sRate);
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
        const SizedBox(height: AppSpacing.md),
        AppSectionCard(
          title: 'Saved Design Costings (${filteredSaved.length})',
          icon: Icons.bookmark_outline,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 300,
                child: AppTextField(
                  controller: _searchCtrl,
                  label: 'Search Saved Designs',
                  hint: 'Design no, fabric, color, date...',
                  prefixIcon: Icons.search,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (filteredSaved.isEmpty)
                const AppEmptyState(
                  icon: Icons.design_services_outlined,
                  title: 'No Saved Designs Yet',
                  message: 'Upar "Save Design" ya "Import Costing Excel" par click karein.',
                )
              else
                AppDataTable(
                  columns: const ['Photo', 'Design', 'Date', 'Buying', 'Selling', 'WSP', 'Colors', 'Actions'],
                  rows: filteredSaved.map((d) {
                    final pp = d['photoPath'] as String?;
                    final bt = (d['buyingTotal'] as num?)?.toDouble() ?? 0;
                    final st = (d['sellingTotal'] as num?)?.toDouble() ?? 0;
                    return [
                      (pp != null && File(pp).existsSync())
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.file(File(pp), width: 32, height: 32, fit: BoxFit.cover),
                            )
                          : const Icon(Icons.image_not_supported_outlined, size: 20),
                      Text('${d['design'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${d['date'] ?? '—'}'),
                      Text('₹${bt.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('₹${st.toStringAsFixed(2)}'),
                      Text('₹${d['wsp'] ?? '0'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${d['colors'] ?? '—'}'),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppSecondaryButton(
                            label: 'Load',
                            onPressed: () => _applyMap(d),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                            onPressed: () async {
                              final next = _savedDesigns.where((x) => x['design'] != d['design']).toList();
                              await _persistList(next);
                            },
                          ),
                        ],
                      ),
                    ];
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
