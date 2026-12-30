import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import 'database_schema.dart';

/// Metadata summary stored inside every `.db` file (`schema_meta` table).
class SchemaMetaInfo {
  final int schemaVersion;
  final String appVersion;
  final String lastMigratedAt;

  const SchemaMetaInfo({
    required this.schemaVersion,
    required this.appVersion,
    required this.lastMigratedAt,
  });
}

/// Centralized, non-destructive SQLite Schema Migration Runner.
///
/// Design Rules (Version 1 Baseline → Future v2, v3, ... vN):
/// 1. Current project release is **Schema Version 1 (`DbConstants.dbVersion = 1`)**.
/// 2. NEVER drop or overwrite user tables on upgrade — ONLY run safe
///    `CREATE TABLE IF NOT EXISTS` and `ALTER TABLE ... ADD COLUMN` migrations.
/// 3. Every `.db` file stores its exact `schema_version`, `app_version`, and
///    `migration_history_json` in the `schema_meta` table so Backup/Restore
///    & MergeEngine always know which version produced any backup file.
/// 4. To add **Version 2** in the future:
///    - Bump `DbConstants.dbVersion` from `1` → `2`.
///    - Add `if (v == 2) { await _migrateToV2(db); }` inside [runMigrations].
class DatabaseMigrations {
  DatabaseMigrations._();

  static const String tableSchemaMeta = 'schema_meta';

  static const String _createSchemaMetaSql = '''
    CREATE TABLE IF NOT EXISTS schema_meta (
      meta_key TEXT PRIMARY KEY,
      meta_value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
  ''';

