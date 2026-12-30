import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../security/audit_log_service.dart';

/// SQLite-backed **Production Manager** store (mirrors `Production Manager.html`
/// `pm2` schema 1-to-1 while staying 100% synced inside Google Drive backups!).
///
/// Stored in `production_manager_docs` (`doc_key = 'pm_state_v1'`) so:
/// - ZERO changes to existing Stock / In-Sale / Silai / EMB tables.
/// - Automatically backed up & restored inside every Daily/Weekly/Monthly/Yearly `.db`.
/// - Automatically synced via `MergeEngine` across Windows, macOS, Android & iOS.
class ProductionManagerService {
  ProductionManagerService._();
  static final ProductionManagerService instance = ProductionManagerService._();
  static const String _docKey = 'pm_state_v1';
  bool _tableReady = false;

  Future<void> _ensureTable(Database db) async {
    if (_tableReady) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS production_manager_docs (
        doc_key TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        device_id TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    _tableReady = true;
  }

  Map<String, dynamic> emptyState() => <String, dynamic>{
        'fabrics': <dynamic>[],
        'plans': <dynamic>[],
        'jobs': <dynamic>[],
        'inward': <dynamic>[],
        'returns': <dynamic>[],
        'damages': <dynamic>[],
        'nextChallanNo': 1,
        'nextReturnChallanNo': 1,
      };

  Future<Map<String, dynamic>> loadState() async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);
    final rows = await db.query(
      'production_manager_docs',
      where: 'doc_key = ?',
      whereArgs: [_docKey],
      limit: 1,
    );
    if (rows.isEmpty) return emptyState();
    try {
      final raw = jsonDecode(rows.first['payload_json'] as String) as Map<String, dynamic>;
      return normalizeState(raw);
    } catch (_) {
      return emptyState();
    }
  }

  Future<void> saveState(
    Map<String, dynamic> state, {
    String action = 'UPDATE',
    String summary = 'Production Manager data updated',
  }) async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);
    final now = AppDateUtils.nowIsoUtc();
    await db.insert(
      'production_manager_docs',
      {
        'doc_key': _docKey,
        'payload_json': jsonEncode(state),
        'device_id': DeviceInfoUtils.deviceId,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await AuditLogService.instance.log(
      action: action,
      table: 'production_manager',
      recordId: _docKey,
      summary: summary,
    );
  }

  // --- Exact formulas mirroring `Production Manager.html` ---
  double n2(num x) => (x * 100).round() / 100.0;

  int nextPlanNo(Map<String, dynamic> state) {
    final plans = (state['plans'] as List?) ?? const [];
    var maxNo = 0;
    for (final p in plans) {
      if (p is Map) {
        final no = (p['no'] as num?)?.toInt() ?? 0;
        if (no > maxNo) maxNo = no;
      }
    }
    return maxNo + 1;
  }

  double fabricTotalMeters(Map<String, dynamic> f) {
    final tps = (f['tps'] as List?) ?? const [];
    return n2(tps.fold<double>(0, (s, v) => s + ((v as num?)?.toDouble() ?? 0)));
  }

  /// Single O(J + P + D) linear pass computing used & damaged meters for ALL fabrics.
  /// Keys are stringified (`'$id'`) so int vs String fabric IDs in JSON match 100%.
  Map<String, ({double used, double damaged})> computeAllFabricUsage(Map<String, dynamic> state) {
    final jobs = (state['jobs'] as List?) ?? const [];
    final plans = (state['plans'] as List?) ?? const [];
    final damages = (state['damages'] as List?) ?? const [];

    final planByNo = <String, Map>{};
    for (final p in plans) {
      if (p is Map && p['no'] != null) planByNo['${p['no']}'] = p;
    }

    final usedMap = <String, double>{};
    for (final j in jobs) {
      if (j is! Map) continue;
      final stage = '${j['stage'] ?? ''}'.trim().toLowerCase();
      if (stage == 'press') continue;
      final p = planByNo['${j['plan']}'];
      if (p == null) continue;
      final part = '${j['part'] ?? ''}'.trim().toLowerCase();
      final fid = part == 'dupatta'
          ? p['dfab']
          : part == 'inner'
              ? p['ifab']
              : p['fab'];
      if (fid != null && '$fid'.isNotEmpty) {
        final key = '$fid';
        final sentM = (j['m'] as num?)?.toDouble() ?? 0;
        final retM = (j['fr'] as num?)?.toDouble() ?? 0;
        usedMap[key] = (usedMap[key] ?? 0) + max(0, sentM - retM);
      }
      if (j['im'] != null && p['ifab'] != null && '${p['ifab']}'.isNotEmpty) {
        final ikey = '${p['ifab']}';
        usedMap[ikey] = (usedMap[ikey] ?? 0) + ((j['im'] as num?)?.toDouble() ?? 0);
      }
    }

    final damMap = <String, double>{};
    for (final d in damages) {
      if (d is Map && d['fab'] != null && '${d['fab']}'.isNotEmpty) {
        final key = '${d['fab']}';
        damMap[key] = (damMap[key] ?? 0) + ((d['m'] as num?)?.toDouble() ?? 0);
      }
    }

    final allIds = <String>{...usedMap.keys, ...damMap.keys};
    return {
      for (final id in allIds)
        id: (used: n2(usedMap[id] ?? 0), damaged: n2(damMap[id] ?? 0)),
    };
  }

  double fabricDamagedMeters(Map<String, dynamic> state, dynamic fabricId) {
    if (fabricId == null) return 0;
    final key = '$fabricId';
    final damages = (state['damages'] as List?) ?? const [];
    double sum = 0;
    for (final d in damages) {
      if (d is Map && '${d['fab']}' == key) {
        sum += (d['m'] as num?)?.toDouble() ?? 0;
      }
    }
    return n2(sum);
  }

  double fabricUsedMeters(Map<String, dynamic> state, dynamic fabricId) {
    if (fabricId == null) return 0;
    return computeAllFabricUsage(state)['$fabricId']?.used ?? 0.0;
  }

  double fabricAvailableMeters(Map<String, dynamic> state, Map<String, dynamic> f) {
    final id = f['id'];
    final repl = (f['repl'] as num?)?.toDouble() ?? 0;
    return n2(fabricTotalMeters(f) - fabricUsedMeters(state, id) - fabricDamagedMeters(state, id) + repl);
  }

  double fabricAvailableValue(Map<String, dynamic> state, Map<String, dynamic> f) {
    final rate = double.tryParse('${f['rate'] ?? 0}') ?? 0;
    return n2(max(0, fabricAvailableMeters(state, f)) * rate);
  }

  double fabricTotalValue(Map<String, dynamic> f) {
    final rate = double.tryParse('${f['rate'] ?? 0}') ?? 0;
    return n2(fabricTotalMeters(f) * rate);
  }

  int daysSince(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return 0;
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return 0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    return max(0, today.difference(target).inDays);
  }

  double jobReceivedPcs(Map<String, dynamic> j) {
    // Support both `rc: [{"d": ..., "p": ...}]` (Production Manager HTML/JSON)
    // and `rec: [{"date": ..., "pcs": ...}]` (App legacy)
    final rcs = (j['rc'] as List?) ?? const [];
    if (rcs.isNotEmpty) {
      return n2(rcs.fold<double>(
        0,
        (s, r) => s + ((r is Map ? ((r['p'] ?? r['pcs']) as num?)?.toDouble() : 0) ?? 0),
      ));
    }
    final recs = (j['rec'] as List?) ?? const [];
    if (recs.isNotEmpty) {
      return n2(recs.fold<double>(
        0,
        (s, r) => s + ((r is Map ? ((r['pcs'] ?? r['p']) as num?)?.toDouble() : 0) ?? 0),
      ));
    }
    return (j['recPcs'] as num?)?.toDouble() ?? 0;
  }

  double jobPendingPcs(Map<String, dynamic> j) {
    if (j['closed'] == true) return 0;
    final sent = (j['pcs'] as num?)?.toDouble() ?? 0;
    return max(0, n2(sent - jobReceivedPcs(j)));
  }

  double jobShortPcs(Map<String, dynamic> j) {
    if (j['closed'] != true) return 0;
    final sent = (j['pcs'] as num?)?.toDouble() ?? 0;
    return max(0, n2(sent - jobReceivedPcs(j)));
  }

  Map<String, ({int challans, double pendingPcs})> pendingByStage(Map<String, dynamic> state) {
    final jobs = (state['jobs'] as List?) ?? const [];
    final out = <String, ({int challans, double pendingPcs})>{};
    for (final j in jobs) {
      if (j is! Map || j['closed'] == true) continue;
      final jm = Map<String, dynamic>.from(j);
      final pend = jobPendingPcs(jm);
      if (pend <= 0) continue;
      final stage = '${j['stage'] ?? 'Job Work'}'.trim();
      final key = stage.isEmpty ? 'Job Work' : stage;
      final prev = out[key] ?? (challans: 0, pendingPcs: 0.0);
      out[key] = (challans: prev.challans + 1, pendingPcs: n2(prev.pendingPcs + pend));
    }
    return out;
  }

  double planTotalPcs(Map<String, dynamic> p) {
    final designs = (p['designs'] as List?) ?? const [];
    return n2(designs.fold<double>(
      0,
      (s, d) => s + ((d is Map ? (d['pcs'] as num?)?.toDouble() : 0) ?? 0),
    ));
  }

  double planTotalMeters(Map<String, dynamic> p) {
    final front = (p['f'] as num?)?.toDouble() ?? 0;
    final back = (p['b'] as num?)?.toDouble() ?? 0;
    final sleeve = (p['s'] as num?)?.toDouble() ?? 0;
    final bottom = (p['bt'] as num?)?.toDouble() ?? 0;
    final dupatta = (p['d'] as num?)?.toDouble() ?? 0;
    final inner = (p['inr'] as num?)?.toDouble() ?? 0;
    final perPc = front + back + sleeve + bottom + dupatta + inner;
    return n2(planTotalPcs(p) * perPc);
  }

  String exportJsonString(Map<String, dynamic> state) {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(state);
  }

  Map<String, dynamic> normalizeState(Map<String, dynamic> raw) {
    // Support both `damages` (App) and `dret` (Production Manager HTML/JSON backup)
    final rawDamages = (raw['damages'] as List?) ?? (raw['dret'] as List?) ?? const [];
    final normalizedDamages = rawDamages.whereType<Map>().map((d) {
      final m = Map<String, dynamic>.from(d);
      // Normalize date/status keys so both HTML JSON & App UI work seamlessly
      m['date'] ??= m['d'] ?? m['rd'] ?? '';
      m['d'] ??= m['date'];
      final st = '${m['st'] ?? m['status'] ?? ''}'.trim();
      final isSettled = st.toLowerCase().contains('money') ||
          st.toLowerCase().contains('replac') ||
          st.toLowerCase().contains('settl') ||
          m['settled'] == true;
      m['settled'] ??= isSettled;
      m['status'] ??= st.isNotEmpty ? st : (isSettled ? 'Settled' : 'Pending');
      return m;
    }).toList();

    return {
      'fabrics': List<dynamic>.from((raw['fabrics'] as List?) ?? const []),
      'plans': List<dynamic>.from((raw['plans'] as List?) ?? const []),
      'jobs': List<dynamic>.from((raw['jobs'] as List?) ?? const []),
      'inward': List<dynamic>.from((raw['inward'] as List?) ?? const []),
      'returns': List<dynamic>.from((raw['returns'] as List?) ?? const []),
      'damages': normalizedDamages,
      'nextChallanNo': (raw['nextChallanNo'] as num?)?.toInt() ??
          ((raw['chn'] as num?)?.toInt() ?? 0) + 1,
      'nextReturnChallanNo': (raw['nextReturnChallanNo'] as num?)?.toInt() ??
          ((raw['rcn'] as num?)?.toInt() ?? 0) + 1,
    };
  }
}
