import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../services/production/production_manager_service.dart';
import '../widgets/widgets.dart';

/// Complete **Production Manager** module (mirrors `Production Manager.html`
/// inside the app with ZERO changes to existing Stock / In-Sale / Silai / EMB UI!).
/// 100% stored in SQLite (`production_manager_docs`) so Google Drive Backup &
/// Sync automatically includes every Fabric, Plan, Job Work, Inward & Return.
class ProductionManagerScreen extends StatefulWidget {
  const ProductionManagerScreen({super.key});

  @override
  State<ProductionManagerScreen> createState() => _ProductionManagerScreenState();
}

class _ProductionManagerScreenState extends State<ProductionManagerScreen> {
  final _svc = ProductionManagerService.instance;
  Map<String, dynamic> _state = ProductionManagerService.instance.emptyState();
  bool _loading = true;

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
    for (final f in _list('fabrics')) {
      if (f['id'] == id) return '${f['name'] ?? 'Fabric'}';
    }
    return '—';
  }

  Future<void> _importHtmlJsonBackup() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Production Manager JSON', extensions: ['json']),
      ],
    );
    if (file == null) return;
    try {
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (raw['fabrics'] is! List || raw['plans'] is! List || raw['jobs'] is! List) {
        if (mounted) AppSnackbar.error(context, 'Invalid Production Manager JSON backup.');
        return;
      }
      _state = {
        'fabrics': List<dynamic>.from(raw['fabrics'] as List),
        'plans': List<dynamic>.from(raw['plans'] as List),
        'jobs': List<dynamic>.from(raw['jobs'] as List),
        'inward': List<dynamic>.from((raw['inward'] as List?) ?? const []),
        'returns': List<dynamic>.from((raw['returns'] as List?) ?? const []),
        'damages': List<dynamic>.from((raw['damages'] as List?) ?? const []),
        'nextChallanNo': (raw['nextChallanNo'] as num?)?.toInt() ?? 1,
      };
      await _save('CREATE', 'Imported Production Manager JSON backup (${file.name})');
      if (mounted) AppSnackbar.success(context, 'Imported "${file.name}" successfully!');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Import failed: $e');
    }
  }

  Future<void> _addFabricDialog() async {
    final nameCtrl = TextEditingController();
    final partyCtrl = TextEditingController();
    final tpsCtrl = TextEditingController(text: '100');
    final rateCtrl = TextEditingController(text: '0');
    final dateCtrl = TextEditingController(text: AppDateUtils.toIsoDate(DateTime.now()));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Fabric Roll / TP'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(label: 'Fabric Name *', controller: nameCtrl),
                const SizedBox(height: 10),
                AppTextField(label: 'Supplier / Party', controller: partyCtrl),
                const SizedBox(height: 10),
                AppTextField(
                  label: 'TPs Meters (comma separated) *',
                  hint: 'e.g. 120, 85.5, 95',
                  controller: tpsCtrl,
                ),
                const SizedBox(height: 10),
                AppTextField(
                  label: 'Rate (₹/m)',
                  controller: rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: 10),
                AppTextField(label: 'Purchase Date (YYYY-MM-DD)', controller: dateCtrl),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    final tps = tpsCtrl.text
        .split(',')
        .map((e) => double.tryParse(e.trim()) ?? 0)
        .where((v) => v > 0)
        .toList();
    if (name.isEmpty || tps.isEmpty) {
      if (mounted) AppSnackbar.warning(context, 'Enter Fabric Name and at least one meter value.');
      return;
    }
    final list = _list('fabrics');
    final id = DateTime.now().millisecondsSinceEpoch;
    list.add({
      'id': id,
      'name': name,
      'party': partyCtrl.text.trim(),
      'tps': tps,
      'rate': double.tryParse(rateCtrl.text.trim()) ?? 0,
      'date': dateCtrl.text.trim(),
      'repl': 0,
    });
    _state['fabrics'] = list;
    await _save('CREATE', 'Added Fabric: $name (${tps.join("+")} m)');
  }

  Future<void> _addPlanDialog() async {
    final fabrics = _list('fabrics');
    final designCtrl = TextEditingController();
    final pcsCtrl = TextEditingController(text: '100');
    final frontCtrl = TextEditingController(text: '1');
    final backCtrl = TextEditingController(text: '1');
    final sleeveCtrl = TextEditingController(text: '0.5');
    final bottomCtrl = TextEditingController(text: '2');
    final dupCtrl = TextEditingController(text: '2.25');
    final innerCtrl = TextEditingController(text: '0');
    dynamic selectedFab = fabrics.isNotEmpty ? fabrics.first['id'] : null;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('New Production Plan #${_list('plans').length + 1}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (fabrics.isNotEmpty)
                    AppDropdownField<dynamic>(
                      label: 'Fabric',
                      value: selectedFab,
                      items: fabrics
                          .map((f) => DropdownMenuItem<dynamic>(
                                value: f['id'],
                                child: Text('${f['name']}'),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => selectedFab = v),
                    ),
                  const SizedBox(height: 10),
                  AppTextField(label: 'Design No. *', controller: designCtrl),
                  const SizedBox(height: 10),
                  AppTextField(
                    label: 'Pcs *',
                    controller: pcsCtrl,
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: AppTextField(label: 'Front m', controller: frontCtrl)),
                    const SizedBox(width: 8),
                    Expanded(child: AppTextField(label: 'Back m', controller: backCtrl)),
                    const SizedBox(width: 8),
                    Expanded(child: AppTextField(label: 'Sleeve m', controller: sleeveCtrl)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: AppTextField(label: 'Bottom m', controller: bottomCtrl)),
                    const SizedBox(width: 8),
                    Expanded(child: AppTextField(label: 'Dupatta m', controller: dupCtrl)),
                    const SizedBox(width: 8),
                    Expanded(child: AppTextField(label: 'Inner m', controller: innerCtrl)),
                  ]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Create Plan')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final dno = designCtrl.text.trim();
    final pcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
    if (dno.isEmpty || pcs <= 0) {
      if (mounted) AppSnackbar.warning(context, 'Enter Design No. and Pcs.');
      return;
    }
    final plans = _list('plans');
    final nextNo = plans.length + 1;
    plans.add({
      'no': nextNo,
      'date': AppDateUtils.toIsoDate(DateTime.now()),
      'fab': selectedFab,
      'f': double.tryParse(frontCtrl.text) ?? 0,
      'b': double.tryParse(backCtrl.text) ?? 0,
      's': double.tryParse(sleeveCtrl.text) ?? 0,
      'bt': double.tryParse(bottomCtrl.text) ?? 0,
      'd': double.tryParse(dupCtrl.text) ?? 0,
      'inr': double.tryParse(innerCtrl.text) ?? 0,
      'designs': [
        {'no': dno, 'pcs': pcs}
      ],
    });
    _state['plans'] = plans;
    await _save('CREATE', 'Created Production Plan #$nextNo ($dno — $pcs pcs)');
  }

  Future<void> _addJobWorkDialog({int? planNo}) async {
    final stageCtrl = TextEditingController(text: 'Embroidery');
    final partCtrl = TextEditingController(text: 'Front');
    final partyCtrl = TextEditingController();
    final pcsCtrl = TextEditingController(text: '50');
    final metersCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Give Job Work ${planNo != null ? "(Plan #$planNo)" : ""}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(label: 'Process (Cutting / Embroidery / Silai / Press)', controller: stageCtrl),
                const SizedBox(height: 10),
                AppTextField(label: 'Part / SKU *', controller: partCtrl),
                const SizedBox(height: 10),
                AppTextField(label: 'Party Name *', controller: partyCtrl),
                const SizedBox(height: 10),
                AppTextField(label: 'Sent Pcs *', controller: pcsCtrl, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                AppTextField(label: 'Meters Sent', controller: metersCtrl),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save Challan')),
        ],
      ),
    );
    if (ok != true) return;
    final pcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
    final party = partyCtrl.text.trim();
    if (pcs <= 0 || party.isEmpty) return;

    final jobs = _list('jobs');
    final challanNo = (_state['nextChallanNo'] as num?)?.toInt() ?? (jobs.length + 1);
    jobs.add({
      'id': DateTime.now().millisecondsSinceEpoch,
      'ch': challanNo,
      'plan': planNo ?? 0,
      'stage': stageCtrl.text.trim().isEmpty ? 'Job Work' : stageCtrl.text.trim(),
      'part': partCtrl.text.trim(),
      'party': party,
      'date': AppDateUtils.toIsoDate(DateTime.now()),
      'pcs': pcs,
      'm': double.tryParse(metersCtrl.text.trim()) ?? 0,
      'rec': <dynamic>[],
      'closed': false,
    });
    _state['jobs'] = jobs;
    _state['nextChallanNo'] = challanNo + 1;
    await _save('CREATE', 'Created Job Challan #$challanNo for $party ($pcs pcs)');
  }

  Future<void> _receiveJobPcsDialog(int jobIndex) async {
    final jobs = _list('jobs');
    final j = jobs[jobIndex];
    final pending = _svc.jobPendingPcs(j);
    final pcsCtrl = TextEditingController(text: pending > 0 ? pending.toStringAsFixed(0) : '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Receive — Challan #${j['ch']}'),
        content: SizedBox(
          width: 340,
          child: AppTextField(
            label: 'Pcs Received (Pending: ${pending.toStringAsFixed(0)})',
            controller: pcsCtrl,
            keyboardType: TextInputType.number,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final recPcs = double.tryParse(pcsCtrl.text.trim()) ?? 0;
    if (recPcs <= 0) return;
    final recs = List<dynamic>.from((j['rec'] as List?) ?? const []);
    recs.add({'date': AppDateUtils.toIsoDate(DateTime.now()), 'pcs': recPcs});
    j['rec'] = recs;
    jobs[jobIndex] = j;
    _state['jobs'] = jobs;
    await _save('UPDATE', 'Received $recPcs pcs on Job Challan #${j['ch']}');
  }

  Future<void> _addDamageDialog() async {
    final fabrics = _list('fabrics');
    if (fabrics.isEmpty) {
      AppSnackbar.warning(context, 'Pehle Fabric tab mein fabric add karein.');
      return;
    }
    dynamic selectedFab = fabrics.first['id'];
    final partyCtrl = TextEditingController();
    final metersCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Add Damaged / Return Fabric'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppDropdownField<dynamic>(
                  label: 'Fabric',
                  value: selectedFab,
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
                AppTextField(label: 'Damaged Meters *', controller: metersCtrl),
                const SizedBox(height: 10),
                AppTextField(label: 'Reason / Note', controller: reasonCtrl),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final m = double.tryParse(metersCtrl.text.trim()) ?? 0;
    if (m <= 0) return;
    final damages = _list('damages');
    damages.add({
      'id': DateTime.now().millisecondsSinceEpoch,
      'fab': selectedFab,
      'party': partyCtrl.text.trim(),
      'm': m,
      'reason': reasonCtrl.text.trim(),
      'date': AppDateUtils.toIsoDate(DateTime.now()),
    });
    _state['damages'] = damages;
    await _save('CREATE', 'Logged Damaged Fabric: $m m (${partyCtrl.text.trim()})');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final fabrics = _list('fabrics');
    final plans = _list('plans');
    final jobs = _list('jobs');
    final damages = _list('damages');
    final totalFabM = fabrics.fold<double>(0, (s, f) => s + _svc.fabricTotalMeters(f));
    final availFabM = fabrics.fold<double>(0, (s, f) => s + _svc.fabricAvailableMeters(_state, f));
    final totalDamM = damages.fold<double>(0, (s, d) => s + ((d['m'] as num?)?.toDouble() ?? 0));
    final pendingJobs = jobs.where((j) => j['closed'] != true && _svc.jobPendingPcs(j) > 0).toList();
    final pendingPcs = pendingJobs.fold<double>(0, (s, j) => s + _svc.jobPendingPcs(j));

    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.primary,
            child: const TabBar(
              isScrollable: true,
              labelColor: Colors.white,
              unselectedLabelColor: Color(0xFFCBD5E1),
              indicatorColor: Colors.white,
              tabs: [
                Tab(icon: Icon(Icons.dashboard_outlined), text: 'Home'),
                Tab(icon: Icon(Icons.layers_outlined), text: 'Fabric'),
                Tab(icon: Icon(Icons.design_services_outlined), text: 'Planning'),
                Tab(icon: Icon(Icons.work_outline), text: 'Job Work'),
                Tab(icon: Icon(Icons.assignment_return_outlined), text: 'Return / Damage'),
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
                      label: 'Import HTML JSON',
                      icon: Icons.upload_file_outlined,
                      onPressed: _importHtmlJsonBackup,
                    ),
                  ],
                  children: [
                    ResponsiveGrid(
                      minItemWidth: 190,
                      maxColumns: 4,
                      children: [
                        SummaryCard(
                          title: 'Total Fabric',
                          value: '${_svc.n2(totalFabM)} m',
                          subtitle: '${fabrics.length} rolls / entries',
                          accentColor: AppColors.info,
                          icon: Icons.layers_outlined,
                        ),
                        SummaryCard(
                          title: 'Available Fabric',
                          value: '${_svc.n2(availFabM)} m',
                          subtitle: 'Damaged: ${_svc.n2(totalDamM)} m',
                          accentColor: AppColors.profit,
                          icon: Icons.check_circle_outline,
                        ),
                        SummaryCard(
                          title: 'Active Plans',
                          value: '${plans.length}',
                          subtitle: 'Total Challans: ${jobs.length}',
                          accentColor: AppColors.warning,
                          icon: Icons.design_services_outlined,
                        ),
                        SummaryCard(
                          title: 'Pending at Parties',
                          value: '${pendingPcs.toStringAsFixed(0)} pcs',
                          subtitle: '${pendingJobs.length} open challans',
                          accentColor: pendingJobs.isNotEmpty ? AppColors.loss : AppColors.profit,
                          icon: Icons.pending_actions_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AppSectionCard(
                      title: 'What To Do Next',
                      icon: Icons.bolt_outlined,
                      child: pendingJobs.isEmpty
                          ? const Text('All clear! No pending job work challans right now.')
                          : Column(
                              children: pendingJobs.take(6).map((j) {
                                final d = _svc.daysSince(j['date'] as String?);
                                return AppStatRow(
                                  label: 'Challan #${j['ch']} • ${j['party']} (${j['stage']})',
                                  value: '${_svc.jobPendingPcs(j).toStringAsFixed(0)} pcs pending (${d}d)',
                                );
                              }).toList(),
                            ),
                    ),
                  ],
                ),

                // 2. FABRIC
                AppPageContainer(
                  title: 'Fabric Stock',
                  subtitle: 'Total m, Damaged m, Available m, Rate & Stock Days',
                  actions: [
                    AppPrimaryButton(
                      label: 'Add Fabric',
                      icon: Icons.add,
                      onPressed: _addFabricDialog,
                    ),
                  ],
                  children: [
                    if (fabrics.isEmpty)
                      const AppEmptyState(
                        icon: Icons.layers_outlined,
                        title: 'No Fabric Added Yet',
                        message: 'Tap "Add Fabric" or import your Production Manager JSON backup.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Fabric', 'Party', 'Total m', 'Damaged m', 'Available m', 'Purchase', 'Days', 'Rate'],
                        rows: fabrics.map((f) {
                          final tot = _svc.fabricTotalMeters(f);
                          final dam = _svc.fabricDamagedMeters(_state, f['id']);
                          final av = _svc.fabricAvailableMeters(_state, f);
                          return [
                            Text('${f['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${f['party'] ?? '—'}'),
                            Text('$tot m'),
                            Text('$dam m'),
                            AppStatusBadge(
                              label: '$av m',
                              tone: av <= 0 ? AppStatusTone.danger : AppStatusTone.success,
                            ),
                            Text('${f['date'] ?? '—'}'),
                            Text('${_svc.daysSince(f['date'] as String?)}d'),
                            Text('₹${f['rate'] ?? 0}'),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 3. PLANNING
                AppPageContainer(
                  title: 'Production Planning',
                  subtitle: 'Designs, per-piece consumption & 1-click Move to Job Work',
                  actions: [
                    AppPrimaryButton(
                      label: 'New Planning',
                      icon: Icons.add,
                      onPressed: _addPlanDialog,
                    ),
                  ],
                  children: [
                    if (plans.isEmpty)
                      const AppEmptyState(
                        icon: Icons.design_services_outlined,
                        title: 'No Production Plans Yet',
                        message: 'Create a plan to calculate total fabric meters & start job work.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Plan #', 'Date', 'Fabric', 'Designs', 'Total m', 'Action'],
                        rows: plans.map((p) {
                          final designs = (p['designs'] as List?) ?? const [];
                          final dSummary = designs
                              .whereType<Map>()
                              .map((d) => '${d['no']} (${d['pcs']} pcs)')
                              .join(', ');
                          return [
                            Text('#${p['no']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${p['date'] ?? '—'}'),
                            Text(_fabricName(p['fab'])),
                            Text(dSummary.isEmpty ? '—' : dSummary),
                            Text('${_svc.planTotalMeters(p)} m'),
                            AppSecondaryButton(
                              label: 'Give Work →',
                              onPressed: () => _addJobWorkDialog(planNo: (p['no'] as num?)?.toInt()),
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 4. JOB WORK
                AppPageContainer(
                  title: 'Job Work & Challans',
                  subtitle: 'Process, Party, Sent pcs, Received, Pending & Close/Reopen',
                  actions: [
                    AppPrimaryButton(
                      label: 'New Challan',
                      icon: Icons.add,
                      onPressed: () => _addJobWorkDialog(),
                    ),
                  ],
                  children: [
                    if (jobs.isEmpty)
                      const AppEmptyState(
                        icon: Icons.work_outline,
                        title: 'No Job Work Challans Yet',
                        message: 'Tap "New Challan" or start one directly from Planning.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Challan', 'Plan', 'Process', 'Part', 'Party', 'Given', 'Days', 'Sent', 'Recd', 'Pend', 'Status', 'Action'],
                        rows: jobs.asMap().entries.map((entry) {
                          final i = entry.key;
                          final j = entry.value;
                          final recd = _svc.jobReceivedPcs(j);
                          final pend = _svc.jobPendingPcs(j);
                          final closed = j['closed'] == true;
                          return [
                            Text('#${j['ch']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(j['plan'] == 0 ? '—' : '#${j['plan']}'),
                            Text('${j['stage']}'),
                            Text('${j['part']}'),
                            Text('${j['party']}'),
                            Text('${j['date']}'),
                            Text('${_svc.daysSince(j['date'] as String?)}d'),
                            Text('${j['pcs']}'),
                            Text('${recd.toStringAsFixed(0)}'),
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
                                  tooltip: closed ? 'Reopen Challan' : 'Close Challan',
                                  icon: Icon(closed ? Icons.lock_open_outlined : Icons.check_circle_outline, size: 18),
                                  onPressed: () async {
                                    jobs[i]['closed'] = !closed;
                                    _state['jobs'] = jobs;
                                    await _save('UPDATE', '${closed ? "Reopened" : "Closed"} Challan #${j['ch']}');
                                  },
                                ),
                              ],
                            ),
                          ];
                        }).toList(),
                      ),
                  ],
                ),

                // 5. FABRIC RETURN / DAMAGED
                AppPageContainer(
                  title: 'Fabric Return & Damaged Log',
                  subtitle: 'Party-wise damaged fabric & settlement tracking',
                  actions: [
                    AppPrimaryButton(
                      label: 'Add Damaged Fabric',
                      icon: Icons.add,
                      onPressed: _addDamageDialog,
                    ),
                  ],
                  children: [
                    if (damages.isEmpty)
                      const AppEmptyState(
                        icon: Icons.assignment_return_outlined,
                        title: 'No Damaged Fabric Logged',
                        message: 'Tap "Add Damaged Fabric" to track party-wise damage.',
                      )
                    else
                      AppDataTable(
                        columns: const ['Date', 'Fabric', 'Party', 'Meters', 'Reason'],
                        rows: damages
                            .map((d) => [
                                  Text('${d['date'] ?? '—'}'),
                                  Text(_fabricName(d['fab']), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text('${d['party'] ?? '—'}'),
                                  AppStatusBadge(label: '${d['m']} m', tone: AppStatusTone.danger),
                                  Text('${d['reason'] ?? '—'}'),
                                ])
                            .toList(),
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
