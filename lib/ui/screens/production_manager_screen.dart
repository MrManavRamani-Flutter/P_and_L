import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../services/export/pdf_production_reports_service.dart';
import '../../services/production/production_manager_service.dart';
import '../widgets/widgets.dart';
import 'checking_press_tab.dart';
import 'party_khata_tab.dart';

/// Fully upgraded **Production Manager** module (100% compatible with
/// `Production Manager.html` `pm2` JSON schema & Google Drive backup/merge).
///
/// Features:
/// - Home Dashboard with KPIs, Fabric Value, Quick Actions, Stage-wise Workload & Pending Alerts
/// - Fabric Stock: Search, Add/Edit/Delete, TP breakdown, Used/Damaged/Available m, Replacement m, Value (₹)
/// - Planning: Multi-design plans, Main/Dupatta/Inner fabrics, live Meter Requirement vs Available, Edit/Delete, 1-click Move to Job Work
/// - Job Work: Search, Process & Status filters, Add/Edit/Delete, Receive with Lot History & Fabric Return (m), Auto-Close, Close/Reopen
/// - Return / Damage: Search, Fabric & Status filters, Add/Edit/Delete, 1-tap Pending ↔ Settled toggle
/// - Import & Export JSON Backup (safe replace confirmation)
class ProductionManagerScreen extends StatefulWidget {
  const ProductionManagerScreen({super.key});

  @override
  State<ProductionManagerScreen> createState() => _ProductionManagerScreenState();
}

class _ProductionManagerScreenState extends State<ProductionManagerScreen> {
  static const List<String> _stages = [
    'Embroidery',
    'Dyeing',
    'Stitching',
    'Press',
    'Checking',
    'Cutting',
    'Silai',
    'Job Work',
  ];
  static const List<String> _parts = [
    'Full Suit',
    'Front',
    'Back',
    'Sleeve',
    'Bottom',
    'Dupatta',
    'Inner',
    'Other',
  ];

  final _svc = ProductionManagerService.instance;
  Map<String, dynamic> _state = ProductionManagerService.instance.emptyState();
  bool _loading = true;

