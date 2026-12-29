import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/google_drive_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../drive/google_drive_service.dart';

class AuditLogEntry {
  final String auditUuid;
  final String userName;
  final String deviceId;
  final String action;
  final String tableName;
  final String recordId;
  final String summary;
  final String createdAt;

  const AuditLogEntry({
    required this.auditUuid,
    required this.userName,
    required this.deviceId,
    required this.action,
    required this.tableName,
    required this.recordId,
    required this.summary,
    required this.createdAt,
  });

  factory AuditLogEntry.fromMap(Map<String, Object?> m) => AuditLogEntry(
        auditUuid: (m['audit_uuid'] as String?) ?? '',
        userName: (m['user_name'] as String?) ?? 'Unknown',
        deviceId: (m['device_id'] as String?) ?? 'UNKNOWN',
        action: (m['action'] as String?) ?? 'INFO',
        tableName: (m['table_name'] as String?) ?? '',
        recordId: (m['record_id'] as String?) ?? '',
        summary: (m['summary'] as String?) ?? '',
        createdAt: (m['created_at'] as String?) ?? '',
      );
}

class DeviceProfileRecord {
  final String deviceId;
  final String userName;
  final String phoneNumber;
  final String platform;
  final String firstSeenAt;
  final String lastSeenAt;

  const DeviceProfileRecord({
    required this.deviceId,
    required this.userName,
    required this.phoneNumber,
    required this.platform,
    required this.firstSeenAt,
    required this.lastSeenAt,
  });

  factory DeviceProfileRecord.fromMap(Map<String, Object?> m) => DeviceProfileRecord(
        deviceId: (m['device_id'] as String?) ?? 'UNKNOWN',
        userName: (m['user_name'] as String?) ?? 'Unknown',
        phoneNumber: (m['phone_number'] as String?) ?? '',
        platform: (m['platform'] as String?) ?? '',
        firstSeenAt: (m['first_seen_at'] as String?) ?? '',
        lastSeenAt: (m['last_seen_at'] as String?) ?? '',
      );
}

class TopProductStat {
  final String skuCode;
  final int soldQty;
  final int revenuePaise;

  const TopProductStat({
    required this.skuCode,
    required this.soldQty,
    required this.revenuePaise,
  });
}

class OwnerAnalytics {
  final int totalSkus;
  final int uniqueDesigns;
  final int totalProductionInward;
  final int totalOrdersOutward;
  final int stockValuation2026Paise;
  final int estimatedRevenue2026Paise;
  final int outOfStockCount;
  final int silaiPending;
  final int embPending;
  final List<MapEntry<String, int>> dailyProduction;
  final List<MapEntry<String, int>> dailyOrders;
  final List<TopProductStat> topProducts;
  final List<MapEntry<String, int>> topChannels;
  final List<String> suggestions;

  const OwnerAnalytics({
    required this.totalSkus,
    required this.uniqueDesigns,
    required this.totalProductionInward,
    required this.totalOrdersOutward,
    required this.stockValuation2026Paise,
    required this.estimatedRevenue2026Paise,
    required this.outOfStockCount,
    required this.silaiPending,
    required this.embPending,
    required this.dailyProduction,
    required this.dailyOrders,
    required this.topProducts,
    required this.topChannels,
    required this.suggestions,
  });
}

class StorageStats {
  final int liveDbBytes;
  final int externalBackupBytes;
  final int externalBackupFileCount;
  final String externalBackupPath;
  final Map<String, int> tableRowCounts;

  const StorageStats({
    required this.liveDbBytes,
    required this.externalBackupBytes,
    required this.externalBackupFileCount,
    required this.externalBackupPath,
    required this.tableRowCounts,
  });
}

