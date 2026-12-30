import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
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

  /// Exports Production Manager state as a clean, human-readable multi-sheet `.xlsx` workbook.
  Uint8List exportToExcelBytes(
    Map<String, dynamic> state, {
    Set<String> includedSheets = const {'fabrics', 'plans', 'jobs', 'damages'},
  }) {
    final wb = xl.Excel.createExcel();
    final defaultSheet = wb.getDefaultSheet();

    void writeSheet(String name, List<String> headers, List<List<dynamic>> rows) {
      final s = wb[name];
      s.appendRow(headers.map((h) => xl.TextCellValue(h)).toList());
      for (final r in rows) {
        s.appendRow(r.map<xl.CellValue>((v) {
          if (v is int) return xl.IntCellValue(v);
          if (v is double) return xl.DoubleCellValue(v);
          return xl.TextCellValue('${v ?? ''}');
        }).toList());
      }
    }

    final fabrics = ((state['fabrics'] as List?) ?? const []).whereType<Map>().toList();
    final fabNameById = <String, String>{
      for (final f in fabrics) '${f['id']}': '${f['name'] ?? ''}',
    };
    final fabPartyById = <String, String>{
      for (final f in fabrics) '${f['id']}': '${f['party'] ?? ''}',
    };

    if (includedSheets.contains('fabrics')) {
      final usage = computeAllFabricUsage(state);
      writeSheet(
        'Fabrics',
        ['ID', 'Fabric Name', 'Party', 'Date', 'Rate', 'Total m', 'Used m', 'Damaged m', 'Available m', 'TPs'],
        fabrics.map((f) {
          final id = '${f['id']}';
          final t = fabricTotalMeters(Map<String, dynamic>.from(f));
          final u = usage[id]?.used ?? 0;
          final d = usage[id]?.damaged ?? 0;
          final av = n2(t - u - d + ((f['repl'] as num?)?.toDouble() ?? 0));
          final tps = ((f['tps'] as List?) ?? const []).map((e) => '$e').join(', ');
          return [id, f['name'] ?? '', f['party'] ?? '', f['date'] ?? '', f['rate'] ?? 0, t, u, d, av, tps];
        }).toList(),
      );
    }

    if (includedSheets.contains('plans')) {
      final plans = ((state['plans'] as List?) ?? const []).whereType<Map>().toList();
      writeSheet(
        'Plans',
        ['Plan #', 'Date', 'Main Fabric', 'Dup Fabric', 'Inner Fabric', 'Front', 'Back', 'Sleeve', 'Bottom', 'Dupatta', 'Inner', 'Work', 'Emb Party', 'Stitch Party', 'Designs', 'Total Pcs', 'Notes'],
        plans.map((p) {
          final des = ((p['designs'] as List?) ?? const [])
              .whereType<Map>()
              .map((d) => '${d['no']}:${d['pcs']}')
              .join(', ');
          return [
            p['no'] ?? 0,
            p['date'] ?? '',
            fabNameById['${p['fab']}'] ?? '',
            fabNameById['${p['dfab']}'] ?? '',
            fabNameById['${p['ifab']}'] ?? '',
            p['f'] ?? 0,
            p['b'] ?? 0,
            p['s'] ?? 0,
            p['bt'] ?? 0,
            p['d'] ?? 0,
            p['inr'] ?? 0,
            p['w'] ?? 0,
            p['ep'] ?? '',
            p['sp'] ?? '',
            des,
            planTotalPcs(Map<String, dynamic>.from(p)),
            p['desc'] ?? '',
          ];
        }).toList(),
      );
    }

    if (includedSheets.contains('jobs')) {
      final jobs = ((state['jobs'] as List?) ?? const []).whereType<Map>().toList();
      writeSheet(
        'Job Work',
        ['Challan #', 'Plan #', 'Stage', 'Part', 'Party', 'Date', 'Sent Pcs', 'Meters', 'Inner m', 'Received Pcs', 'Short Pcs', 'Pending Pcs', 'Closed', 'Notes'],
        jobs.map((j) {
          final jm = Map<String, dynamic>.from(j);
          return [
            j['ch'] ?? 0,
            j['plan'] ?? 0,
            j['stage'] ?? '',
            j['part'] ?? '',
            j['vendor'] ?? j['party'] ?? '',
            j['date'] ?? '',
            j['pcs'] ?? 0,
            j['m'] ?? 0,
            j['im'] ?? 0,
            jobReceivedPcs(jm),
            jobShortPcs(jm),
            jobPendingPcs(jm),
            j['closed'] == true ? 'YES' : 'NO',
            j['note'] ?? '',
          ];
        }).toList(),
      );
    }

    if (includedSheets.contains('damages')) {
      final damages = ((state['damages'] as List?) ?? const []).whereType<Map>().toList();
      writeSheet(
        'Return & Damage',
        ['Challan #', 'Date', 'Return Date', 'Fabric', 'Party', 'TP', 'Meters', 'Amount Rs', 'Reason', 'Status', 'Notes'],
        damages.map((d) {
          final fid = '${d['fab']}';
          return [
            d['cn'] ?? '',
            d['d'] ?? d['date'] ?? '',
            d['rd'] ?? '',
            fabNameById[fid] ?? '',
            d['party'] ?? fabPartyById[fid] ?? '',
            d['tp'] ?? '',
            d['m'] ?? 0,
            d['amt'] ?? 0,
            d['reason'] ?? '',
            d['st'] ?? d['status'] ?? 'Pending',
            d['note'] ?? '',
          ];
        }).toList(),
      );
    }

    if (defaultSheet != null && wb.sheets.containsKey(defaultSheet) && wb.sheets.length > 1) {
      wb.delete(defaultSheet);
    }
    return Uint8List.fromList(wb.encode()!);
  }

  /// Imports Production Manager `.xlsx` workbook exported by [exportToExcelBytes].
  Map<String, dynamic> importFromExcelBytes(List<int> bytes) {
    final wb = xl.Excel.decodeBytes(bytes);
    final fabrics = <Map<String, dynamic>>[];
    final fabIdByName = <String, dynamic>{};

    String cStr(List<xl.Data?> row, int i) =>
        (i >= 0 && i < row.length) ? (row[i]?.value?.toString().trim() ?? '') : '';
    double cNum(List<xl.Data?> row, int i) => double.tryParse(cStr(row, i)) ?? 0;

    final fabSheet = wb.tables['Fabrics'];
    if (fabSheet != null) {
      for (final r in fabSheet.rows.skip(1)) {
        final name = cStr(r, 1);
        if (name.isEmpty) continue;
        final rawId = cStr(r, 0);
        final id = int.tryParse(rawId) ?? (rawId.isEmpty ? DateTime.now().millisecondsSinceEpoch + fabrics.length : rawId);
        final tps = cStr(r, 9)
            .split(',')
            .map((x) => double.tryParse(x.trim()))
            .whereType<double>()
            .toList();
        fabrics.add({
          'id': id,
          'name': name,
          'party': cStr(r, 2),
          'date': cStr(r, 3),
          'rate': cNum(r, 4),
          'tps': tps,
        });
        fabIdByName[name.toLowerCase()] = id;
      }
    }

    final plans = <Map<String, dynamic>>[];
    final planSheet = wb.tables['Plans'];
    if (planSheet != null) {
      for (final r in planSheet.rows.skip(1)) {
        final no = cNum(r, 0).round();
        if (no <= 0) continue;
        final designs = <Map<String, dynamic>>[];
        for (final part in cStr(r, 14).split(',')) {
          final kv = part.trim().split(':');
          if (kv.length == 2) {
            designs.add({'no': kv[0].trim(), 'pcs': int.tryParse(kv[1].trim()) ?? 0});
          }
        }
        plans.add({
          'no': no,
          'date': cStr(r, 1),
          'fab': fabIdByName[cStr(r, 2).toLowerCase()],
          'dfab': fabIdByName[cStr(r, 3).toLowerCase()],
          'ifab': fabIdByName[cStr(r, 4).toLowerCase()],
          'f': cNum(r, 5),
          'b': cNum(r, 6),
          's': cNum(r, 7),
          'bt': cNum(r, 8),
          'd': cNum(r, 9),
          'inr': cNum(r, 10),
          'w': cNum(r, 11),
          'ep': cStr(r, 12),
          'sp': cStr(r, 13),
          'designs': designs,
          'desc': cStr(r, 16),
        });
      }
    }

    final jobs = <Map<String, dynamic>>[];
    var maxCh = 0;
    final jobSheet = wb.tables['Job Work'];
    if (jobSheet != null) {
      for (final r in jobSheet.rows.skip(1)) {
        final ch = cNum(r, 0).round();
        if (ch <= 0) continue;
        if (ch > maxCh) maxCh = ch;
        final recPcs = cNum(r, 9);
        final dt = cStr(r, 5);
        jobs.add({
          'id': DateTime.now().millisecondsSinceEpoch + jobs.length,
          'ch': ch,
          'plan': cNum(r, 1).round(),
          'stage': cStr(r, 2),
          'part': cStr(r, 3),
          'vendor': cStr(r, 4),
          'party': cStr(r, 4),
          'date': dt,
          'pcs': cNum(r, 6).round(),
          'm': cNum(r, 7),
          'im': cNum(r, 8),
          'rc': recPcs > 0 ? [{'d': dt, 'p': recPcs}] : <dynamic>[],
          'closed': cStr(r, 12).toUpperCase() == 'YES',
          'note': cStr(r, 13),
        });
      }
    }

    final damages = <Map<String, dynamic>>[];
    final damSheet = wb.tables['Return & Damage'];
    if (damSheet != null) {
      for (final r in damSheet.rows.skip(1)) {
        final m = cNum(r, 6);
        if (m <= 0) continue;
        final st = cStr(r, 9);
        damages.add({
          'id': DateTime.now().millisecondsSinceEpoch + damages.length,
          'cn': int.tryParse(cStr(r, 0)) ?? cStr(r, 0),
          'd': cStr(r, 1),
          'date': cStr(r, 1),
          'rd': cStr(r, 2),
          'fab': fabIdByName[cStr(r, 3).toLowerCase()],
          'party': cStr(r, 4),
          'tp': int.tryParse(cStr(r, 5)) ?? cStr(r, 5),
          'm': m,
          'amt': cNum(r, 7),
          'reason': cStr(r, 8),
          'st': st,
          'status': st,
          'settled': st.toLowerCase().contains('settl') || st.toLowerCase().contains('money'),
          'note': cStr(r, 10),
        });
      }
    }

    return {
      'fabrics': fabrics,
      'plans': plans,
      'jobs': jobs,
      'inward': <dynamic>[],
      'returns': <dynamic>[],
      'damages': damages,
      'nextChallanNo': maxCh + 1,
      'nextReturnChallanNo': damages.length + 1,
    };
  }
}
