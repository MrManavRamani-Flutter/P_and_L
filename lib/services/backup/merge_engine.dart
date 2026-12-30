import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/config/google_drive_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/database/database_migrations.dart';
import '../drive/google_drive_service.dart';
import 'backup_service.dart';

/// Non-Destructive Idempotent Merge Engine.
///
/// Guarantees:
/// 1. NEVER deletes live raw records during Weekly/Monthly/Yearly merge.
/// 2. Running the same merge twice produces IDENTICAL results (no duplicates).
/// 3. Same-UUID edits resolved by latest `updated_at`; losing version saved in
///    `conflict_logs` so nothing disappears silently.
/// 4. Pre-merge safety backup is ALWAYS created before modifying live DB.
class MergeEngine {
  MergeEngine._();
  static final MergeEngine instance = MergeEngine._();
  final _uuid = const Uuid();

  /// Pulls latest sync files from OTHER devices (Windows/macOS/Android/iOS)
  /// on Google Drive and safely merges them into this device's live DB.
  Future<MergeSummary> syncAndMergeFromOtherDevices() async {
    // 1. Safety snapshot BEFORE touching live DB
    await BackupService.instance.createVerifiedLocalBackup(backupType: 'pre_merge');

    final myFolder = DeviceInfoUtils.driveSyncFolderName;
    final allDevices = await GoogleDriveService.instance.listDeviceSyncFolders();
    final otherDevices = allDevices.where((d) => d != myFolder).toList();

    // If local DB is completely empty (e.g. fresh reinstall on same device),
    // also allow restoring from this device's own latest Drive snapshot.
    final liveDb = await AppDatabase.instance.database;
    var localCount = 0;
    for (final t in const ['skus', 'stock_movements', 'portal_sales', 'silai_programs', 'emb_programs']) {
      try {
        final r = await liveDb.rawQuery('SELECT COUNT(*) AS cnt FROM $t');
        localCount += (r.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }
    final targetDevices = (localCount == 0 && allDevices.contains(myFolder))
        ? [...otherDevices, myFolder]
        : otherDevices;

    final baseDir = await AppDatabase.instance.getAppStorageDir();
    final tempDir = Directory(p.join(baseDir.path, 'temp_sync'));
    if (!await tempDir.exists()) await tempDir.create(recursive: true);

    int inserted = 0;
    int updated = 0;
    int conflicts = 0;

    for (final otherDevice in targetDevices) {
      final files = await GoogleDriveService.instance.listFilesInPath([
        GoogleDriveConfig.deviceSyncFolder,
        otherDevice,
      ]);
      final dbFiles = files.where((f) => (f.name ?? '').endsWith('.db')).toList();
      if (dbFiles.isEmpty) continue;

      final latest = dbFiles.first;
      final localPath = p.join(tempDir.path, latest.name!);
      final downloaded = await GoogleDriveService.instance.downloadFile(
        driveFileId: latest.id!,
        destinationPath: localPath,
      );

      final valid = await AppDatabase.instance.verifyIntegrity(downloaded.path);
      if (!valid) {
        await downloaded.delete();
        continue;
      }

      final result = await mergeExternalDbIntoLive(downloaded.path);
      inserted += result.inserted;
      updated += result.updated;
      conflicts += result.conflicts;
      await downloaded.delete();
    }

    // Single-device reinstall fallback: if local DB is still empty and no DeviceSync
    // snapshots were found, merge from the newest Daily/Weekly/Monthly Drive archive.
    if (localCount == 0 && inserted == 0 && updated == 0) {
      final archives = await GoogleDriveService.instance.listPeriodSnapshots();
      if (archives.isNotEmpty) {
        final newestArchive = archives.first;
        final localPath = p.join(tempDir.path, newestArchive.name);
        final downloaded = await GoogleDriveService.instance.downloadFile(
          driveFileId: newestArchive.id,
          destinationPath: localPath,
        );
        if (await AppDatabase.instance.verifyIntegrity(downloaded.path)) {
          final result = await mergeExternalDbIntoLive(downloaded.path);
          inserted += result.inserted;
          updated += result.updated;
          conflicts += result.conflicts;
        }
        if (await downloaded.exists()) await downloaded.delete();
      }
    }

    return MergeSummary(inserted: inserted, updated: updated, conflicts: conflicts);
  }

  /// Lists saved multi-device conflict logs (newest first).
  Future<List<Map<String, Object?>>> listConflictLogs({int limit = 30}) async {
    final db = await AppDatabase.instance.database;
    try {
      return await db.query(
        DbConstants.tableConflictLogs,
        orderBy: 'detected_at DESC',
        limit: limit,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Restores the overwritten `loser_payload_json` from a conflict log back into live DB
  /// with a fresh `updated_at` timestamp, and removes that resolved conflict entry.
  Future<void> recoverConflictVersion(String conflictUuid) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      DbConstants.tableConflictLogs,
      where: 'conflict_uuid = ?',
      whereArgs: [conflictUuid],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Conflict record not found.');
    final row = rows.first;
    final table = row['table_name'] as String;
    final payload = Map<String, Object?>.from(
      jsonDecode(row['loser_payload_json'] as String) as Map<String, dynamic>,
    );
    final cols = await DatabaseMigrations.getTableColumns(db, table);
    final cleanPayload = <String, Object?>{
      for (final e in payload.entries)
        if (cols.contains(e.key)) e.key: e.value,
    };
    if (cols.contains('updated_at')) {
      cleanPayload['updated_at'] = AppDateUtils.nowIsoUtc();
    }
    await db.transaction((txn) async {
      await txn.insert(table, cleanPayload, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.delete(
        DbConstants.tableConflictLogs,
        where: 'conflict_uuid = ?',
        whereArgs: [conflictUuid],
      );
    });
  }

  /// Lightweight READ-ONLY check: returns ALL remote `.db` backups uploaded
  /// after [sinceIsoUtc] (used for live Restore count & guided step-by-step UI).
  Future<List<RemoteBackupNotice>> listPendingRemoteUploads({
    String? sinceIsoUtc,
    bool includeOwnIfLocalEmpty = false,
  }) async {
    final myFolder = DeviceInfoUtils.driveSyncFolderName;
    final allDevices = await GoogleDriveService.instance.listDeviceSyncFolders();
    final targets = allDevices.where((d) => d != myFolder).toList();
    if (includeOwnIfLocalEmpty && allDevices.contains(myFolder)) {
      targets.add(myFolder);
    }

    final savedDt = sinceIsoUtc == null ? null : DateTime.tryParse(sinceIsoUtc)?.toUtc();
    final pending = <RemoteBackupNotice>[];
    for (final dev in targets) {
      final files = await GoogleDriveService.instance.listFilesInPath([
        GoogleDriveConfig.deviceSyncFolder,
        dev,
      ]);
      final dbFiles = files.where((f) => (f.name ?? '').endsWith('.db')).toList();
      if (dbFiles.isEmpty) continue;
      final latest = dbFiles.first;
      final mod = latest.modifiedTime?.toUtc();
      if (mod == null) continue;
      if (savedDt != null && !mod.isAfter(savedDt)) continue;
      pending.add(
        RemoteBackupNotice(
          deviceName: dev,
          fileName: latest.name ?? 'backup.db',
          modifiedTime: mod,
        ),
      );
    }
    pending.sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));
    return pending;
  }

  /// Lightweight READ-ONLY check: returns the newest `.db` backup uploaded by
  /// ANY OTHER device on Google Drive (never modifies local DB).
  Future<RemoteBackupNotice?> checkLatestRemoteUpload() async {
    final myFolder = DeviceInfoUtils.driveSyncFolderName;
    final allDevices = await GoogleDriveService.instance.listDeviceSyncFolders();
    final otherDevices = allDevices.where((d) => d != myFolder).toList();

    // If local DB is completely empty (e.g. fresh reinstall on same device),
    // also allow restoring from this device's own latest Drive snapshot.
    final liveDb = await AppDatabase.instance.database;
    var localCount = 0;
    for (final t in const ['skus', 'stock_movements', 'portal_sales', 'silai_programs', 'emb_programs']) {
      try {
        final r = await liveDb.rawQuery('SELECT COUNT(*) AS cnt FROM $t');
        localCount += (r.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }
    final targetDevices = (localCount == 0 && allDevices.contains(myFolder))
        ? [...otherDevices, myFolder]
        : otherDevices;

    RemoteBackupNotice? newest;
    for (final otherDevice in targetDevices) {
      final files = await GoogleDriveService.instance.listFilesInPath([
        GoogleDriveConfig.deviceSyncFolder,
        otherDevice,
      ]);
      final dbFiles = files.where((f) => (f.name ?? '').endsWith('.db')).toList();
      if (dbFiles.isEmpty) continue;
      final latest = dbFiles.first;
      final mod = latest.modifiedTime;
      if (mod == null) continue;
      if (newest == null || mod.isAfter(newest.modifiedTime)) {
        newest = RemoteBackupNotice(
          deviceName: otherDevice,
          fileName: latest.name ?? 'backup.db',
          modifiedTime: mod.toUtc(),
        );
      }
    }
    return newest;
  }

  /// Idempotent UUID + `updated_at` merge of an external SQLite DB into live DB.
  Future<MergeSummary> mergeExternalDbIntoLive(String externalDbPath) async {
    final liveDb = await AppDatabase.instance.database;
    final extDb = await AppDatabase.instance.openExternalDb(externalDbPath, readOnly: true);

    int inserted = 0;
    int updated = 0;
    int conflicts = 0;

    // Active Part 1 OM MAVTAR Stock tables (UUID + updated_at conflict safe)
    const mergeSpecs = <List<String>>[
      ['skus', 'sku_uuid', 'updated_at'],
      ['stock_movements', 'movement_uuid', 'updated_at'],
      ['portal_sales', 'sale_uuid', 'updated_at'],
      ['silai_programs', 'silai_uuid', 'updated_at'],
      ['silai_lots', 'lot_uuid', 'updated_at'],
      ['emb_programs', 'emb_uuid', 'updated_at'],
      ['monthly_stock_snapshots', 'snapshot_uuid', 'closed_at'],
      ['device_profiles', 'device_id', 'updated_at'],
      ['audit_logs', 'audit_uuid', 'created_at'],
      ['production_manager_docs', 'doc_key', 'updated_at'],
      ['checking_press_items', 'item_uuid', 'updated_at'],
      ['party_ledger_entries', 'ledger_uuid', 'updated_at'],
      ['sku_photos', 'sku_code', 'updated_at'],
    ];

    try {
      await DatabaseMigrations.ensureBaselineTablesAndColumns(liveDb);
      await liveDb.transaction((txn) async {
        for (final spec in mergeSpecs) {
          final table = spec[0];
          final pk = spec[1];
          final tsCol = spec[2];
          final liveColumns = await DatabaseMigrations.getTableColumns(txn, table);
          if (liveColumns.isEmpty) continue;

          List<Map<String, Object?>> incomingRows;
          try {
            incomingRows = await extDb.query(table);
          } catch (_) {
            continue; // Table absent in older backup schema
          }
          if (incomingRows.isEmpty) continue;

          // O(1) in-memory index of existing rows (replaces N per-row SELECT queries!)
          final existingRows = await txn.query(table);
          final existingById = <String, Map<String, Object?>>{
            for (final r in existingRows)
              if (r[pk] is String && (r[pk] as String).isNotEmpty) r[pk] as String: r,
          };

          final batch = txn.batch();
          var pendingOps = 0;

          for (final rawIncoming in incomingRows) {
            // Filter incoming keys to columns present in the live DB table so:
            // - Old v1 backups merge cleanly into newer v2/v3 apps (defaults fill new cols)
            // - Newer v2 backups never crash an older v1 app on unknown columns
            final incoming = <String, Object?>{
              for (final e in rawIncoming.entries)
                if (liveColumns.contains(e.key)) e.key: e.value,
            };
            final id = incoming[pk] as String?;
            if (id == null || id.isEmpty) continue;

            final existing = existingById[id];
            if (existing == null) {
              batch.insert(table, incoming, conflictAlgorithm: ConflictAlgorithm.ignore);
              existingById[id] = incoming;
              inserted++;
              pendingOps++;
              continue;
            }

            final inUpdated = (incoming[tsCol] as String?) ?? '';
            final exUpdated = (existing[tsCol] as String?) ?? '';

            if (inUpdated.compareTo(exUpdated) > 0) {
              batch.insert(DbConstants.tableConflictLogs, {
                'conflict_uuid': _uuid.v4(),
                'table_name': table,
                'record_uuid': id,
                'winner_device_id': incoming['device_id'] ?? 'unknown',
                'loser_device_id': existing['device_id'] ?? 'unknown',
                'loser_payload_json': jsonEncode(existing),
                'detected_at': AppDateUtils.nowIsoUtc(),
              });
              batch.update(table, incoming, where: '$pk = ?', whereArgs: [id]);
              existingById[id] = incoming;
              updated++;
              conflicts++;
              pendingOps += 2;
            }
          }

          if (pendingOps > 0) {
            await batch.commit(noResult: true);
          }
        }
      });
    } finally {
      await extDb.close();
    }

    return MergeSummary(inserted: inserted, updated: updated, conflicts: conflicts);
  }

  /// Creates (or updates in-place) a SINGLE consolidated archive DB for
  /// `daily`, `weekly`, `monthly`, or `yearly` inside the structured Drive folder:
  /// - `Daily/YYYY/MM/daily_YYYY-MM-DD.db`
  /// - `Weekly/YYYY/weekly_YYYY-Www.db`
  /// - `Monthly/YYYY/monthly_YYYY-MM.db`
  /// - `Yearly/yearly_YYYY.db`
  /// NEVER deletes live records and NEVER creates duplicate files for the same period!
  Future<File> createPeriodArchive({
    required String tier, // 'daily' | 'weekly' | 'monthly' | 'yearly'
    required DateTime referenceDate,
    bool? useFinancialYear,
  }) async {
    final fy = useFinancialYear ?? AppConfig.useFinancialYearByDefault;
    final DateRange range;
    final List<String> driveSegments;
    final String fileName;

    if (tier == 'daily') {
      final iso = AppDateUtils.toIsoDate(referenceDate);
      final mm = referenceDate.month.toString().padLeft(2, '0');
      final dayOnly = DateTime(referenceDate.year, referenceDate.month, referenceDate.day);
      range = DateRange(key: iso, start: dayOnly, end: dayOnly);
      driveSegments = [
        GoogleDriveConfig.dailyFolder,
        referenceDate.year.toString(),
        mm,
      ];
      fileName = 'daily_$iso.db';
    } else if (tier == 'weekly') {
      range = AppDateUtils.weekRange(referenceDate);
      driveSegments = [GoogleDriveConfig.weeklyFolder, referenceDate.year.toString()];
      fileName = 'weekly_${range.key}.db';
    } else if (tier == 'monthly') {
      range = AppDateUtils.monthRange(referenceDate);
      driveSegments = [GoogleDriveConfig.monthlyFolder, referenceDate.year.toString()];
      fileName = 'monthly_${range.key}.db';
    } else {
      range = AppDateUtils.yearRange(referenceDate, financialYear: fy);
      driveSegments = [GoogleDriveConfig.yearlyFolder];
      fileName = 'yearly_${range.key}.db';
    }

    final baseDir = await AppDatabase.instance.getAppStorageDir();
    final archiveDir = Directory(p.join(baseDir.path, 'archives', tier));
    if (!await archiveDir.exists()) await archiveDir.create(recursive: true);

    final targetPath = p.join(archiveDir.path, fileName);
    final archiveFile = await AppDatabase.instance.createConsistentSnapshot(targetPath);

    final valid = await AppDatabase.instance.verifyIntegrity(archiveFile.path);
    if (!valid) {
      throw StateError('Archive integrity check failed for $fileName');
    }

    String? driveFileId;
    String status = 'local_only';
    try {
      final uploaded = await GoogleDriveService.instance.uploadOrReplaceFile(
        localFile: archiveFile,
        folderSegments: driveSegments,
        remoteFileName: fileName,
      );
      driveFileId = uploaded.id;
      status = 'uploaded';
    } catch (_) {
      status = 'pending_upload';
    }

    // Count real active Part 1 OM MAVTAR Stock records safely (no legacy table crash!)
    final liveDb = await AppDatabase.instance.database;
    int totalRecords = 0;
    const part1Tables = [
      'skus',
      'stock_movements',
      'portal_sales',
      'silai_programs',
      'emb_programs',
      'monthly_stock_snapshots',
    ];
    for (final t in part1Tables) {
      try {
        final r = await liveDb.rawQuery('SELECT COUNT(*) AS cnt FROM $t');
        totalRecords += (r.first['cnt'] as num?)?.toInt() ?? 0;
      } catch (_) {}
    }

    try {
      await liveDb.insert(DbConstants.tableMergeLogs, {
        'merge_uuid': _uuid.v4(),
        'merge_tier': tier,
        'period_key': range.key,
        'start_date': range.startIso,
        'end_date': range.endIso,
        'record_count': totalRecords,
        'total_revenue_paise': 0,
        'total_expense_paise': 0,
        'net_profit_paise': 0,
        'archive_path': archiveFile.path,
        'drive_file_id': driveFileId,
        'status': status,
        'created_at': AppDateUtils.nowIsoUtc(),
      });
    } catch (_) {}

    return archiveFile;
  }
}

class RemoteBackupNotice {
  final String deviceName;
  final String fileName;
  final DateTime modifiedTime;

  const RemoteBackupNotice({
    required this.deviceName,
    required this.fileName,
    required this.modifiedTime,
  });
}

class MergeSummary {
  final int inserted;
  final int updated;
  final int conflicts;

  const MergeSummary({
    required this.inserted,
    required this.updated,
    required this.conflicts,
  });
}