/// Secret Owner/Developer Audit Log & Gate Service.
///
/// - Tracks WHO (`user_name` + `device_id`) added, edited, deleted, backed up,
///   or synced data — and WHEN (`created_at`).
/// - Protected by a device-local salted SHA-256 Owner Dev PIN (`dev_owner_gate.json`)
///   so NO hardcoded password exists in Git and nobody else can open the hidden door!
class AuditLogService {
  AuditLogService._();
  static final AuditLogService instance = AuditLogService._();
  static const _uuid = Uuid();
  bool _tableReady = false;

  /// Live notifier so the sidebar avatar & name update immediately after edits.
  final ValueNotifier<String> operatorNameNotifier = ValueNotifier<String>('User');

  Future<void> _ensureTable(Database db) async {
    if (_tableReady) return;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_logs (
        audit_uuid TEXT PRIMARY KEY,
        user_name TEXT NOT NULL,
        device_id TEXT NOT NULL,
        action TEXT NOT NULL,
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        summary TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_audit_created ON audit_logs(created_at DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_profiles (
        device_id TEXT PRIMARY KEY,
        user_name TEXT NOT NULL,
        phone_number TEXT NOT NULL,
        platform TEXT NOT NULL,
        first_seen_at TEXT NOT NULL,
        last_seen_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    _tableReady = true;
  }

  Future<File> _gateFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, 'dev_owner_gate.json'));
  }

