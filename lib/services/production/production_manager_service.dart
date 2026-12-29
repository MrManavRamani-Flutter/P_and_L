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
      return {
        'fabrics': List<dynamic>.from((raw['fabrics'] as List?) ?? const []),
        'plans': List<dynamic>.from((raw['plans'] as List?) ?? const []),
        'jobs': List<dynamic>.from((raw['jobs'] as List?) ?? const []),
        'inward': List<dynamic>.from((raw['inward'] as List?) ?? const []),
        'returns': List<dynamic>.from((raw['returns'] as List?) ?? const []),
        'damages': List<dynamic>.from((raw['damages'] as List?) ?? const []),
        'nextChallanNo': (raw['nextChallanNo'] as num?)?.toInt() ?? 1,
      };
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

  double fabricTotalMeters(Map<String, dynamic> f) {
    final tps = (f['tps'] as List?) ?? const [];
    return n2(tps.fold<double>(0, (s, v) => s + ((v as num?)?.toDouble() ?? 0)));
  }

  double fabricDamagedMeters(Map<String, dynamic> state, dynamic fabricId) {
    final damages = (state['damages'] as List?) ?? const [];
    double sum = 0;
    for (final d in damages) {
      if (d is Map && d['fab'] == fabricId) {
        sum += (d['m'] as num?)?.toDouble() ?? 0;
      }
    }
    return n2(sum);
  }

  double fabricUsedMeters(Map<String, dynamic> state, dynamic fabricId) {
    final jobs = (state['jobs'] as List?) ?? const [];
    final plans = (state['plans'] as List?) ?? const [];
    double u = 0;
    for (final j in jobs) {
      if (j is! Map) continue;
      if (j['stage'] == 'Press') continue;
      final p = plans.cast<Map?>().firstWhere(
            (x) => x != null && x['no'] == j['plan'],
            orElse: () => null,
          );
      if (p == null) continue;
      final part = j['part'];
      final fid = part == 'Dupatta'
          ? p['dfab']
          : part == 'Inner'
              ? p['ifab']
              : p['fab'];
      if (fid == fabricId) {
        final sentM = (j['m'] as num?)?.toDouble() ?? 0;
        final retM = (j['fr'] as num?)?.toDouble() ?? 0;
        u += max(0, sentM - retM);
      }
      if (j['im'] != null && p['ifab'] == fabricId) {
        u += (j['im'] as num?)?.toDouble() ?? 0;
      }
    }
    return n2(u);
  }

  double fabricAvailableMeters(Map<String, dynamic> state, Map<String, dynamic> f) {
    final id = f['id'];
    final repl = (f['repl'] as num?)?.toDouble() ?? 0;
    return n2(fabricTotalMeters(f) - fabricUsedMeters(state, id) - fabricDamagedMeters(state, id) + repl);
  }

  int daysSince(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return 0;
    final dt = DateTime.tryParse(isoDate);
    if (dt == null) return 0;
    return max(0, DateTime.now().difference(dt).inDays);
  }

  double jobReceivedPcs(Map<String, dynamic> j) {
    final recs = (j['rec'] as List?) ?? const [];
    if (recs.isNotEmpty) {
      return n2(recs.fold<double>(0, (s, r) => s + ((r is Map ? (r['pcs'] as num?)?.toDouble() : 0) ?? 0)));
    }
    return (j['recPcs'] as num?)?.toDouble() ?? 0;
  }

  double jobPendingPcs(Map<String, dynamic> j) {
    final sent = (j['pcs'] as num?)?.toDouble() ?? 0;
    return max(0, n2(sent - jobReceivedPcs(j)));
  }

  double planTotalMeters(Map<String, dynamic> p) {
    final front = (p['f'] as num?)?.toDouble() ?? 0;
    final back = (p['b'] as num?)?.toDouble() ?? 0;
    final sleeve = (p['s'] as num?)?.toDouble() ?? 0;
    final bottom = (p['bt'] as num?)?.toDouble() ?? 0;
    final dupatta = (p['d'] as num?)?.toDouble() ?? 0;
    final inner = (p['inr'] as num?)?.toDouble() ?? 0;
    final perPc = front + back + sleeve + bottom + dupatta + inner;
    final designs = (p['designs'] as List?) ?? const [];
    final totalPcs = designs.fold<double>(
      0,
      (s, d) => s + ((d is Map ? (d['pcs'] as num?)?.toDouble() : 0) ?? 0),
    );
    return n2(totalPcs * perPc);
  }
}