  static const List<String> _extraActiveTableStatements = <String>[
    '''
    CREATE TABLE IF NOT EXISTS device_profiles (
      device_id TEXT PRIMARY KEY,
      user_name TEXT NOT NULL,
      phone_number TEXT NOT NULL,
      platform TEXT NOT NULL,
      first_seen_at TEXT NOT NULL,
      last_seen_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS audit_logs (
      audit_uuid TEXT PRIMARY KEY,
      user_name TEXT NOT NULL,
      device_id TEXT NOT NULL,
      action TEXT NOT NULL,
      table_name TEXT NOT NULL,
      record_id TEXT NOT NULL,
      summary TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS production_manager_docs (
      doc_key TEXT PRIMARY KEY,
      payload_json TEXT NOT NULL,
      device_id TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS checking_press_items (
      item_uuid TEXT PRIMARY KEY,
      stage TEXT NOT NULL,
      issue_date TEXT NOT NULL,
      challan_no TEXT NOT NULL,
      party_name TEXT NOT NULL,
      sku_code TEXT NOT NULL,
      total_qty INTEGER NOT NULL,
      received_qty INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'PENDING',
      notes TEXT NOT NULL DEFAULT '',
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS party_ledger_entries (
      ledger_uuid TEXT PRIMARY KEY,
      entry_date TEXT NOT NULL,
      party_name TEXT NOT NULL,
      category TEXT NOT NULL,
      bill_paise INTEGER NOT NULL DEFAULT 0,
      paid_paise INTEGER NOT NULL DEFAULT 0,
      payment_mode TEXT NOT NULL DEFAULT 'Cash',
      notes TEXT NOT NULL DEFAULT '',
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS sku_photos (
      sku_code TEXT PRIMARY KEY,
      image_base64 TEXT NOT NULL,
      ext TEXT NOT NULL DEFAULT '.jpg',
      device_id TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
  ];

  /// Ensures `schema_meta` + all baseline Version 1 tables & columns exist safely.
  /// 100% idempotent — safe on fresh install, reopen, or restoring older `.db` files.
  static Future<void> ensureBaselineTablesAndColumns(DatabaseExecutor db) async {
    await db.execute(_createSchemaMetaSql);

    for (final sql in DatabaseSchema.createStatements) {
      await db.execute(sql);
    }
    for (final sql in DatabaseSchema.part1StockStatements) {
      await db.execute(sql);
    }
    for (final sql in _extraActiveTableStatements) {
      await db.execute(sql);
    }

    // Safe idempotent column guards for v1 baseline
    await ensureColumn(
      db,
      table: 'silai_programs',
      column: 'repairing_qty',
      definition: 'INTEGER NOT NULL DEFAULT 0',
    );

    await stampSchemaMeta(
      db,
      schemaVersion: DbConstants.dbVersion,
      appVersion: AppConfig.appVersion,
      note: 'v1_baseline_verified',
    );
  }

  /// Step-by-step non-destructive version upgrade runner (`fromVersion -> toVersion`).
  static Future<void> runMigrations(
    DatabaseExecutor db,
    int fromVersion,
    int toVersion,
  ) async {
    await ensureBaselineTablesAndColumns(db);

    for (var v = fromVersion + 1; v <= toVersion; v++) {
      // Future migrations plug in right here without touching existing data:
      // if (v == 2) {
      //   await ensureColumn(db, table: 'skus', column: 'notes', definition: "TEXT DEFAULT ''");
      //   await stampSchemaMeta(db, schemaVersion: 2, appVersion: AppConfig.appVersion, note: 'v2_alter');
      // }
      await stampSchemaMeta(
        db,
        schemaVersion: v,
        appVersion: AppConfig.appVersion,
        note: 'migrated_v${v - 1}_to_v$v',
      );
    }
  }

  /// Returns exact column names currently present on [table].
  /// Used by [MergeEngine] so old v1 backups AND newer vN backups merge cleanly
  /// without ever crashing on missing/extra columns!
  static Future<Set<String>> getTableColumns(DatabaseExecutor db, String table) async {
    try {
      final info = await db.rawQuery('PRAGMA table_info("$table");');
      return info
          .map((row) => row['name']?.toString() ?? '')
          .where((name) => name.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  /// Safely adds [column] to [table] ONLY if it does not already exist.
  /// Never throws duplicate-column errors and never deletes existing rows.
  static Future<bool> ensureColumn(
    DatabaseExecutor db, {
    required String table,
    required String column,
    required String definition,
  }) async {
    final cols = await getTableColumns(db, table);
    if (cols.isEmpty || cols.contains(column)) return false;
    await db.execute('ALTER TABLE "$table" ADD COLUMN "$column" $definition;');
    return true;
  }

  /// Records current schema version, app version & migration history inside `schema_meta`.
  static Future<void> stampSchemaMeta(
    DatabaseExecutor db, {
    required int schemaVersion,
    required String appVersion,
    required String note,
  }) async {
    final now = AppDateUtils.nowIsoUtc();

    await _upsertMeta(db, 'schema_version', '$schemaVersion', now);
    await _upsertMeta(db, 'app_version', appVersion, now);
    await _upsertMeta(db, 'last_migrated_at', now, now);

    // Append concise migration event only if version changed or history is empty
    final existingRows = await db.query(
      tableSchemaMeta,
      where: 'meta_key = ?',
      whereArgs: ['migration_history_json'],
      limit: 1,
    );
    List<dynamic> history = <dynamic>[];
    if (existingRows.isNotEmpty) {
      try {
        history = jsonDecode(existingRows.first['meta_value'] as String) as List<dynamic>;
      } catch (_) {
        history = <dynamic>[];
      }
    }
    final alreadyRecorded = history.isNotEmpty &&
        history.last is Map &&
        (history.last as Map)['schema_version'] == schemaVersion &&
        (history.last as Map)['note'] == note;
    if (!alreadyRecorded) {
      history.add({
        'schema_version': schemaVersion,
        'app_version': appVersion,
        'note': note,
        'at': now,
      });
      // Keep last 50 events so metadata stays tiny.
      if (history.length > 50) {
        history = history.sublist(history.length - 50);
      }
      await _upsertMeta(db, 'migration_history_json', jsonEncode(history), now);
    }
  }

  static Future<void> _upsertMeta(
    DatabaseExecutor db,
    String key,
    String value,
    String now,
  ) async {
    await db.insert(
      tableSchemaMeta,
      {
        'meta_key': key,
        'meta_value': value,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Reads schema metadata from ANY SQLite DB (live DB or older backup snapshot).
  /// Returns version `1` gracefully if `schema_meta` doesn't exist yet in an old `.db`.
  static Future<SchemaMetaInfo> readSchemaInfo(DatabaseExecutor db) async {
    try {
      final rows = await db.query(tableSchemaMeta);
      final map = <String, String>{
        for (final r in rows)
          if (r['meta_key'] != null && r['meta_value'] != null)
            r['meta_key']!.toString(): r['meta_value']!.toString(),
      };
      return SchemaMetaInfo(
        schemaVersion: int.tryParse(map['schema_version'] ?? '') ?? 1,
        appVersion: map['app_version'] ?? '1.0.0',
        lastMigratedAt: map['last_migrated_at'] ?? '',
      );
    } catch (_) {
      return const SchemaMetaInfo(
        schemaVersion: 1,
        appVersion: '1.0.0',
        lastMigratedAt: '',
      );
    }
  }
}
