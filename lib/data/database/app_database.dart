import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import 'database_schema.dart';

/// Cross-platform SQLite Live Database Manager.
///
/// - Windows & macOS: uses `sqflite_common_ffi`
/// - Android & iOS:   uses native `sqflite`
/// - Enables WAL mode for crash safety & consistent `VACUUM INTO` snapshots.
class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;
  String? _dbPath;
  bool _isClosing = false;

  Future<Database> get database async {
    if (_isClosing) {
      throw StateError('Database is shutting down safely.');
    }
    if (_db != null && _db!.isOpen) return _db!;
    return open();
  }

  /// Safe application-data directory (never inside Program Files).
  Future<Directory> getAppStorageDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'EmbroideryPro'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Uninstall-safe external backup folder (OUTSIDE app bundle/container on desktop).
  /// Even if the user uninstalls the app, local `.db` backups survive here!
  Future<Directory> getExternalBackupDir() async {
    if (Platform.isMacOS || Platform.isWindows) {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        final dir = Directory(p.join(home, 'Documents', 'OM_MAVTAR_Backups'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'OM_MAVTAR_Backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Completely wipes all operational Part 1 stock tables for a fresh clean start.
  Future<void> clearAllStockData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('monthly_stock_snapshots');
      await txn.delete('silai_lots');
      await txn.delete('silai_programs');
      await txn.delete('emb_programs');
      await txn.delete('portal_sales');
      await txn.delete('stock_movements');
      await txn.delete('skus');
    });
  }

  Future<String> getLiveDbPath() async {
    if (_dbPath != null) return _dbPath!;
    final dir = await getAppStorageDir();
    _dbPath = p.join(dir.path, DbConstants.dbFileName);
    return _dbPath!;
  }

  Future<Database> open() async {
    // Use `sqflite_common_ffi` ONLY on Windows.
    // macOS, iOS & Android use native `sqflite` (sqflite_darwin / Android SQLite),
    // which completely eliminates the sqlite3_mutex_enter SIGSEGV crash on macOS!
    if (Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final path = await getLiveDbPath();
    _db = await openDatabase(
      path,
      version: DbConstants.dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
        await db.execute('PRAGMA journal_mode = WAL;');
        await db.execute('PRAGMA busy_timeout = 5000;');
      },
      onCreate: (db, version) async {
        for (final sql in DatabaseSchema.createStatements) {
          await db.execute(sql);
        }
        for (final sql in DatabaseSchema.part1StockStatements) {
          await db.execute(sql);
        }
        await _seedDefaults(db);
      },
      onOpen: (db) async {
        // Safety net: ensure all tables exist even on older pre-release local DB files.
        for (final sql in DatabaseSchema.createStatements) {
          await db.execute(sql);
        }
        for (final sql in DatabaseSchema.part1StockStatements) {
          await db.execute(sql);
        }
        // Safe non-destructive migration for Repairing Qty column in Silai Program.
        try {
          await db.execute(
            'ALTER TABLE silai_programs ADD COLUMN repairing_qty INTEGER NOT NULL DEFAULT 0;',
          );
        } catch (_) {
          // Column already exists — safe no-op.
        }
      },
    );
    return _db!;
  }

  Future<void> _seedDefaults(Database db) async {
    final now = AppDateUtils.nowIsoUtc();
    final deviceId = DeviceInfoUtils.deviceId;
    final batch = db.batch();
    for (final cat in DatabaseSchema.defaultExpenseCategories) {
      batch.insert(
        DbConstants.tableExpenseCategories,
        {
          'category_uuid': cat['id']!,
          'name': cat['name']!,
          'expense_group': cat['group']!,
          'device_id': deviceId,
          'created_at': now,
          'updated_at': now,
          'is_deleted': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Flushes WAL journal pages safely before copying/backing up.
  Future<void> checkpointWal() async {
    if (_isClosing || _db == null || !_db!.isOpen) return;
    try {
      await _db!.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
    } catch (_) {
      // Safe no-op if already closing or read-only.
    }
  }

  /// Creates a clean, consistent, standalone snapshot using SQLite VACUUM INTO.
  /// Safe to call while the database is open — ZERO corruption risk!
  Future<File> createConsistentSnapshot(String destinationPath) async {
    final db = await database;
    await checkpointWal();
    final target = File(destinationPath);
    if (await target.exists()) {
      await target.delete();
    }
    final escapedPath = destinationPath.replaceAll("'", "''");
    await db.execute("VACUUM INTO '$escapedPath';");
    return target;
  }

  /// Verifies any SQLite database file passes `PRAGMA integrity_check`.
  Future<bool> verifyIntegrity(String filePath) async {
    Database? tempDb;
    try {
      tempDb = await openDatabase(filePath, readOnly: true);
      final res = await tempDb.rawQuery('PRAGMA integrity_check;');
      if (res.isEmpty) return false;
      final value = res.first.values.first?.toString().toLowerCase();
      return value == 'ok';
    } catch (_) {
      return false;
    } finally {
      await tempDb?.close();
    }
  }

  /// Safely checkpoints and closes live DB (required before atomic restore/exit).
  Future<void> closeSafely() async {
    if (_isClosing) return;
    _isClosing = true;
    try {
      if (_db != null && _db!.isOpen) {
        await _db!.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
        await _db!.close();
      }
    } catch (_) {
      // Ignore already-closed native handle errors during shutdown.
    } finally {
      _db = null;
      _isClosing = false;
    }
  }

  /// Opens an arbitrary snapshot DB (for read-only archive inspection or merge).
  Future<Database> openExternalDb(String filePath, {bool readOnly = true}) {
    if (Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    return openDatabase(filePath, readOnly: readOnly);
  }
}

