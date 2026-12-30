import 'dart:convert';
import 'dart:io';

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
import '../../services/import/mavtar_costing_excel_service.dart';
import '../widgets/widgets.dart';

/// Card-Wise **Mavtar Design Costing Gallery** with embedded Excel image extraction,
/// search, and click-to-open [DesignCostingDetailScreen].
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  static const String _kStorageKey = 'mavtar_design_costings_v3';

  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _designs = [];
  bool _loading = true;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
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
          _designs = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          _loading = false;
        });
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _persist(List<Map<String, dynamic>> list) async {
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
    if (mounted) setState(() => _designs = list);
  }

  Future<void> _importExcel() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Costing Excel', extensions: ['xlsx']),
      ],
    );
    if (file == null) return;
    setState(() => _importing = true);
    try {
      final imported = await MavtarCostingExcelService.instance.importFromXlsx(file.path);
      if (imported.isEmpty) {
        if (mounted) AppSnackbar.warning(context, 'Excel mein koi design costing block nahi mila.');
        return;
      }
      final next = List<Map<String, dynamic>>.from(_designs);
      for (final item in imported) {
        next.removeWhere((e) => '${e['design']}'.toLowerCase() == '${item['design']}'.toLowerCase());
        next.add(item);
      }
      await _persist(next);
      if (mounted) {
        AppSnackbar.success(context, 'Imported ${imported.length} design(s) with images!');
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Excel import failed: $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openDetail(Map<String, dynamic>? existing) async {
    final result = await Navigator.of(context).push<({String action, Map<String, dynamic>? data})>(
      MaterialPageRoute(
        builder: (_) => DesignCostingDetailScreen(initialDesign: existing),
      ),
    );
    if (result == null) return;
    if (result.action == 'save' && result.data != null) {
      final item = result.data!;
      final oldName = '${existing?['design'] ?? ''}'.toLowerCase();
      final newName = '${item['design']}'.toLowerCase();
      final next = _designs
          .where((e) =>
              '${e['design']}'.toLowerCase() != newName &&
              (oldName.isEmpty || '${e['design']}'.toLowerCase() != oldName))
          .toList()
        ..insert(0, item);
      await _persist(next);
    } else if (result.action == 'delete' && existing != null) {
      final delName = '${existing['design']}'.toLowerCase();
      final next = _designs.where((e) => '${e['design']}'.toLowerCase() != delName).toList();
      await _persist(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _designs
        : _designs.where((d) {
            return '${d['design']} ${d['topFab']} ${d['botFab']} ${d['dupFab']} ${d['colors']} ${d['date']}'
                .toLowerCase()
                .contains(q);
          }).toList();

    final withPhotoCount = _designs.where((d) {
      final pp = d['photoPath'] as String?;
      return pp != null && File(pp).existsSync();
    }).length;

    double avgBuy = 0;
    double avgWsp = 0;
    if (_designs.isNotEmpty) {
      avgBuy = _designs.fold<double>(0, (s, d) => s + ((d['buyingTotal'] as num?)?.toDouble() ?? 0)) /
          _designs.length;
      avgWsp = _designs.fold<double>(0, (s, d) => s + (double.tryParse('${d['wsp'] ?? 0}') ?? 0)) /
          _designs.length;
    }

    return AppPageContainer(
      title: 'Design-Wise Costing Cards',
      subtitle: 'Kisi bhi design card par click karke uski poori Buying/Selling costing & photo dekhein',
      maxWidth: 1500,
      actions: [
        AppSecondaryButton(
          label: _importing ? 'Importing...' : 'Import Costing Excel',
          icon: Icons.upload_file_outlined,
          onPressed: _importing ? null : _importExcel,
        ),
        AppPrimaryButton(
          label: 'New Design',
          icon: Icons.add,
          onPressed: () => _openDetail(null),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Total Designs',
              value: '${_designs.length}',
              subtitle: '$withPhotoCount with photo',
              accentColor: AppColors.info,
              icon: Icons.design_services_outlined,
            ),
            SummaryCard(
              title: 'Avg Buying Cost',
              value: '₹${avgBuy.toStringAsFixed(0)}',
              subtitle: 'Across saved designs',
              accentColor: AppColors.profit,
              icon: Icons.shopping_cart_outlined,
            ),
            SummaryCard(
              title: 'Avg WSP',
              value: '₹${avgWsp.toStringAsFixed(0)}',
              subtitle: 'Wholesale price',
              accentColor: AppColors.warning,
              icon: Icons.sell_outlined,
            ),
            SummaryCard(
              title: 'Avg Margin',
              value: '₹${(avgWsp - avgBuy).toStringAsFixed(0)}',
              subtitle: avgBuy > 0 ? '${(((avgWsp - avgBuy) / avgBuy) * 100).toStringAsFixed(1)}% markup' : '—',
              accentColor: (avgWsp - avgBuy) >= 0 ? AppColors.profit : AppColors.loss,
              icon: Icons.trending_up_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            SizedBox(
              width: 320,
              child: AppTextField(
                controller: _searchCtrl,
                label: 'Search Design Cards',
                hint: 'Design no, fabric, color, date...',
                prefixIcon: Icons.search,
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            AppStatusBadge(
              label: 'Showing ${filtered.length} / ${_designs.length}',
              tone: AppStatusTone.info,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtered.isEmpty)
          AppSectionCard(
            title: 'No Design Costing Cards Yet',
            icon: Icons.design_services_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Apni "Mavtar costing design wise.xlsx" file import karein — sabhi designs apni embedded photos ke saath card format mein aa jayengi!',
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    AppPrimaryButton(
                      label: 'Import Costing Excel (.xlsx)',
                      icon: Icons.upload_file_outlined,
                      onPressed: _importing ? null : _importExcel,
                    ),
                    AppSecondaryButton(
                      label: 'Add Design Manually',
                      icon: Icons.add,
                      onPressed: () => _openDetail(null),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          ResponsiveGrid(
            minItemWidth: 260,
            maxColumns: 4,
            children: filtered.map((d) => _buildDesignCard(context, d)).toList(),
          ),
      ],
    );
  }

  Widget _buildDesignCard(BuildContext context, Map<String, dynamic> d) {
    final photoPath = d['photoPath'] as String?;
    final hasPhoto = photoPath != null && File(photoPath).existsSync();
    final buy = (d['buyingTotal'] as num?)?.toDouble() ?? 0;
    final sell = (d['sellingTotal'] as num?)?.toDouble() ?? 0;
    final wsp = double.tryParse('${d['wsp'] ?? 0}') ?? 0;
    final margin = wsp - buy;
    final marginPct = buy > 0 ? (margin / buy) * 100 : 0.0;
    final fabInfo = [d['topFab'], d['botFab'], d['dupFab']]
        .where((e) => e != null && '$e'.trim().isNotEmpty)
        .toSet()
        .join(' / ');

    return SizedBox(
      height: 345,
      child: Card(
        clipBehavior: Clip.antiAlias,
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
        ),
        child: InkWell(
          onTap: () => _openDetail(d),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  Container(
                    height: 185,
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    child: hasPhoto
                        ? Image.file(
                            File(photoPath),
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                          )
                        : const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.image_outlined, size: 36),
                                SizedBox(height: 4),
                                Text('No Image', style: TextStyle(fontSize: 11.5)),
                              ],
                            ),
                          ),
                  ),
                  if (hasPhoto)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => AppPhotoPreviewScreen.show(
                            context,
                            imagePath: photoPath,
                            title: '${d['design'] ?? 'Design'}',
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(Icons.zoom_in, size: 18, color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${d['design'] ?? ''}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${d['date'] ?? ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          AppStatusBadge(label: 'Buy ₹${buy.toStringAsFixed(0)}', tone: AppStatusTone.success),
                          AppStatusBadge(label: 'Sell ₹${sell.toStringAsFixed(0)}', tone: AppStatusTone.info),
                          if (wsp > 0)
                            AppStatusBadge(
                              label: 'WSP ₹${wsp.toStringAsFixed(0)} (${marginPct.toStringAsFixed(0)}%)',
                              tone: margin >= 0 ? AppStatusTone.warning : AppStatusTone.danger,
                            ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        fabInfo.isNotEmpty ? fabInfo : 'Tap card to view full costing',
                        style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${d['colors'] ?? ''}'.isNotEmpty ? 'Colors: ${d['colors']}' : ' ',
                        style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dedicated Full-Screen Detail & Editor for any Design Costing Card.
class DesignCostingDetailScreen extends StatefulWidget {
  final Map<String, dynamic>? initialDesign;

  const DesignCostingDetailScreen({super.key, this.initialDesign});

  @override
  State<DesignCostingDetailScreen> createState() => _DesignCostingDetailScreenState();
}

class _DesignCostingDetailScreenState extends State<DesignCostingDetailScreen> {
  late final TextEditingController _designCtrl;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _pannoCtrl;
  late final TextEditingController _wspCtrl;
  late final TextEditingController _topFabCtrl;
  late final TextEditingController _botFabCtrl;
  late final TextEditingController _dupFabCtrl;
  late final TextEditingController _topLenCtrl;
  late final TextEditingController _botLenCtrl;
  late final TextEditingController _dupLenCtrl;
  late final TextEditingController _colorsCtrl;

  String? _photoPath;
  final List<({TextEditingController label, TextEditingController bAvg, TextEditingController bRate, TextEditingController sAvg, TextEditingController sRate})> _rows = [];

  @override
  void initState() {
    super.initState();
    final m = widget.initialDesign;
    _designCtrl = TextEditingController(text: '${m?['design'] ?? ''}');
    _dateCtrl = TextEditingController(text: '${m?['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}');
    _pannoCtrl = TextEditingController(text: '${m?['panno'] ?? '56'}');
    _wspCtrl = TextEditingController(text: '${m?['wsp'] ?? '700'}');
    _topFabCtrl = TextEditingController(text: '${m?['topFab'] ?? ''}');
    _botFabCtrl = TextEditingController(text: '${m?['botFab'] ?? ''}');
    _dupFabCtrl = TextEditingController(text: '${m?['dupFab'] ?? ''}');
    _topLenCtrl = TextEditingController(text: '${m?['topLen'] ?? ''}');
    _botLenCtrl = TextEditingController(text: '${m?['botLen'] ?? ''}');
    _dupLenCtrl = TextEditingController(text: '${m?['dupLen'] ?? ''}');
    _colorsCtrl = TextEditingController(text: '${m?['colors'] ?? ''}');
    _photoPath = m?['photoPath'] as String?;

    final rawRows = (m?['rows'] as List?) ?? const [];
    if (rawRows.isEmpty) {
      for (final lbl in ['Top Avg', 'Bottom Avg', 'Dupatta', 'Handwork / Dup Work', 'Dying', 'Work', 'Stitching', 'Inner', 'Other']) {
        _rows.add((
          label: TextEditingController(text: lbl),
          bAvg: TextEditingController(text: '1'),
          bRate: TextEditingController(text: '0'),
          sAvg: TextEditingController(text: '1'),
          sRate: TextEditingController(text: '0'),
        ));
      }
    } else {
      for (final r in rawRows.whereType<Map>()) {
        _rows.add((
          label: TextEditingController(text: '${r['label'] ?? 'Item'}'),
          bAvg: TextEditingController(text: '${r['bAvg'] ?? '0'}'),
          bRate: TextEditingController(text: '${r['bRate'] ?? '0'}'),
          sAvg: TextEditingController(text: '${r['sAvg'] ?? '0'}'),
          sRate: TextEditingController(text: '${r['sRate'] ?? '0'}'),
        ));
      }
    }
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
      for (final r in _rows) ...[r.label, r.bAvg, r.bRate, r.sAvg, r.sRate],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _val(TextEditingController c) {
    final v = double.tryParse(c.text.trim()) ?? 0;
    return v < 0 ? 0 : v;
  }

  Future<void> _pickPhoto() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Design Image', extensions: ['png', 'jpg', 'jpeg', 'webp']),
      ],
    );
    if (file == null || !mounted) return;
    final base = await AppDatabase.instance.getAppStorageDir();
    final outDir = p.join(base.path, 'costing_photos');
    final croppedPath = await AppPhotoCropRotateDialog.show(
      context,
      sourcePath: file.path,
      outputDir: outDir,
    );
    if (croppedPath != null && mounted) {
      setState(() => _photoPath = croppedPath);
    }
  }

  Future<void> _pickDate() async {
    final init = DateTime.tryParse(_dateCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _dateCtrl.text = AppDateUtils.toIsoDate(picked));
    }
  }

  void _saveAndClose() {
    final name = _designCtrl.text.trim();
    if (name.isEmpty) {
      AppSnackbar.error(context, 'Design No. enter karein.');
      return;
    }
    double buyTot = 0;
    double sellTot = 0;
    final items = <Map<String, String>>[];
    for (final r in _rows) {
      buyTot += _val(r.bAvg) * _val(r.bRate);
      sellTot += _val(r.sAvg) * _val(r.sRate);
      items.add({
        'label': r.label.text.trim(),
        'bAvg': r.bAvg.text.trim(),
        'bRate': r.bRate.text.trim(),
        'sAvg': r.sAvg.text.trim(),
        'sRate': r.sRate.text.trim(),
      });
    }
    Navigator.of(context).pop((
      action: 'save',
      data: <String, dynamic>{
        'design': name,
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
        'rows': items,
      },
    ));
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
    final marginPct = buyingTotal > 0 ? (profitBuy / buyingTotal) * 100 : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(_designCtrl.text.trim().isEmpty ? 'New Design Costing' : _designCtrl.text.trim()),
        actions: [
          if (widget.initialDesign != null)
            IconButton(
              tooltip: 'Delete Design',
              icon: const Icon(Icons.delete_outline, color: AppColors.loss),
              onPressed: () async {
                final ok = await AppConfirmDialog.show(
                  context,
                  title: 'Delete Design?',
                  message: 'Delete "${_designCtrl.text}" from saved costings?',
                  confirmLabel: 'Delete',
                  destructive: true,
                );
                if (ok && context.mounted) {
                  Navigator.of(context).pop((action: 'delete', data: null));
                }
              },
            ),
        ],
      ),
      body: AppPageContainer(
        title: _designCtrl.text.trim().isEmpty ? 'New Design Costing' : 'Design: ${_designCtrl.text.trim()}',
        subtitle: 'Complete Photo, Fabric Details & Buying vs Selling Costing',
        maxWidth: 1350,
        actions: [
          AppSecondaryButton(
            label: 'Copy Summary',
            icon: Icons.copy_outlined,
            onPressed: () async {
              final sb = StringBuffer()
                ..writeln('*OM MAVTAR — DESIGN COSTING*')
                ..writeln('Design: *${_designCtrl.text.trim()}*  |  Date: ${_dateCtrl.text.trim()}')
                ..writeln('Panno: ${_pannoCtrl.text.trim()}  |  WSP: *₹${wsp.toStringAsFixed(0)}*');
              if (_topFabCtrl.text.trim().isNotEmpty || _topLenCtrl.text.trim().isNotEmpty) {
                sb.writeln('Top: ${_topFabCtrl.text.trim()} (Len: ${_topLenCtrl.text.trim()})');
              }
              if (_botFabCtrl.text.trim().isNotEmpty || _botLenCtrl.text.trim().isNotEmpty) {
                sb.writeln('Bottom: ${_botFabCtrl.text.trim()} (Len: ${_botLenCtrl.text.trim()})');
              }
              if (_dupFabCtrl.text.trim().isNotEmpty || _dupLenCtrl.text.trim().isNotEmpty) {
                sb.writeln('Dupatta: ${_dupFabCtrl.text.trim()} (Len: ${_dupLenCtrl.text.trim()})');
              }
              if (_colorsCtrl.text.trim().isNotEmpty) {
                sb.writeln('Colors: ${_colorsCtrl.text.trim()}');
              }
              sb.writeln('\n*BUYING COSTING:*');
              for (final r in _rows) {
                final ba = _val(r.bAvg);
                final br = _val(r.bRate);
                final bt = ba * br;
                sb.writeln('• ${r.label.text.trim()}: ${ba.toStringAsFixed(2)} × ₹${br.toStringAsFixed(2)} = *₹${bt.toStringAsFixed(2)}*');
              }
              sb.writeln('*BUYING TOTAL: ₹${buyingTotal.toStringAsFixed(2)}*');
              sb.writeln('\n*SELLING COSTING:*');
              for (final r in _rows) {
                final sa = _val(r.sAvg);
                final sr = _val(r.sRate);
                final st = sa * sr;
                sb.writeln('• ${r.label.text.trim()}: ${sa.toStringAsFixed(2)} × ₹${sr.toStringAsFixed(2)} = *₹${st.toStringAsFixed(2)}*');
              }
              sb.writeln('*SELLING TOTAL: ₹${sellingTotal.toStringAsFixed(2)}*');
              sb.writeln('\n*Net Margin (vs Buying): ₹${profitBuy.toStringAsFixed(2)} (${marginPct.toStringAsFixed(1)}%)*');
              await Clipboard.setData(ClipboardData(text: sb.toString().trim()));
              if (context.mounted) AppSnackbar.success(context, 'Full Design Costing copied!');
            },
          ),
          AppPrimaryButton(
            label: 'Save Design',
            icon: Icons.save_outlined,
            onPressed: _saveAndClose,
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
                subtitle: _dateCtrl.text,
                accentColor: AppColors.profit,
                icon: Icons.shopping_cart_outlined,
              ),
              SummaryCard(
                title: 'SELLING Total',
                value: '₹${sellingTotal.toStringAsFixed(2)}',
                subtitle: 'Quoted cost',
                accentColor: AppColors.info,
                icon: Icons.sell_outlined,
              ),
              SummaryCard(
                title: 'WSP',
                value: '₹${wsp.toStringAsFixed(0)}',
                subtitle: 'Wholesale price',
                accentColor: AppColors.warning,
                icon: Icons.currency_rupee_outlined,
              ),
              SummaryCard(
                title: 'Net Margin (vs Buy)',
                value: '₹${profitBuy.toStringAsFixed(2)}',
                subtitle: '${marginPct.toStringAsFixed(1)}% markup',
                accentColor: profitBuy >= 0 ? AppColors.profit : AppColors.loss,
                icon: Icons.trending_up_outlined,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppSectionCard(
            title: 'Design Photo & Details',
            icon: Icons.image_outlined,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: (_photoPath != null && File(_photoPath!).existsSync())
                          ? () => AppPhotoPreviewScreen.show(
                                context,
                                imagePath: _photoPath!,
                                title: _designCtrl.text.trim().isEmpty
                                    ? 'Design Photo'
                                    : _designCtrl.text.trim(),
                              )
                          : _pickPhoto,
                      child: Stack(
                        children: [
                          Container(
                            width: 170,
                            height: 210,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Theme.of(context).dividerColor),
                              color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                            ),
                            child: (_photoPath != null && File(_photoPath!).existsSync())
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(9),
                                    child: Image.file(
                                      File(_photoPath!),
                                      fit: BoxFit.cover,
                                      alignment: Alignment.topCenter,
                                    ),
                                  )
                                : const Center(child: Icon(Icons.image_outlined, size: 42)),
                          ),
                          if (_photoPath != null && File(_photoPath!).existsSync())
                            Positioned(
                              right: 6,
                              bottom: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.zoom_in, size: 13, color: Colors.white),
                                    SizedBox(width: 3),
                                    Text('Zoom', style: TextStyle(fontSize: 10, color: Colors.white)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    AppSecondaryButton(
                      label: _photoPath == null ? 'Add Photo' : 'Crop / Change',
                      icon: Icons.crop_rotate_outlined,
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
                        label: 'Date',
                        controller: _dateCtrl,
                        readOnly: true,
                        prefixIcon: Icons.calendar_today_outlined,
                        onTap: _pickDate,
                      ),
                      AppTextField(label: 'Panno', controller: _pannoCtrl),
                      AppTextField(label: 'WSP (₹)', controller: _wspCtrl, keyboardType: TextInputType.number, onChanged: (_) => setState(() {})),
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
            actions: [
              AppSecondaryButton(
                label: 'Add Row',
                icon: Icons.add,
                onPressed: () {
                  setState(() {
                    _rows.add((
                      label: TextEditingController(text: 'Extra'),
                      bAvg: TextEditingController(text: '1'),
                      bRate: TextEditingController(text: '0'),
                      sAvg: TextEditingController(text: '1'),
                      sRate: TextEditingController(text: '0'),
                    ));
                  });
                },
              ),
            ],
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 18,
                horizontalMargin: 10,
                headingRowHeight: 40,
                dataRowMinHeight: 44,
                dataRowMaxHeight: 48,
                columns: const [
                  DataColumn(label: Text('Item', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Buy Avg', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Buy Rate', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Buy Total', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Sell Avg', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Sell Rate', style: TextStyle(fontWeight: FontWeight.w700))),
                  DataColumn(label: Text('Sell Total', style: TextStyle(fontWeight: FontWeight.w700))),
                ],
                rows: _rows.map((r) {
                  final bt = _val(r.bAvg) * _val(r.bRate);
                  final st = _val(r.sAvg) * _val(r.sRate);
                  return DataRow(
                    cells: [
                      DataCell(SizedBox(
                        width: 155,
                        child: TextField(
                          controller: r.label,
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                        ),
                      )),
                      DataCell(SizedBox(
                        width: 72,
                        child: TextField(
                          controller: r.bAvg,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                          onChanged: (_) => setState(() {}),
                        ),
                      )),
                      DataCell(SizedBox(
                        width: 78,
                        child: TextField(
                          controller: r.bRate,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                          onChanged: (_) => setState(() {}),
                        ),
                      )),
                      DataCell(Text('₹${bt.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(SizedBox(
                        width: 72,
                        child: TextField(
                          controller: r.sAvg,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                          onChanged: (_) => setState(() {}),
                        ),
                      )),
                      DataCell(SizedBox(
                        width: 78,
                        child: TextField(
                          controller: r.sRate,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                          onChanged: (_) => setState(() {}),
                        ),
                      )),
                      DataCell(Text('₹${st.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