  // Filters & search state per tab
  String _fabSearch = '';
  String _planSearch = '';
  String _jobSearch = '';
  String _jobStageFilter = 'All';
  String _jobStatusFilter = 'All'; // All | Open | Closed
  String _damSearch = '';
  dynamic _damFabFilter;
  String _damStatusFilter = 'All'; // All | Pending | Settled
  DatePeriodSelection _homePeriod = DatePeriodSelection.fromPreset(DatePeriodPreset.allTime);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await _svc.loadState();
    if (!mounted) return;
    setState(() {
      _state = s;
      _loading = false;
    });
  }

  Future<void> _save(String action, String summary) async {
    await _svc.saveState(_state, action: action, summary: summary);
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> _list(String key) {
    final raw = (_state[key] as List?) ?? const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  String _fabricName(dynamic id) {
    if (id == null || '$id'.isEmpty) return '—';
    final target = '$id';
    for (final f in _list('fabrics')) {
      if ('${f['id']}' == target) return '${f['name'] ?? 'Fabric'}';
    }
    return '—';
  }

  Map<String, dynamic>? _findFabric(dynamic id) {
    if (id == null || '$id'.isEmpty) return null;
    final target = '$id';
    for (final f in _list('fabrics')) {
      if ('${f['id']}' == target) return f;
    }
    return null;
  }

  Future<void> _saveReportPdf(
    Future<Uint8List> Function() buildBytes,
    String fileName,
  ) async {
    try {
      final fabrics = _list('fabrics');
      final plans = _list('plans');
      final jobs = _list('jobs');
      final damages = _list('damages');

      final lower = fileName.toLowerCase();
      final selected = await AppExportPreviewDialog.show(
        context,
        title: 'PDF Preview — $fileName',
        exportButtonLabel: 'Save PDF',
        fields: const [
          ExportFieldOption(key: 'header', label: 'Header & Metadata'),
          ExportFieldOption(key: 'main', label: 'Main Data Table'),
          ExportFieldOption(key: 'totals', label: 'Totals & Summary'),
          ExportFieldOption(key: 'sign', label: 'Sign & Stamp'),
        ],
        buildPreview: (enabled) {
          if (lower.contains('fabric-report')) {
            final usage = _svc.computeAllFabricUsage(_state);
            return ExportPreviewTableData(
              subtitle: 'OM MAVTAR Fabric Report • ${fabrics.length} fabrics',
              headers: ['Fabric', 'Party', 'Date', 'Total m', 'Used m', 'Dam m', 'Avail m'],
              rows: fabrics.map((f) {
                final id = '${f['id']}';
                final t = _svc.fabricTotalMeters(f);
                final u = usage[id]?.used ?? 0;
                final d = usage[id]?.damaged ?? 0;
                final av = _svc.n2(t - u - d);
                return ['${f['name']}', '${f['party']}', '${f['date']}', '$t', '$u', '$d', '$av'];
              }).toList(),
              footerSummary: enabled.contains('totals')
                  ? 'Total Fabrics: ${fabrics.length} rolls'
                  : null,
            );
          }
          if (lower.contains('fabric-return')) {
            return ExportPreviewTableData(
              subtitle: 'Damaged Fabric & Return Report • ${damages.length} entries',
              headers: ['Challan', 'Date', 'Fabric', 'Party', 'Meters', 'Reason', 'Status'],
              rows: damages.map((d) => [
                '#${d['cn'] ?? '-'}',
                '${d['d'] ?? d['date'] ?? ''}',
                _fabricName(d['fab']),
                '${d['party'] ?? ''}',
                '${d['m'] ?? 0}',
                '${d['reason'] ?? ''}',
                '${d['st'] ?? d['status'] ?? 'Pending'}',
              ]).toList(),
              footerSummary: enabled.contains('totals')
                  ? 'Total Entries: ${damages.length}'
                  : null,
            );
          }
          if (lower.contains('warehouse')) {
            final wh = jobs.where((j) {
              final st = '${j['stage'] ?? ''}'.toLowerCase();
              return (st == 'embroidery' || st == 'dyeing') && _svc.jobReceivedPcs(j) > 0;
            }).toList();
            return ExportPreviewTableData(
              subtitle: 'At Warehouse Report • ${wh.length} items waiting for Stitching',
              headers: ['Program', 'Process', 'Part', 'At Warehouse Pcs', 'Waiting For'],
              rows: wh.map((j) => [
                '#${j['plan'] ?? ''}',
                '${j['stage']} received',
                '${j['part'] ?? ''}',
                _svc.jobReceivedPcs(j).toStringAsFixed(0),
                'Stitching',
              ]).toList(),
            );
          }
          if (lower.contains('short')) {
            return ExportPreviewTableData(
              subtitle: 'Short Pcs & Fabric Pending Report',
              headers: ['Challan', 'Plan', 'Party', 'Process', 'Sent', 'Recd', 'Short', 'Pend'],
              rows: jobs.map((j) => [
                '#${j['ch']}',
                '#${j['plan']}',
                '${j['vendor'] ?? j['party'] ?? ''}',
                '${j['stage']}',
                '${j['pcs']}',
                _svc.jobReceivedPcs(j).toStringAsFixed(0),
                _svc.jobShortPcs(j).toStringAsFixed(0),
                _svc.jobPendingPcs(j).toStringAsFixed(0),
              ]).toList(),
            );
          }
          if (lower.contains('production-') || lower.contains('program-')) {
            return ExportPreviewTableData(
              subtitle: 'Program / Production Report • ${plans.length} plans • ${jobs.length} challans',
              headers: ['Challan', 'Plan', 'Process', 'Part', 'Party', 'Sent', 'Recd', 'Pend'],
              rows: jobs.map((j) => [
                '#${j['ch']}',
                '#${j['plan']}',
                '${j['stage']}',
                '${j['part']}',
                '${j['vendor'] ?? j['party'] ?? ''}',
                '${j['pcs']}',
                _svc.jobReceivedPcs(j).toStringAsFixed(0),
                _svc.jobPendingPcs(j).toStringAsFixed(0),
              ]).toList(),
            );
          }
          return ExportPreviewTableData(
            subtitle: 'Challan / Report Preview — $fileName',
            headers: ['Challan', 'Plan', 'Process', 'Part', 'Party', 'Pcs', 'Meters', 'Recd'],
            rows: jobs.map((j) => [
              '#${j['ch']}',
              '#${j['plan']}',
              '${j['stage']}',
              '${j['part']}',
              '${j['vendor'] ?? j['party'] ?? ''}',
              '${j['pcs']}',
              '${j['m'] ?? 0}',
              _svc.jobReceivedPcs(j).toStringAsFixed(0),
            ]).toList(),
          );
        },
      );
      if (selected == null) return;

      final bytes = await buildBytes();
      final saved = await PdfProductionReportsService.instance.savePdfBytes(bytes, fileName);
      if (saved != null && mounted) {
        AppSnackbar.success(context, 'Saved PDF: $saved');
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'PDF failed: $e');
    }
  }

  Future<bool> _confirmDelete(String title, String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.loss),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _exportExcelWithPreview() async {
    try {
      final fabrics = _list('fabrics');
      final plans = _list('plans');
      final jobs = _list('jobs');
      final damages = _list('damages');

      final selected = await AppExportPreviewDialog.show(
        context,
        title: 'Preview Production Excel Export (.xlsx)',
        exportButtonLabel: 'Save Excel (.xlsx)',
        fields: const [
          ExportFieldOption(key: 'fabrics', label: 'Fabrics Sheet'),
          ExportFieldOption(key: 'plans', label: 'Plans Sheet'),
          ExportFieldOption(key: 'jobs', label: 'Job Work Sheet'),
          ExportFieldOption(key: 'damages', label: 'Return & Damage Sheet'),
        ],
        buildPreview: (enabled) {
          final rows = <List<String>>[];
          if (enabled.contains('fabrics')) {
            for (final f in fabrics.take(25)) {
              rows.add(['Fabrics', '${f['name']}', '${f['party']}', '${_svc.fabricTotalMeters(f)} m', '${f['date']}']);
            }
          }
          if (enabled.contains('plans')) {
            for (final p in plans.take(25)) {
              rows.add(['Plans', 'Plan #${p['no']}', _fabricName(p['fab']), '${_svc.planTotalPcs(p).toStringAsFixed(0)} pcs', '${p['date']}']);
            }
          }
          if (enabled.contains('jobs')) {
            for (final j in jobs.take(25)) {
              rows.add(['Job Work', '#${j['ch']} (${j['stage']})', '${j['vendor'] ?? j['party'] ?? ''}', '${j['pcs']} pcs', '${j['date']}']);
            }
          }
          if (enabled.contains('damages')) {
            for (final d in damages.take(25)) {
              rows.add(['Return/Damage', '#${d['cn'] ?? '-'}', _fabricName(d['fab']), '${d['m']} m', '${d['st'] ?? d['status'] ?? ''}']);
            }
          }
          return ExportPreviewTableData(
            subtitle: 'Select sheets to include in Excel workbook (${enabled.length} sheet(s) selected)',
            headers: ['Sheet', 'Item / No.', 'Party / Fabric', 'Qty / Meters', 'Date / Status'],
            rows: rows,
            footerSummary: 'Summary: ${fabrics.length} Fabrics • ${plans.length} Plans • ${jobs.length} Jobs • ${damages.length} Damages',
          );
        },
      );
      if (selected == null) return;

      final dateStr = AppDateUtils.toIsoDate(DateTime.now());
      final fileName = 'OM_MAVTAR_Production_$dateStr.xlsx';
      final loc = await getSaveLocation(
        suggestedName: fileName,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Excel Workbook', extensions: ['xlsx']),
        ],
      );
      if (loc == null) return;
      final bytes = _svc.exportToExcelBytes(_state, includedSheets: selected.enabledFields);
      final xfile = XFile.fromData(
        bytes,
        name: fileName,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      await xfile.saveTo(loc.path);
      if (mounted) AppSnackbar.success(context, 'Exported Excel: $fileName');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Excel export failed: $e');
    }
  }

  Future<void> _importExcelOrBackup() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Production Excel / Backup', extensions: ['xlsx', 'json']),
      ],
    );
    if (file == null) return;
    try {
      Map<String, dynamic> nextState;
      if (file.name.toLowerCase().endsWith('.xlsx')) {
        final bytes = await file.readAsBytes();
        nextState = _svc.importFromExcelBytes(bytes);
      } else {
        final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        if (raw['fabrics'] is! List || raw['plans'] is! List || raw['jobs'] is! List) {
          if (mounted) AppSnackbar.error(context, 'Invalid Production backup file.');
          return;
        }
        nextState = _svc.normalizeState(raw);
      }

      final hasExisting = _list('fabrics').isNotEmpty || _list('plans').isNotEmpty || _list('jobs').isNotEmpty;
      if (hasExisting && mounted) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Replace Production Data?'),
            content: Text(
              'Importing "${file.name}" will replace current Fabrics (${_list('fabrics').length}), '
              'Plans (${_list('plans').length}) & Jobs (${_list('jobs').length}) with:\n\n'
              '• Fabrics: ${(nextState['fabrics'] as List).length}\n'
              '• Plans: ${(nextState['plans'] as List).length}\n'
              '• Jobs: ${(nextState['jobs'] as List).length}\n'
              '• Damages: ${((nextState['damages'] as List?) ?? const []).length}',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Replace & Import')),
            ],
          ),
        );
        if (ok != true) return;
      }
      _state = nextState;
      await _save('CREATE', 'Imported Production data (${file.name})');
      if (mounted) AppSnackbar.success(context, 'Imported "${file.name}" successfully!');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Import failed: $e');
    }
  }

  List<double> _parseTps(String text) {
    return text
        .split(RegExp(r'[,\n\s]+'))
        .map((e) => double.tryParse(e.trim()) ?? 0)
        .where((v) => v > 0)
        .toList();
  }

  // --- FABRIC ADD / EDIT ---
  Future<void> _openFabricDialog({int? editIndex}) async {
    final fabrics = _list('fabrics');
    final existing = editIndex != null ? fabrics[editIndex] : null;
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final partyCtrl = TextEditingController(text: '${existing?['party'] ?? ''}');
    final existingTps = ((existing?['tps'] as List?) ?? const [])
        .map((e) => (e as num?)?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .join(', ');
    final tpsCtrl = TextEditingController(text: existingTps.isEmpty ? '100' : existingTps);
    final rateCtrl = TextEditingController(text: '${existing?['rate'] ?? 0}');
    final replCtrl = TextEditingController(text: '${existing?['repl'] ?? 0}');
    final dateCtrl = TextEditingController(
      text: '${existing?['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}',
    );
    String? errorMsg;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) {
            final tps = _parseTps(tpsCtrl.text);
            final totalM = _svc.n2(tps.fold<double>(0, (s, v) => s + v));
            final rate = double.tryParse(rateCtrl.text.trim()) ?? 0;
            final repl = double.tryParse(replCtrl.text.trim()) ?? 0;
            final val = _svc.n2((totalM + repl) * rate);

            return AlertDialog(
              title: Text(existing == null ? 'Add Fabric Roll / TP' : 'Edit Fabric — ${existing['name']}'),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppTextField(label: 'Fabric Name *', controller: nameCtrl),
                      const SizedBox(height: 10),
                      AppTextField(label: 'Supplier / Party', controller: partyCtrl),
                      const SizedBox(height: 10),
                      AppTextField(
                        label: 'TPs Meters (comma separated) *',
                        hint: 'e.g. 120, 85.5, 95',
                        controller: tpsCtrl,
                        onChanged: (_) => setD(() => errorMsg = null),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: AppTextField(
                            label: 'Rate (₹/m)',
                            controller: rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Replacement (m)',
                            hint: '0',
                            controller: replCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      AppTextField(label: 'Purchase Date (YYYY-MM-DD)', controller: dateCtrl),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.info.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                          border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          'Preview: ${tps.length} TP(s) • Total ${totalM} m'
                          '${repl > 0 ? " + $repl m repl" : ""}'
                          ' • Est. Value ₹${val.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (errorMsg != null) ...[
                        const SizedBox(height: 8),
                        Text(errorMsg!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    if (nameCtrl.text.trim().isEmpty) {
                      setD(() => errorMsg = 'Fabric Name required hai.');
                      return;
                    }
                    if (_parseTps(tpsCtrl.text).isEmpty) {
                      setD(() => errorMsg = 'Kam se kam ek valid meter value daalein.');
                      return;
                    }
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(existing == null ? 'Save Fabric' : 'Update'),
                ),
              ],
            );
          },
        ),
      );
      if (ok != true) return;
      final name = nameCtrl.text.trim();
      final tps = _parseTps(tpsCtrl.text);
      final record = <String, dynamic>{
        'id': existing?['id'] ?? DateTime.now().millisecondsSinceEpoch,
        'name': name,
        'party': partyCtrl.text.trim(),
        'tps': tps,
        'rate': double.tryParse(rateCtrl.text.trim()) ?? 0,
        'date': dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
        'repl': double.tryParse(replCtrl.text.trim()) ?? 0,
      };
      if (editIndex != null) {
        fabrics[editIndex] = record;
        _state['fabrics'] = fabrics;
        await _save('UPDATE', 'Updated Fabric: $name (${tps.join("+")} m)');
      } else {
        fabrics.add(record);
        _state['fabrics'] = fabrics;
        await _save('CREATE', 'Added Fabric: $name (${tps.join("+")} m)');
      }
    } finally {
      nameCtrl.dispose();
      partyCtrl.dispose();
      tpsCtrl.dispose();
      rateCtrl.dispose();
      replCtrl.dispose();
      dateCtrl.dispose();
    }
  }

  Future<void> _deleteFabric(int index) async {
    final fabrics = _list('fabrics');
    final f = fabrics[index];
    final ok = await _confirmDelete(
      'Delete Fabric?',
      'Remove "${f['name']}" (${_svc.fabricTotalMeters(f)} m)? Existing plans/jobs referencing this ID will show "—".',
    );
    if (!ok) return;
    fabrics.removeAt(index);
    _state['fabrics'] = fabrics;
    await _save('DELETE', 'Deleted Fabric: ${f['name']}');
  }

  // --- PLAN ADD / EDIT (MULTI-DESIGN + DUPATTA / INNER FABRIC + LIVE CHECK) ---
  Future<void> _openPlanDialog({int? editIndex}) async {
    final fabrics = _list('fabrics');
    final plans = _list('plans');
    final existing = editIndex != null ? plans[editIndex] : null;
    final planNo = (existing?['no'] as num?)?.toInt() ?? _svc.nextPlanNo(_state);

    dynamic selectedFab = existing?['fab'] ?? (fabrics.isNotEmpty ? fabrics.first['id'] : null);
    dynamic selectedDfab = existing?['dfab'];
    dynamic selectedIfab = existing?['ifab'];

    final frontCtrl = TextEditingController(text: '${existing?['f'] ?? 1}');
    final backCtrl = TextEditingController(text: '${existing?['b'] ?? 1}');
    final sleeveCtrl = TextEditingController(text: '${existing?['s'] ?? 0.5}');
    final bottomCtrl = TextEditingController(text: '${existing?['bt'] ?? 2}');
    final dupCtrl = TextEditingController(text: '${existing?['d'] ?? 2.25}');
    final innerCtrl = TextEditingController(text: '${existing?['inr'] ?? 0}');
    final dateCtrl = TextEditingController(
      text: '${existing?['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}',
    );

    final existingDesigns = ((existing?['designs'] as List?) ?? const []).whereType<Map>().toList();
    final designNoCtrls = <TextEditingController>[];
    final designPcsCtrls = <TextEditingController>[];
    if (existingDesigns.isEmpty) {
      designNoCtrls.add(TextEditingController());
      designPcsCtrls.add(TextEditingController(text: '100'));
    } else {
      for (final d in existingDesigns) {
        designNoCtrls.add(TextEditingController(text: '${d['no'] ?? ''}'));
        designPcsCtrls.add(TextEditingController(text: '${d['pcs'] ?? 0}'));
      }
    }
    String? errorMsg;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) {
            final perPc = (double.tryParse(frontCtrl.text) ?? 0) +
                (double.tryParse(backCtrl.text) ?? 0) +
                (double.tryParse(sleeveCtrl.text) ?? 0) +
                (double.tryParse(bottomCtrl.text) ?? 0) +
                (double.tryParse(dupCtrl.text) ?? 0) +
                (double.tryParse(innerCtrl.text) ?? 0);
            final totalPcs = designPcsCtrls.fold<double>(
              0,
              (s, c) => s + (double.tryParse(c.text.trim()) ?? 0),
            );
            final reqM = _svc.n2(totalPcs * perPc);
            final fabMap = _findFabric(selectedFab);
            final availM = fabMap != null ? _svc.fabricAvailableMeters(_state, fabMap) : 0.0;
            final short = fabMap != null && reqM > availM;

            return AlertDialog(
              title: Text(existing == null ? 'New Production Plan #$planNo' : 'Edit Plan #$planNo'),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppTextField(label: 'Plan Date (YYYY-MM-DD)', controller: dateCtrl),
                      const SizedBox(height: 10),
                      if (fabrics.isNotEmpty) ...[
                        AppDropdownField<dynamic>(
                          label: 'Main Fabric',
                          value: selectedFab,
                          items: fabrics
                              .map((f) => DropdownMenuItem<dynamic>(
                                    value: f['id'],
                                    child: Text('${f['name']} (${_svc.fabricAvailableMeters(_state, f)} m avail)'),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() => selectedFab = v),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                            child: AppDropdownField<dynamic>(
                              label: 'Dupatta Fabric (opt)',
                              value: selectedDfab,
                              items: [
                                const DropdownMenuItem<dynamic>(value: null, child: Text('Same / None')),
                                ...fabrics.map((f) => DropdownMenuItem<dynamic>(
                                      value: f['id'],
                                      child: Text('${f['name']}'),
                                    )),
                              ],
                              onChanged: (v) => setD(() => selectedDfab = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: AppDropdownField<dynamic>(
                              label: 'Inner Fabric (opt)',
                              value: selectedIfab,
                              items: [
                                const DropdownMenuItem<dynamic>(value: null, child: Text('Same / None')),
                                ...fabrics.map((f) => DropdownMenuItem<dynamic>(
                                      value: f['id'],
                                      child: Text('${f['name']}'),
                                    )),
                              ],
                              onChanged: (v) => setD(() => selectedIfab = v),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 12),
                      ],
                      const Text('Designs & Planned Pcs', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 6),
                      ...List.generate(designNoCtrls.length, (i) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: AppTextField(
                                  label: 'Design #${i + 1} *',
                                  controller: designNoCtrls[i],
                                  onChanged: (_) => setD(() => errorMsg = null),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: AppTextField(
                                  label: 'Pcs *',
                                  controller: designPcsCtrls[i],
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setD(() {}),
                                ),
                              ),
                              if (designNoCtrls.length > 1)
                                IconButton(
                                  tooltip: 'Remove design',
                                  icon: const Icon(Icons.close, size: 18, color: AppColors.loss),
                                  onPressed: () {
                                    setD(() {
                                      designNoCtrls.removeAt(i).dispose();
                                      designPcsCtrls.removeAt(i).dispose();
                                    });
                                  },
                                ),
                            ],
                          ),
                        );
                      }),
                      TextButton.icon(
                        onPressed: () => setD(() {
                          designNoCtrls.add(TextEditingController());
                          designPcsCtrls.add(TextEditingController(text: '50'));
                        }),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Another Design'),
                      ),
                      const SizedBox(height: 8),
                      const Text('Meters / Piece Consumption', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: AppTextField(
                            label: 'Front m',
                            controller: frontCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Back m',
                            controller: backCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Sleeve m',
                            controller: sleeveCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: AppTextField(
                            label: 'Bottom m',
                            controller: bottomCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Dupatta m',
                            controller: dupCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Inner m',
                            controller: innerCtrl,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (short ? AppColors.warning : AppColors.profit).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                          border: Border.all(
                            color: (short ? AppColors.warning : AppColors.profit).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          'Total: ${totalPcs.toStringAsFixed(0)} pcs × ${_svc.n2(perPc)} m/pc = $reqM m needed'
                          '${fabMap != null ? "  •  Available: $availM m${short ? " (SHORT by ${_svc.n2(reqM - availM)} m!)" : " (OK)"}" : ""}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (errorMsg != null) ...[
                        const SizedBox(height: 8),
                        Text(errorMsg!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () {
                    final hasValid = List.generate(designNoCtrls.length, (i) {
                      return designNoCtrls[i].text.trim().isNotEmpty &&
                          (double.tryParse(designPcsCtrls[i].text.trim()) ?? 0) > 0;
                    }).any((v) => v);
                    if (!hasValid) {
                      setD(() => errorMsg = 'Kam se kam ek Design No. aur valid Pcs daalein.');
                      return;
                    }
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(existing == null ? 'Create Plan' : 'Update Plan'),
                ),
              ],
            );
          },
        ),
      );
      if (ok != true) return;
      final designs = <Map<String, dynamic>>[];
      for (var i = 0; i < designNoCtrls.length; i++) {
        final dno = designNoCtrls[i].text.trim();
        final pcs = double.tryParse(designPcsCtrls[i].text.trim()) ?? 0;
        if (dno.isNotEmpty && pcs > 0) designs.add({'no': dno, 'pcs': pcs});
      }
      final record = <String, dynamic>{
        'no': planNo,
        'date': dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
        'fab': selectedFab,
        'dfab': selectedDfab,
        'ifab': selectedIfab,
        'f': double.tryParse(frontCtrl.text) ?? 0,
        'b': double.tryParse(backCtrl.text) ?? 0,
        's': double.tryParse(sleeveCtrl.text) ?? 0,
        'bt': double.tryParse(bottomCtrl.text) ?? 0,
        'd': double.tryParse(dupCtrl.text) ?? 0,
        'inr': double.tryParse(innerCtrl.text) ?? 0,
        'designs': designs,
      };
      if (editIndex != null) {
        plans[editIndex] = record;
        _state['plans'] = plans;
        await _save('UPDATE', 'Updated Production Plan #$planNo (${designs.length} designs)');
      } else {
        plans.add(record);
        _state['plans'] = plans;
        await _save('CREATE', 'Created Production Plan #$planNo (${designs.length} designs)');
      }
    } finally {
      frontCtrl.dispose();
      backCtrl.dispose();
      sleeveCtrl.dispose();
      bottomCtrl.dispose();
      dupCtrl.dispose();
      innerCtrl.dispose();
      dateCtrl.dispose();
      for (final c in designNoCtrls) {
        c.dispose();
      }
      for (final c in designPcsCtrls) {
        c.dispose();
      }
    }
  }

  Future<void> _deletePlan(int index) async {
    final plans = _list('plans');
    final p = plans[index];
    final ok = await _confirmDelete(
      'Delete Plan #${p['no']}?',
      'Remove this plan? Linked job challans will remain untouched.',
    );
    if (!ok) return;
    plans.removeAt(index);
    _state['plans'] = plans;
    await _save('DELETE', 'Deleted Production Plan #${p['no']}');
  }

  // --- JOB WORK ADD / EDIT ---
  Future<void> _openJobWorkDialog({int? editIndex, int? presetPlanNo}) async {
    final jobs = _list('jobs');
    final plans = _list('plans');
    final existing = editIndex != null ? jobs[editIndex] : null;
    int selectedPlan = (existing?['plan'] as num?)?.toInt() ?? presetPlanNo ?? 0;
    String selectedStage = '${existing?['stage'] ?? 'Embroidery'}';
    if (!_stages.contains(selectedStage)) selectedStage = 'Job Work';
    String selectedPart = '${existing?['part'] ?? 'Front'}';
    if (!_parts.contains(selectedPart)) selectedPart = 'Other';

    final partyCtrl = TextEditingController(text: '${existing?['party'] ?? ''}');
    final pcsCtrl = TextEditingController(text: '${existing?['pcs'] ?? 50}');
    final metersCtrl = TextEditingController(text: '${existing?['m'] ?? 0}');
    final dateCtrl = TextEditingController(
      text: '${existing?['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}',
    );
    final noteCtrl = TextEditingController(text: '${existing?['note'] ?? ''}');
    String? errorMsg;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(existing == null ? 'Give Job Work Challan' : 'Edit Challan #${existing['ch']}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (plans.isNotEmpty) ...[
                      AppDropdownField<int>(
                        label: 'Linked Plan (Optional)',
                        value: plans.any((p) => (p['no'] as num?)?.toInt() == selectedPlan) ? selectedPlan : 0,
                        items: [
                          const DropdownMenuItem<int>(value: 0, child: Text('None / Direct Job Work')),
                          ...plans.map((p) {
                            final no = (p['no'] as num?)?.toInt() ?? 0;
                            return DropdownMenuItem<int>(
                              value: no,
                              child: Text('Plan #$no — ${_fabricName(p['fab'])} (${_svc.planTotalPcs(p).toStringAsFixed(0)} pcs)'),
                            );
                          }),
                        ],
                        onChanged: (v) => setD(() => selectedPlan = v ?? 0),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(children: [
                      Expanded(
                        child: AppDropdownField<String>(
                          label: 'Process / Stage',
                          value: selectedStage,
                          items: _stages.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                          onChanged: (v) => setD(() => selectedStage = v ?? 'Embroidery'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppDropdownField<String>(
                          label: 'Part / Component',
                          value: selectedPart,
                          items: _parts.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                          onChanged: (v) => setD(() => selectedPart = v ?? 'Front'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(
                      label: 'Party Name *',
                      controller: partyCtrl,
                      onChanged: (_) => setD(() => errorMsg = null),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Sent Pcs *',
                          controller: pcsCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setD(() => errorMsg = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppTextField(
                          label: 'Meters Sent',
                          controller: metersCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Given Date (YYYY-MM-DD)', controller: dateCtrl),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Note / Remark', controller: noteCtrl),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(errorMsg!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (partyCtrl.text.trim().isEmpty) {
                    setD(() => errorMsg = 'Party Name required hai.');
                    return;
                  }
                  if ((double.tryParse(pcsCtrl.text.trim()) ?? 0) <= 0) {
                    setD(() => errorMsg = 'Sent Pcs 0 se zyada hona chahiye.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: Text(existing == null ? 'Save Challan' : 'Update'),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final pcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
      final party = partyCtrl.text.trim();
      final challanNo = (existing?['ch'] as num?)?.toInt() ??
          ((_state['nextChallanNo'] as num?)?.toInt() ?? (jobs.length + 1));

      final record = <String, dynamic>{
        ...(existing ?? <String, dynamic>{}),
        'id': existing?['id'] ?? DateTime.now().millisecondsSinceEpoch,
        'ch': challanNo,
        'plan': selectedPlan,
        'stage': selectedStage,
        'part': selectedPart,
        'party': party,
        'date': dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
        'pcs': pcs,
        'm': double.tryParse(metersCtrl.text.trim()) ?? 0,
        'note': noteCtrl.text.trim(),
        'rec': existing?['rec'] ?? <dynamic>[],
        'closed': existing?['closed'] ?? false,
      };
      if (editIndex != null) {
        jobs[editIndex] = record;
        _state['jobs'] = jobs;
        await _save('UPDATE', 'Updated Job Challan #$challanNo ($party — $pcs pcs)');
      } else {
        jobs.add(record);
        _state['jobs'] = jobs;
        _state['nextChallanNo'] = challanNo + 1;
        await _save('CREATE', 'Created Job Challan #$challanNo for $party ($pcs pcs)');
      }
    } finally {
      partyCtrl.dispose();
      pcsCtrl.dispose();
      metersCtrl.dispose();
      dateCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Future<void> _receiveJobPcsDialog(int jobIndex) async {
    final jobs = _list('jobs');
    final j = Map<String, dynamic>.from(jobs[jobIndex]);
    final recs = List<dynamic>.from((j['rec'] as List?) ?? const []);
    final pending = _svc.jobPendingPcs(j);
    final pcsCtrl = TextEditingController(text: pending > 0 ? pending.toStringAsFixed(0) : '0');
    final fabRetCtrl = TextEditingController(text: '${j['fr'] ?? 0}');
    final dateCtrl = TextEditingController(text: AppDateUtils.toIsoDate(DateTime.now()));
    bool autoClose = true;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) {
            final enterPcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
            final isOver = enterPcs > pending && pending > 0;
            return AlertDialog(
              title: Text('Receive — Challan #${j['ch']} (${j['party']})'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sent: ${j['pcs']} pcs  •  Received: ${_svc.jobReceivedPcs(j).toStringAsFixed(0)}  •  Pending: ${pending.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: AppTextField(
                            label: 'Pcs Received Now',
                            controller: pcsCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: AppTextField(
                            label: 'Receive Date',
                            controller: dateCtrl,
                          ),
                        ),
                      ]),
                      if (isOver) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Warning: Entered qty pending (${pending.toStringAsFixed(0)}) se zyada hai.',
                          style: const TextStyle(color: AppColors.warning, fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 10),
                      AppTextField(
                        label: 'Fabric Return (total m returned)',
                        hint: '0',
                        controller: fabRetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      ),
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Auto-close challan when pending reaches 0', style: TextStyle(fontSize: 12)),
                        value: autoClose,
                        onChanged: (v) => setD(() => autoClose = v ?? true),
                      ),
                      if (recs.isNotEmpty) ...[
                        const Divider(),
                        const Text('Receive History', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        const SizedBox(height: 6),
                        ...recs.reversed.take(6).map((r) {
                          if (r is! Map) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '• ${r['date'] ?? '—'} : ${r['pcs']} pcs',
                              style: const TextStyle(fontSize: 12),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save Receive')),
              ],
            );
          },
        ),
      );
      if (ok != true) return;
      final recPcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
      final fr = double.tryParse(fabRetCtrl.text.trim()) ?? 0;
      if (recPcs > 0) {
        recs.add({
          'date': dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
          'pcs': recPcs,
        });
      }
      j['rec'] = recs;
      j['fr'] = fr;
      if (autoClose && _svc.jobPendingPcs(j) <= 0) {
        j['closed'] = true;
      }
      jobs[jobIndex] = j;
      _state['jobs'] = jobs;
      await _save('UPDATE', 'Received $recPcs pcs (fab return $fr m) on Challan #${j['ch']}');
    } finally {
      pcsCtrl.dispose();
      fabRetCtrl.dispose();
      dateCtrl.dispose();
    }
  }

  Future<void> _deleteJob(int index) async {
    final jobs = _list('jobs');
    final j = jobs[index];
    final ok = await _confirmDelete(
      'Delete Challan #${j['ch']}?',
      'Remove job work challan for "${j['party']}" (${j['pcs']} pcs)?',
    );
    if (!ok) return;
    jobs.removeAt(index);
    _state['jobs'] = jobs;
    await _save('DELETE', 'Deleted Job Challan #${j['ch']} (${j['party']})');
  }

  // --- DAMAGE / RETURN ADD / EDIT ---
  Future<void> _openDamageDialog({int? editIndex}) async {
    final fabrics = _list('fabrics');
    if (fabrics.isEmpty) {
      AppSnackbar.warning(context, 'Pehle Fabric tab mein fabric add karein.');
      return;
    }
    final damages = _list('damages');
    final existing = editIndex != null ? damages[editIndex] : null;
    dynamic selectedFab = existing?['fab'] ?? fabrics.first['id'];
    String status = '${existing?['status'] ?? 'Pending'}';
    final partyCtrl = TextEditingController(text: '${existing?['party'] ?? ''}');
    final metersCtrl = TextEditingController(text: '${existing?['m'] ?? 1}');
    final reasonCtrl = TextEditingController(text: '${existing?['reason'] ?? ''}');
    final dateCtrl = TextEditingController(
      text: '${existing?['date'] ?? AppDateUtils.toIsoDate(DateTime.now())}',
    );
    String? errorMsg;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(existing == null ? 'Add Damaged / Return Fabric' : 'Edit Damage Entry'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppDropdownField<dynamic>(
                      label: 'Fabric',
                      value: fabrics.any((f) => f['id'] == selectedFab) ? selectedFab : fabrics.first['id'],
                      items: fabrics
                          .map((f) => DropdownMenuItem<dynamic>(
                                value: f['id'],
                                child: Text('${f['name']}'),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => selectedFab = v),
                    ),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Party Name', controller: partyCtrl),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Damaged Meters *',
                          controller: metersCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() => errorMsg = null),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppDropdownField<String>(
                          label: 'Status',
                          value: status,
                          items: const [
                            DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                            DropdownMenuItem(value: 'Settled', child: Text('Settled')),
                          ],
                          onChanged: (v) => setD(() => status = v ?? 'Pending'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Date (YYYY-MM-DD)', controller: dateCtrl),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Reason / Note', controller: reasonCtrl),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(errorMsg!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if ((double.tryParse(metersCtrl.text.trim()) ?? 0) <= 0) {
                    setD(() => errorMsg = 'Damaged meters 0 se zyada hona chahiye.');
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
      final m = double.tryParse(metersCtrl.text.trim()) ?? 0;
      final record = <String, dynamic>{
        'id': existing?['id'] ?? DateTime.now().millisecondsSinceEpoch,
        'fab': selectedFab,
        'party': partyCtrl.text.trim(),
        'm': m,
        'reason': reasonCtrl.text.trim(),
        'status': status,
        'date': dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim(),
      };
      if (editIndex != null) {
        damages[editIndex] = record;
        _state['damages'] = damages;
        await _save('UPDATE', 'Updated Damaged Fabric: $m m ($status)');
      } else {
        damages.add(record);
        _state['damages'] = damages;
        await _save('CREATE', 'Logged Damaged Fabric: $m m (${partyCtrl.text.trim()})');
      }
    } finally {
      partyCtrl.dispose();
      metersCtrl.dispose();
      reasonCtrl.dispose();
      dateCtrl.dispose();
    }
  }

  Future<void> _deleteDamage(int index) async {
    final damages = _list('damages');
    final d = damages[index];
    final ok = await _confirmDelete(
      'Delete Damage Entry?',
      'Remove ${d['m']} m damage record for ${_fabricName(d['fab'])}?',
    );
    if (!ok) return;
    damages.removeAt(index);
    _state['damages'] = damages;
    await _save('DELETE', 'Deleted Damage entry: ${d['m']} m');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fabrics = _list('fabrics');
    final plans = _list('plans');
    final jobs = _list('jobs');
    final damages = _list('damages');

    final totalFabM = _svc.n2(fabrics.fold<double>(0, (s, f) => s + _svc.fabricTotalMeters(f)));
    final usedFabM = _svc.n2(fabrics.fold<double>(0, (s, f) => s + _svc.fabricUsedMeters(_state, f['id'])));
    final availFabM = _svc.n2(fabrics.fold<double>(0, (s, f) => s + _svc.fabricAvailableMeters(_state, f)));
    final availValue = _svc.n2(fabrics.fold<double>(0, (s, f) => s + _svc.fabricAvailableValue(_state, f)));
    final totalDamM = _svc.n2(damages.fold<double>(0, (s, d) => s + ((d['m'] as num?)?.toDouble() ?? 0)));
    final totalPlannedM = _svc.n2(plans.fold<double>(0, (s, p) => s + _svc.planTotalMeters(p)));

    final openJobEntries = jobs.asMap().entries.where((e) => e.value['closed'] != true && _svc.jobPendingPcs(e.value) > 0).toList();
    final pendingPcs = openJobEntries.fold<double>(0, (s, e) => s + _svc.jobPendingPcs(e.value));
    final stagePending = _svc.pendingByStage(_state);

    // Filtered views
    final fabFiltered = fabrics.asMap().entries.where((e) {
      if (_fabSearch.trim().isEmpty) return true;
      final q = _fabSearch.toLowerCase();
      return '${e.value['name']} ${e.value['party']}'.toLowerCase().contains(q);
    }).toList();

    final planFiltered = plans.asMap().entries.where((e) {
      if (_planSearch.trim().isEmpty) return true;
      final q = _planSearch.toLowerCase();
      final p = e.value;
      final dTxt = ((p['designs'] as List?) ?? const []).whereType<Map>().map((d) => '${d['no']}').join(' ');
      return '#${p['no']} ${_fabricName(p['fab'])} $dTxt'.toLowerCase().contains(q);
    }).toList();

    final jobFiltered = jobs.asMap().entries.where((e) {
      final j = e.value;
      final closed = j['closed'] == true;
      if (_jobStatusFilter == 'Open' && closed) return false;
      if (_jobStatusFilter == 'Closed' && !closed) return false;
      if (_jobStageFilter != 'All' && '${j['stage']}' != _jobStageFilter) return false;
      if (_jobSearch.trim().isNotEmpty) {
        final q = _jobSearch.toLowerCase();
        if (!'#${j['ch']} ${j['party']} ${j['stage']} ${j['part']} ${j['plan']}'.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    final damFiltered = damages.asMap().entries.where((e) {
      final d = e.value;
      final st = '${d['status'] ?? 'Pending'}';
      if (_damStatusFilter != 'All' && st != _damStatusFilter) return false;
      if (_damFabFilter != null && d['fab'] != _damFabFilter) return false;
      if (_damSearch.trim().isNotEmpty) {
        final q = _damSearch.toLowerCase();
        if (!'${_fabricName(d['fab'])} ${d['party']} ${d['reason']}'.toLowerCase().contains(q)) return false;
      }
      return true;
    }).toList();

    return DefaultTabController(
      length: 7,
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
              unselectedLabelColor: isDark
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFFCBD5E1),
              labelStyle: const TextStyle(fontWeight: FontWeight.w700),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
              indicatorColor: isDark ? const Color(0xFF60A5FA) : Colors.white,
              indicatorWeight: 3,
              tabs: [
                const Tab(icon: Icon(Icons.dashboard_outlined, size: 18), text: 'Home'),
                Tab(icon: const Icon(Icons.layers_outlined, size: 18), text: 'Fabric (${fabrics.length})'),
                Tab(icon: const Icon(Icons.design_services_outlined, size: 18), text: 'Planning (${plans.length})'),
                Tab(icon: const Icon(Icons.work_outline, size: 18), text: 'Job Work (${openJobEntries.length})'),
                const Tab(icon: Icon(Icons.fact_check_outlined, size: 18), text: 'Checking / Press'),
                const Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 18), text: 'Karigar Khata'),
                Tab(icon: const Icon(Icons.assignment_return_outlined, size: 18), text: 'Return / Damage (${damages.length})'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                // 1. HOME
                AppPageContainer(
                  title: 'Production Manager',
                  subtitle: 'Fabric • Planning • Job Work • Returns — synced automatically with Google Drive',
                  actions: [
                    AppSecondaryButton(
                      label: 'Export Excel',
                      icon: Icons.table_view_outlined,
                      onPressed: _exportExcelWithPreview,
                    ),
                    AppSecondaryButton(
                      label: 'Import Excel',
                      icon: Icons.upload_file_outlined,
                      onPressed: _importExcelOrBackup,
                    ),
                  ],
                  children: [
                    AppDatePeriodFilterBar(
                      selection: _homePeriod,
                      onChanged: (next) => setState(() => _homePeriod = next),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Builder(
                      builder: (ctx) {
                        final pJobs = jobs.where((j) => _homePeriod.matchesIso(j['date'] as String?)).toList();
                        final pSent = pJobs.fold<double>(0, (s, j) => s + ((j['pcs'] as num?)?.toDouble() ?? 0));
                        final pRecd = pJobs.fold<double>(0, (s, j) => s + _svc.jobReceivedPcs(j));
                        final pPend = pJobs.fold<double>(0, (s, j) => s + _svc.jobPendingPcs(j));
                        final pShort = pJobs.fold<double>(0, (s, j) => s + _svc.jobShortPcs(j));
                        final pDam = damages
                            .where((d) => _homePeriod.matchesIso((d['d'] ?? d['date']) as String?))
                            .fold<double>(0, (s, d) => s + ((d['m'] as num?)?.toDouble() ?? 0));
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: AppSpacing.md),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Theme.of(ctx).dividerColor.withValues(alpha: 0.4)),
                          ),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('${_homePeriod.label}:', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                              AppStatusBadge(label: 'Work Given: ${pSent.toStringAsFixed(0)} pcs', tone: AppStatusTone.info),
                              AppStatusBadge(label: 'Pcs Tayar (Recd): ${pRecd.toStringAsFixed(0)} pcs', tone: AppStatusTone.success),
                              AppStatusBadge(label: 'Pending: ${pPend.toStringAsFixed(0)} pcs', tone: AppStatusTone.warning),
                              AppStatusBadge(label: 'Short: ${pShort.toStringAsFixed(0)} pcs', tone: pShort > 0 ? AppStatusTone.danger : AppStatusTone.neutral),
                              AppStatusBadge(label: 'Damaged: ${_svc.n2(pDam)} m', tone: pDam > 0 ? AppStatusTone.danger : AppStatusTone.neutral),
                            ],
                          ),
                        );
                      },
                    ),
                    ResponsiveGrid(
                      minItemWidth: 200,
                      maxColumns: 4,
                      children: [
                        SummaryCard(
                          title: 'Total Fabric',
                          value: '$totalFabM m',
                          subtitle: '${fabrics.length} rolls • Used: $usedFabM m',
                          accentColor: AppColors.info,
                          icon: Icons.layers_outlined,
                        ),
                        SummaryCard(
                          title: 'Available Fabric',
                          value: '$availFabM m',
                          subtitle: 'Value: ₹${availValue.toStringAsFixed(0)} • Dam: $totalDamM m',
                          accentColor: availFabM > 0 ? AppColors.profit : AppColors.loss,
                          icon: Icons.check_circle_outline,
                        ),
                        SummaryCard(
                          title: 'Active Plans',
                          value: '${plans.length}',
                          subtitle: 'Planned: $totalPlannedM m • ${jobs.length} challans',
                          accentColor: AppColors.warning,
                          icon: Icons.design_services_outlined,
                        ),
                        SummaryCard(
                          title: 'Pending at Parties',
                          value: '${pendingPcs.toStringAsFixed(0)} pcs',
                          subtitle: '${openJobEntries.length} open challans',
                          accentColor: openJobEntries.isNotEmpty ? AppColors.loss : AppColors.profit,
                          icon: Icons.pending_actions_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppPrimaryButton(
                          label: '+ Add Fabric',
                          icon: Icons.layers_outlined,
                          onPressed: () => _openFabricDialog(),
                        ),
                        AppSecondaryButton(
                          label: '+ New Plan',
                          icon: Icons.design_services_outlined,
                          onPressed: () => _openPlanDialog(),
                        ),
                        AppSecondaryButton(
                          label: '+ New Challan',
                          icon: Icons.work_outline,
                          onPressed: () => _openJobWorkDialog(),
                        ),
                        AppSecondaryButton(
                          label: '+ Log Damage',
                          icon: Icons.assignment_return_outlined,
                          onPressed: () => _openDamageDialog(),
                        ),
                        AppSecondaryButton(
                          label: 'Fabric Report PDF',
                          icon: Icons.picture_as_pdf_outlined,
                          onPressed: () => _saveReportPdf(
                            () => PdfProductionReportsService.instance.buildFabricReportPdf(_state),
                            'Fabric-Report.pdf',
                          ),
                        ),
                        AppSecondaryButton(
                          label: 'At Warehouse PDF',
                          icon: Icons.warehouse_outlined,
                          onPressed: () => _saveReportPdf(
                            () => PdfProductionReportsService.instance.buildAtWarehouseReportPdf(_state),
                            'At-Warehouse-Report.pdf',
                          ),
                        ),
                        AppSecondaryButton(
                          label: 'Short & Pending PDF',
                          icon: Icons.pending_actions_outlined,
                          onPressed: () => _saveReportPdf(
                            () => PdfProductionReportsService.instance.buildShortAndFabricPendingPdf(_state),
                            'Short-and-Fabric-Pending.pdf',
                          ),
                        ),
                        AppSecondaryButton(
                          label: 'Fabric Return PDF',
                          icon: Icons.assignment_return_outlined,
                          onPressed: () => _saveReportPdf(
                            () => PdfProductionReportsService.instance.buildFabricReturnReportPdf(_state),
                            'Fabric-Return-Report.pdf',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    ResponsiveGrid(
                      minItemWidth: 320,
                      maxColumns: 2,
                      children: [
                        AppSectionCard(
                          title: 'Stage-wise Pending Workload',
                          icon: Icons.analytics_outlined,
                          child: stagePending.isEmpty
                              ? const Text('All stages clear! Zero pending job work pcs.')
                              : Column(
                                  children: stagePending.entries.map((e) {
                                    final ratio = pendingPcs > 0 ? (e.value.pendingPcs / pendingPcs).clamp(0.0, 1.0) : 0.0;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(e.key, style: const TextStyle(fontWeight: FontWeight.w600)),
                                              Text(
                                                '${e.value.pendingPcs.toStringAsFixed(0)} pcs (${e.value.challans} ch)',
                                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(4),
                                            child: LinearProgressIndicator(
                                              value: ratio,
                                              minHeight: 8,
                                              backgroundColor: AppColors.info.withValues(alpha: 0.12),
                                              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.info),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                        ),
                        AppSectionCard(
                          title: 'What To Do Next',
                          icon: Icons.bolt_outlined,
                          child: openJobEntries.isEmpty
                              ? const Text('All clear! No pending job work challans right now.')
                              : Column(
                                  children: openJobEntries.take(6).map((entry) {
                                    final j = entry.value;
                                    final d = _svc.daysSince(j['date'] as String?);
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Ch #${j['ch']} • ${j['party']} (${j['stage']})',
                                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                                ),
                                                Text(
                                                  '${_svc.jobPendingPcs(j).toStringAsFixed(0)} pcs pending • ${d}d elapsed',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: d >= 7 ? AppColors.loss : AppColors.warning,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          AppSecondaryButton(
                                            label: 'Receive',
                                            onPressed: () => _receiveJobPcsDialog(entry.key),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),

                // 2. FABRIC
                AppPageContainer(
                  title: 'Fabric Stock',
                  subtitle: 'Total m, Used m, Damaged m, Available m, Rate, Value (₹) & Stock Days',
                  actions: [
                    AppPrimaryButton(
                      label: 'Add Fabric',
                      icon: Icons.add,
                      onPressed: () => _openFabricDialog(),
                    ),
                  ],
                  children: [
                    AppTextField(
                      label: 'Search Fabric or Supplier',
                      hint: 'Type fabric name or party...',
                      onChanged: (v) => setState(() => _fabSearch = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (fabFiltered.isEmpty)
                      const AppEmptyState(
                        icon: Icons.layers_outlined,
                        title: 'No Fabric Found',
                        message: 'Tap "Add Fabric" or import your Production Manager JSON backup.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Fabric', 'Party', 'TPs', 'Total m', 'Used m', 'Dam m', 'Avail m', 'Rate', 'Value', 'Days', 'Actions'],
                        rows: fabFiltered.map((entry) {
                          final i = entry.key;
                          final f = entry.value;
                          final tps = (f['tps'] as List?) ?? const [];
                          final tot = _svc.fabricTotalMeters(f);
                          final used = _svc.fabricUsedMeters(_state, f['id']);
                          final dam = _svc.fabricDamagedMeters(_state, f['id']);
                          final av = _svc.fabricAvailableMeters(_state, f);
                          final val = _svc.fabricAvailableValue(_state, f);
                          return [
                            Text('${f['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${f['party'] ?? '—'}'),
                            Text('${tps.length}'),
                            Text('$tot m'),
                            Text('$used m'),
                            Text('$dam m'),
                            AppStatusBadge(
                              label: '$av m',
                              tone: av <= 0 ? AppStatusTone.danger : AppStatusTone.success,
                            ),
                            Text('₹${f['rate'] ?? 0}'),
                            Text('₹${val.toStringAsFixed(0)}'),
                            Text('${_svc.daysSince(f['date'] as String?)}d'),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit Fabric',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openFabricDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: 'Delete Fabric',
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                                  onPressed: () => _deleteFabric(i),
                                ),
                              ],
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 3. PLANNING
                AppPageContainer(
                  title: 'Production Planning',
                  subtitle: 'Multi-design plans, fabric consumption check & 1-click Move to Job Work',
                  actions: [
                    AppPrimaryButton(
                      label: 'New Planning',
                      icon: Icons.add,
                      onPressed: () => _openPlanDialog(),
                    ),
                  ],
                  children: [
                    AppTextField(
                      label: 'Search Plans',
                      hint: 'Type Plan #, Design No., or Fabric...',
                      onChanged: (v) => setState(() => _planSearch = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (planFiltered.isEmpty)
                      const AppEmptyState(
                        icon: Icons.design_services_outlined,
                        title: 'No Production Plans Found',
                        message: 'Create a plan to calculate total fabric meters & start job work.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Plan #', 'Date', 'Fabric', 'Designs', 'Total Pcs', 'Total m', 'Actions'],
                        rows: planFiltered.map((entry) {
                          final i = entry.key;
                          final p = entry.value;
                          final designs = (p['designs'] as List?) ?? const [];
                          final dSummary = designs
                              .whereType<Map>()
                              .map((d) => '${d['no']} (${d['pcs']})')
                              .join(', ');
                          return [
                            Text('#${p['no']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${p['date'] ?? '—'}'),
                            Text(_fabricName(p['fab'])),
                            Text(dSummary.isEmpty ? '—' : dSummary),
                            Text(_svc.planTotalPcs(p).toStringAsFixed(0)),
                            Text('${_svc.planTotalMeters(p)} m'),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppSecondaryButton(
                                  label: 'Give Work',
                                  onPressed: () => _openJobWorkDialog(presetPlanNo: (p['no'] as num?)?.toInt()),
                                ),
                                const SizedBox(width: 4),
                                AppSecondaryButton(
                                  label: 'Plan PDF',
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildProductionPlanPdf(_state, p),
                                    'Production-${p['no']}.pdf',
                                  ),
                                ),
                                const SizedBox(width: 4),
                                AppSecondaryButton(
                                  label: 'Job work PDF',
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildProgramReportPdf(_state, p, isFinal: false),
                                    'JobWork-Program-${p['no']}.pdf',
                                  ),
                                ),
                                const SizedBox(width: 4),
                                AppPrimaryButton(
                                  label: 'Final report PDF',
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildProgramReportPdf(_state, p, isFinal: true),
                                    'Final-Report-Program-${p['no']}.pdf',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Plan',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openPlanDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: 'Delete Plan',
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                                  onPressed: () => _deletePlan(i),
                                ),
                              ],
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 4. JOB WORK
                AppPageContainer(
                  title: 'Job Work & Challans',
                  subtitle: 'Search, filter by stage/status, Receive lots, Fabric return & Close/Reopen',
                  actions: [
                    AppPrimaryButton(
                      label: 'New Challan',
                      icon: Icons.add,
                      onPressed: () => _openJobWorkDialog(),
                    ),
                  ],
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 260,
                          child: AppTextField(
                            label: 'Search Challan / Party',
                            hint: 'Type #, party, part...',
                            onChanged: (v) => setState(() => _jobSearch = v),
                          ),
                        ),
                        SizedBox(
                          width: 170,
                          child: AppDropdownField<String>(
                            label: 'Process',
                            value: _jobStageFilter,
                            items: ['All', ..._stages]
                                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                                .toList(),
                            onChanged: (v) => setState(() => _jobStageFilter = v ?? 'All'),
                          ),
                        ),
                        ...['All', 'Open', 'Closed'].map((st) => ChoiceChip(
                              label: Text(st),
                              selected: _jobStatusFilter == st,
                              onSelected: (_) => setState(() => _jobStatusFilter = st),
                            )),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (jobFiltered.isEmpty)
                      const AppEmptyState(
                        icon: Icons.work_outline,
                        title: 'No Job Work Challans Found',
                        message: 'Tap "New Challan" or clear your active filters.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Challan', 'Plan', 'Process', 'Part', 'Party', 'Given', 'Days', 'Sent', 'Recd', 'Short', 'Pend', 'Status', 'Actions'],
                        rows: jobFiltered.map((entry) {
                          final i = entry.key;
                          final j = entry.value;
                          final recd = _svc.jobReceivedPcs(j);
                          final short = _svc.jobShortPcs(j);
                          final pend = _svc.jobPendingPcs(j);
                          final closed = j['closed'] == true;
                          return [
                            Text('#${j['ch']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text((j['plan'] == null || j['plan'] == 0) ? '—' : '#${j['plan']}'),
                            Text('${j['stage']}'),
                            Text('${j['part']}'),
                            Text('${j['vendor'] ?? j['party'] ?? '—'}'),
                            Text('${j['date']}'),
                            Text('${_svc.daysSince(j['date'] as String?)}d'),
                            Text('${j['pcs']}'),
                            Text(recd.toStringAsFixed(0)),
                            AppStatusBadge(
                              label: short.toStringAsFixed(0),
                              tone: short > 0 ? AppStatusTone.danger : AppStatusTone.neutral,
                            ),
                            AppStatusBadge(
                              label: pend.toStringAsFixed(0),
                              tone: pend > 0 ? AppStatusTone.warning : AppStatusTone.success,
                            ),
                            AppStatusBadge(
                              label: closed ? 'CLOSED' : 'OPEN',
                              tone: closed ? AppStatusTone.neutral : AppStatusTone.info,
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!closed)
                                  AppSecondaryButton(
                                    label: 'Receive',
                                    onPressed: () => _receiveJobPcsDialog(i),
                                  ),
                                IconButton(
                                  tooltip: 'Challan PDF',
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildJobWorkChallanPdf(_state, j),
                                    'Challan-${j['ch']}.pdf',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Challan Final Report PDF',
                                  icon: const Icon(Icons.summarize_outlined, size: 18),
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildChallanFinalReportPdf(_state, j),
                                    'Challan-Report-${j['ch']}.pdf',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Challan',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openJobWorkDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: closed ? 'Reopen Challan' : 'Close Challan',
                                  icon: Icon(
                                    closed ? Icons.lock_open_outlined : Icons.check_circle_outline,
                                    size: 18,
                                  ),
                                  onPressed: () async {
                                    jobs[i]['closed'] = !closed;
                                    _state['jobs'] = jobs;
                                    await _save('UPDATE', '${closed ? "Reopened" : "Closed"} Challan #${j['ch']}');
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Delete Challan',
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                                  onPressed: () => _deleteJob(i),
                                ),
                              ],
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 5. CHECKING & IN PRESS
                const CheckingPressTab(),

                // 6. KARIGAR / PARTY KHATA
                const PartyKhataTab(),

                // 7. FABRIC RETURN / DAMAGED
                AppPageContainer(
                  title: 'Fabric Return & Damaged Log',
                  subtitle: 'Party-wise damaged fabric, Pending / Settled tracking & Edit/Delete',
                  actions: [
                    AppPrimaryButton(
                      label: 'Add Damaged Fabric',
                      icon: Icons.add,
                      onPressed: () => _openDamageDialog(),
                    ),
                  ],
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 240,
                          child: AppTextField(
                            label: 'Search Party / Reason',
                            hint: 'Type party, fabric, note...',
                            onChanged: (v) => setState(() => _damSearch = v),
                          ),
                        ),
                        if (fabrics.isNotEmpty)
                          SizedBox(
                            width: 190,
                            child: AppDropdownField<dynamic>(
                              label: 'Filter Fabric',
                              value: _damFabFilter,
                              items: [
                                const DropdownMenuItem<dynamic>(value: null, child: Text('All Fabrics')),
                                ...fabrics.map((f) => DropdownMenuItem<dynamic>(
                                      value: f['id'],
                                      child: Text('${f['name']}'),
                                    )),
                              ],
                              onChanged: (v) => setState(() => _damFabFilter = v),
                            ),
                          ),
                        ...['All', 'Pending', 'Settled'].map((st) => ChoiceChip(
                              label: Text(st),
                              selected: _damStatusFilter == st,
                              onSelected: (_) => setState(() => _damStatusFilter = st),
                            )),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (damFiltered.isEmpty)
                      const AppEmptyState(
                        icon: Icons.assignment_return_outlined,
                        title: 'No Damaged Fabric Found',
                        message: 'Tap "Add Damaged Fabric" to track party-wise damage.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Date', 'Fabric', 'Party', 'Meters', 'Reason', 'Status', 'Actions'],
                        rows: damFiltered.map((entry) {
                          final i = entry.key;
                          final d = entry.value;
                          final isSettled = '${d['status'] ?? 'Pending'}' == 'Settled';
                          return [
                            Text('${d['date'] ?? '—'}'),
                            Text(_fabricName(d['fab']), style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text('${d['party'] ?? '—'}'),
                            AppStatusBadge(label: '${d['m']} m', tone: AppStatusTone.danger),
                            Text('${d['reason'] ?? '—'}'),
                            ActionChip(
                              label: Text(isSettled ? 'SETTLED' : 'PENDING', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              backgroundColor: (isSettled ? AppColors.profit : AppColors.warning).withValues(alpha: 0.16),
                              onPressed: () async {
                                damages[i]['status'] = isSettled ? 'Pending' : 'Settled';
                                _state['damages'] = damages;
                                await _save('UPDATE', 'Marked damage entry ${isSettled ? "Pending" : "Settled"} (${d['m']} m)');
                              },
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Return Challan PDF',
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                                  onPressed: () => _saveReportPdf(
                                    () => PdfProductionReportsService.instance.buildFabricReturnChallanPdf(_state, d),
                                    'Fabric-Return-Challan-${d['cn'] ?? i + 1}.pdf',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Entry',
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openDamageDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: 'Delete Entry',
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                                  onPressed: () => _deleteDamage(i),
                                ),
                              ],
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
