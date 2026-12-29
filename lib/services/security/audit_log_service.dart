import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';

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
}