  Future<Map<String, dynamic>> _readGate() async {
    try {
      final f = await _gateFile();
      if (await f.exists()) {
        return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeGate(Map<String, dynamic> data) async {
    final f = await _gateFile();
    await f.writeAsString(jsonEncode(data), flush: true);
  }

  String _hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt::$pin')).toString();
  }

  Future<bool> hasOwnerPin() async {
    final g = await _readGate();
    return (g['pin_hash'] as String?)?.isNotEmpty ?? false;
  }

  Future<void> setOwnerPin(String pin) async {
    final rand = Random.secure();
    final salt = base64UrlEncode(List<int>.generate(16, (_) => rand.nextInt(256)));
    final g = await _readGate();
    g['salt'] = salt;
    g['pin_hash'] = _hashPin(pin.trim(), salt);
    await _writeGate(g);
  }

  Future<bool> verifyOwnerPin(String pin) async {
    final g = await _readGate();
    final salt = g['salt'] as String?;
    final hash = g['pin_hash'] as String?;
    if (salt == null || hash == null) return false;
    return _hashPin(pin.trim(), salt) == hash;
  }

  Future<String> getActiveOperator() async {
    final g = await _readGate();
    final saved = (g['operator_name'] as String?)?.trim();
    if (saved != null && saved.isNotEmpty) {
      operatorNameNotifier.value = saved;
      return saved;
    }
    final fallback = 'Owner (${DeviceInfoUtils.deviceId})';
    operatorNameNotifier.value = fallback;
    return fallback;
  }

  Future<String> getActivePhone() async {
    final g = await _readGate();
    return (g['phone_number'] as String?)?.trim() ?? '';
  }

  Future<void> setActiveOperator(String name) async {
    final clean = name.trim();
    final g = await _readGate();
    g['operator_name'] = clean;
    await _writeGate(g);
    operatorNameNotifier.value = clean;
  }

  /// Checks whether the first-time user profile (Name & Phone) is completed on THIS device.
  Future<bool> hasCompletedProfile() async {
    final g = await _readGate();
    return g['profile_completed'] == true;
  }

  /// Saves Name & Phone for THIS device (locally + synced `device_profiles` SQLite table).
  /// Never stores passwords/PINs in SQLite!
  Future<void> saveDeviceProfile({
    required String userName,
    required String phoneNumber,
  }) async {
    final cleanName = userName.trim();
    final cleanPhone = phoneNumber.trim();
    final now = AppDateUtils.nowIsoUtc();
    final devId = DeviceInfoUtils.deviceId;
    final platform = Platform.operatingSystem;

    final g = await _readGate();
    final prevName = (g['operator_name'] as String?)?.trim() ?? '';
    final prevPhone = (g['phone_number'] as String?)?.trim() ?? '';
    final wasCompleted = g['profile_completed'] == true;
    g['operator_name'] = cleanName;
    g['phone_number'] = cleanPhone;
    g['profile_completed'] = true;
    await _writeGate(g);
    operatorNameNotifier.value = cleanName;

    final db = await AppDatabase.instance.database;
    await _ensureTable(db);
    final existing = await db.query(
      'device_profiles',
      where: 'device_id = ?',
      whereArgs: [devId],
      limit: 1,
    );
    final firstSeen =
        existing.isNotEmpty ? (existing.first['first_seen_at'] as String? ?? now) : now;
    await db.insert(
      'device_profiles',
      {
        'device_id': devId,
        'user_name': cleanName,
        'phone_number': cleanPhone,
        'platform': platform,
        'first_seen_at': firstSeen,
        'last_seen_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await log(
      action: wasCompleted ? 'UPDATE' : 'CREATE',
      table: 'device_profiles',
      recordId: devId,
      summary: wasCompleted
          ? 'Profile updated: "$prevName" ($prevPhone) → "$cleanName" ($cleanPhone)'
          : 'Profile setup saved: $cleanName ($cleanPhone)',
    );
  }

  Future<List<DeviceProfileRecord>> getDeviceProfiles() async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);
    final rows = await db.query('device_profiles', orderBy: 'last_seen_at DESC');
    return rows.map(DeviceProfileRecord.fromMap).toList();
  }

  /// Pulls remote `Logs/users_directory.json` from Google Drive, merges it with
  /// local `device_profiles` (by latest `last_seen_at`), saves every user into
  /// local SQLite `device_profiles`, and uploads the unified directory back!
  /// NO passwords/PINs ever leave any device! Works on all 4 platforms.
  Future<int> syncUsersDirectoryWithDrive() async {
    try {
      final db = await AppDatabase.instance.database;
      await _ensureTable(db);

      // 1. Download existing remote directory (if present) and merge into local SQLite.
      try {
        final files = await GoogleDriveService.instance.listFilesInPath(
          const [GoogleDriveConfig.logsFolder],
        );
        final match = files.where((f) => f.name == 'users_directory.json').toList();
        if (match.isNotEmpty && match.first.id != null) {
          final baseDir = await AppDatabase.instance.getAppStorageDir();
          final tmp = File(p.join(baseDir.path, 'remote_users_directory.json'));
          await GoogleDriveService.instance.downloadFile(
            driveFileId: match.first.id!,
            destinationPath: tmp.path,
          );
          final parsed = jsonDecode(await tmp.readAsString());
          if (parsed is Map && parsed['users'] is List) {
            for (final item in (parsed['users'] as List)) {
              if (item is! Map) continue;
              final devId = (item['device_id'] as String?)?.trim() ?? '';
              if (devId.isEmpty) continue;
              final remoteLast = (item['last_seen_at'] as String?) ?? '';
              final localRows = await db.query(
                'device_profiles',
                where: 'device_id = ?',
                whereArgs: [devId],
                limit: 1,
              );
              final localLast = localRows.isNotEmpty
                  ? ((localRows.first['last_seen_at'] as String?) ?? '')
                  : '';
              if (localRows.isEmpty || remoteLast.compareTo(localLast) > 0) {
                await db.insert(
                  'device_profiles',
                  {
                    'device_id': devId,
                    'user_name': (item['user_name'] as String?) ?? 'User',
                    'phone_number': (item['phone_number'] as String?) ?? '',
                    'platform': (item['platform'] as String?) ?? '',
                    'first_seen_at': (item['first_seen_at'] as String?) ?? remoteLast,
                    'last_seen_at': remoteLast,
                    'updated_at': remoteLast,
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );
              }
            }
          }
          if (await tmp.exists()) await tmp.delete();
        }
      } catch (_) {}

      // 2. Write merged directory (all users from all platforms!) and upload in-place.
      final profiles = await getDeviceProfiles();
      final logs = await getRecentLogs(limit: 500);
      final actionCounts = <String, int>{};
      for (final l in logs) {
        actionCounts[l.deviceId] = (actionCounts[l.deviceId] ?? 0) + 1;
      }
      final payload = {
        'updated_at': AppDateUtils.nowIsoUtc(),
        'total_users_devices': profiles.length,
        'users': profiles
            .map((u) => {
                  'device_id': u.deviceId,
                  'user_name': u.userName,
                  'phone_number': u.phoneNumber,
                  'platform': u.platform,
                  'first_seen_at': u.firstSeenAt,
                  'last_seen_at': u.lastSeenAt,
                  'total_logged_actions': actionCounts[u.deviceId] ?? 0,
                })
            .toList(),
      };
      final baseDir = await AppDatabase.instance.getAppStorageDir();
      final f = File(p.join(baseDir.path, 'users_directory.json'));
      await f.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
      await GoogleDriveService.instance.uploadOrReplaceFile(
        localFile: f,
        folderSegments: const [GoogleDriveConfig.logsFolder],
        remoteFileName: 'users_directory.json',
      );
      return profiles.length;
    } catch (_) {
      return 0;
    }
  }

  /// Backward-compatible wrapper used by scheduler.
  Future<void> uploadUsersDirectoryToDrive() async {
    await syncUsersDirectoryWithDrive();
  }

  /// Owner-only private device nicknames — stored ONLY inside `dev_owner_gate.json`
  /// on THIS device. NEVER synced or visible to anyone else!
  Future<Map<String, String>> getDeviceNicknames() async {
    final g = await _readGate();
    final raw = g['device_nicknames'];
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    return <String, String>{};
  }

  Future<void> setDeviceNickname(String deviceId, String nickname) async {
    final g = await _readGate();
    final map = Map<String, String>.from(await getDeviceNicknames());
    if (nickname.trim().isEmpty) {
      map.remove(deviceId);
    } else {
      map[deviceId] = nickname.trim();
    }
    g['device_nicknames'] = map;
    await _writeGate(g);
  }

  /// Safely records an audit trail entry (never crashes calling operation).
  Future<void> log({
    required String action,
    required String table,
    required String recordId,
    required String summary,
  }) async {
    try {
      final db = await AppDatabase.instance.database;
      await _ensureTable(db);
      final user = await getActiveOperator();
      await db.insert(
        'audit_logs',
        {
          'audit_uuid': _uuid.v4(),
          'user_name': user,
          'device_id': DeviceInfoUtils.deviceId,
          'action': action.toUpperCase(),
          'table_name': table,
          'record_id': recordId,
          'summary': summary,
          'created_at': AppDateUtils.nowIsoUtc(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    } catch (_) {}
  }

  Future<List<AuditLogEntry>> getRecentLogs({int limit = 250}) async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);
    final rows = await db.query(
      'audit_logs',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(AuditLogEntry.fromMap).toList();
  }

  Future<List<Map<String, Object?>>> getMergeLogs({int limit = 50}) async {
    try {
      final db = await AppDatabase.instance.database;
      return await db.query(
        DbConstants.tableMergeLogs,
        orderBy: 'created_at DESC',
        limit: limit,
      );
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, Object?>>> getConflictLogs({int limit = 50}) async {
    try {
      final db = await AppDatabase.instance.database;
      return await db.query(
        DbConstants.tableConflictLogs,
        orderBy: 'detected_at DESC',
        limit: limit,
      );
    } catch (_) {
      return [];
    }
  }

  Future<StorageStats> getStorageStats() async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);

    var liveBytes = 0;
    try {
      final f = File(db.path);
      if (await f.exists()) liveBytes = await f.length();
    } catch (_) {}

    final extDir = await AppDatabase.instance.getExternalBackupDir();
    var extBytes = 0;
    var extCount = 0;
    try {
      if (await extDir.exists()) {
        await for (final entity in extDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            extCount++;
            extBytes += await entity.length();
          }
        }
      }
    } catch (_) {}

    final counts = <String, int>{};
    const tables = [
      'skus',
      'stock_movements',
      'portal_sales',
      'silai_programs',
      'silai_lots',
      'emb_programs',
      'monthly_stock_snapshots',
      'audit_logs',
      DbConstants.tableMergeLogs,
      DbConstants.tableConflictLogs,
    ];
    for (final t in tables) {
      try {
        final r = await db.rawQuery('SELECT COUNT(*) AS cnt FROM $t');
        counts[t] = (r.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {
        counts[t] = 0;
      }
    }

    return StorageStats(
      liveDbBytes: liveBytes,
      externalBackupBytes: extBytes,
      externalBackupFileCount: extCount,
      externalBackupPath: extDir.path,
      tableRowCounts: counts,
    );
  }

  /// Owner-only live business analytics: products, unique designs, production,
  /// orders, daily 14-day progress charts, top sellers, P&L estimates & tips.
  Future<OwnerAnalytics> getOwnerAnalytics() async {
    final db = await AppDatabase.instance.database;
    await _ensureTable(db);

    final skuRows = await db.query('skus', where: 'is_deleted = 0');
    final movRows = await db.query('stock_movements', where: 'is_deleted = 0');
    final saleRows = await db.query('portal_sales', where: 'is_deleted = 0');
    final silaiRows = await db.query('silai_programs', where: 'is_deleted = 0');
    final lotRows = await db.query('silai_lots', where: 'is_deleted = 0');
    final embRows = await db.query('emb_programs', where: 'is_deleted = 0');

    final designs = <String>{};
    final price26BySku = <String, int>{};
    final openBySku = <String, int>{};
    for (final s in skuRows) {
      final code = ((s['sku_code'] as String?) ?? '').toUpperCase();
      final style = ((s['style_code'] as String?) ?? '').trim();
      designs.add(style.isNotEmpty ? style.toUpperCase() : code.split('-').first);
      price26BySku[code] = (s['price_2026_paise'] as num?)?.toInt() ?? 0;
      openBySku[code] = (s['opening_stock'] as num?)?.toInt() ?? 0;
    }

    int totalProd = 0;
    final inBySku = <String, int>{};
    final prodByDay = <String, int>{};
    for (final m in movRows) {
      final code = ((m['sku_code'] as String?) ?? '').toUpperCase();
      final qty = (m['qty'] as num?)?.toInt() ?? 0;
      final type = (m['movement_type'] as String?) ?? '';
      final dt = (m['movement_date'] as String?) ?? '';
      inBySku[code] = (inBySku[code] ?? 0) + qty;
      if (type == 'fresh_inward') {
        totalProd += qty;
        if (dt.length >= 10) {
          final key = dt.substring(0, 10);
          prodByDay[key] = (prodByDay[key] ?? 0) + qty;
        }
      }
    }

    int totalOrders = 0;
    int totalRevPaise = 0;
    final soldBySku = <String, int>{};
    final ordersByDay = <String, int>{};
    final byChannel = <String, int>{};
    for (final s in saleRows) {
      final code = ((s['sku_code'] as String?) ?? '').toUpperCase();
      final qty = (s['qty'] as num?)?.toInt() ?? 0;
      final ch = ((s['channel'] as String?) ?? 'Offline').trim();
      final dt = (s['sale_date'] as String?) ?? '';
      totalOrders += qty;
      soldBySku[code] = (soldBySku[code] ?? 0) + qty;
      byChannel[ch] = (byChannel[ch] ?? 0) + qty;
      totalRevPaise += qty * (price26BySku[code] ?? 0);
      if (dt.length >= 10) {
        final key = dt.substring(0, 10);
        ordersByDay[key] = (ordersByDay[key] ?? 0) + qty;
      }
    }

    int stockValPaise = 0;
    int outOfStock = 0;
    for (final sku in openBySku.keys) {
      final bal = (openBySku[sku] ?? 0) + (inBySku[sku] ?? 0) - (soldBySku[sku] ?? 0);
      if (bal <= 0) {
        outOfStock++;
      } else {
        stockValPaise += bal * (price26BySku[sku] ?? 0);
      }
    }

    // Silai pending
    final recvBySilai = <String, int>{};
    for (final l in lotRows) {
      final sid = (l['silai_uuid'] as String?) ?? '';
      recvBySilai[sid] = (recvBySilai[sid] ?? 0) + ((l['received_qty'] as num?)?.toInt() ?? 0);
    }
    int silaiPend = 0;
    for (final p in silaiRows) {
      final sid = (p['silai_uuid'] as String?) ?? '';
      final qty = (p['qty'] as num?)?.toInt() ?? 0;
      final pend = qty - (recvBySilai[sid] ?? 0);
      if (pend > 0) silaiPend += pend;
    }

    // EMB pending
    int embPend = 0;
    for (final e in embRows) {
      final iss = (e['issue_qty'] as num?)?.toInt() ?? 0;
      final rec = (e['received_qty'] as num?)?.toInt() ?? 0;
      if (iss - rec > 0) embPend += (iss - rec);
    }

    // Last 14 days sorted series
    final now = DateTime.now();
    final dailyProdList = <MapEntry<String, int>>[];
    final dailyOrdList = <MapEntry<String, int>>[];
    for (var i = 13; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      final key =
          '${d.year.toString().padLeft(4, "0")}-${d.month.toString().padLeft(2, "0")}-${d.day.toString().padLeft(2, "0")}';
      final short = '${d.day}/${d.month}';
      dailyProdList.add(MapEntry(short, prodByDay[key] ?? 0));
      dailyOrdList.add(MapEntry(short, ordersByDay[key] ?? 0));
    }

    final topProd = soldBySku.entries
        .map((e) => TopProductStat(
              skuCode: e.key,
              soldQty: e.value,
              revenuePaise: e.value * (price26BySku[e.key] ?? 0),
            ))
        .toList()
      ..sort((a, b) => b.soldQty.compareTo(a.soldQty));

    final topCh = byChannel.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final tips = <String>[];
    if (outOfStock > 0) {
      tips.add('$outOfStock SKUs abhi Out of Stock hain — turant reorder / production start karein taaki orders miss na hon.');
    }
    if (topProd.isNotEmpty) {
      tips.add('Best Seller: ${topProd.first.skuCode} (${topProd.first.soldQty} pcs sold) — is design ka extra buffer stock ready rakhein.');
    }
    if (topCh.isNotEmpty) {
      tips.add('Top Channel: ${topCh.first.key} (${topCh.first.value} orders) — is portal par listing & inventory priority rakhein.');
    }
    if (silaiPend > 0 || embPend > 0) {
      tips.add('Factory Bottleneck: Silai $silaiPend pcs & EMB $embPend pcs pending — follow-up se delivery fast hogi.');
    }
    if (tips.isEmpty) {
      tips.add('Data add / Excel import karte hi yahan automatic profit & growth suggestions dikhengi!');
    }

    return OwnerAnalytics(
      totalSkus: skuRows.length,
      uniqueDesigns: designs.where((d) => d.isNotEmpty).length,
      totalProductionInward: totalProd,
      totalOrdersOutward: totalOrders,
      stockValuation2026Paise: stockValPaise,
      estimatedRevenue2026Paise: totalRevPaise,
      outOfStockCount: outOfStock,
      silaiPending: silaiPend,
      embPending: embPend,
      dailyProduction: dailyProdList,
      dailyOrders: dailyOrdList,
      topProducts: topProd.take(8).toList(),
      topChannels: topCh.take(6).toList(),
      suggestions: tips,
    );
  }
}

