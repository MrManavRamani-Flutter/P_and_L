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

    final baseDir = await AppDatabase.instance.getAppStorageDir();
    final tempDir = Directory(p.join(baseDir.path, 'temp_sync'));
    if (!await tempDir.exists()) await tempDir.create(recursive: true);

    int inserted = 0;
    int updated = 0;
    int conflicts = 0;

    for (final otherDevice in otherDevices) {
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

    return MergeSummary(inserted: inserted, updated: updated, conflicts: conflicts);
  }

  /// Lightweight READ-ONLY check: returns the newest `.db` backup uploaded by
  /// ANY OTHER device on Google Drive (never modifies local DB).
  Future<RemoteBackupNotice?> checkLatestRemoteUpload() async {
    final myFolder = DeviceInfoUtils.driveSyncFolderName;
    final allDevices = await GoogleDriveService.instance.listDeviceSyncFolders();
    final otherDevices = allDevices.where((d) => d != myFolder).toList();

    RemoteBackupNotice? newest;
    for (final otherDevice in otherDevices) {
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
    ];

    try {
      await liveDb.transaction((txn) async {
        for (final spec in mergeSpecs) {
          final table = spec[0];
          final pk = spec[1];
          final tsCol = spec[2];
          List<Map<String, Object?>> incomingRows;
          try {
            incomingRows = await extDb.query(table);
          } catch (_) {
            continue; // Table absent in older backup schema
          }

          for (final incoming in incomingRows) {
            final id = incoming[pk] as String?;
            if (id == null || id.isEmpty) continue;
            final existingRows = await txn.query(
              table,
              where: '$pk = ?',
              whereArgs: [id],
              limit: 1,
            );

            if (existingRows.isEmpty) {
              await txn.insert(table, incoming, conflictAlgorithm: ConflictAlgorithm.ignore);
              inserted++;
              continue;
            }

            final existing = existingRows.first;
            final inUpdated = (incoming[tsCol] as String?) ?? '';
            final exUpdated = (existing[tsCol] as String?) ?? '';

            if (inUpdated.compareTo(exUpdated) > 0) {
              await txn.insert(DbConstants.tableConflictLogs, {
                'conflict_uuid': _uuid.v4(),
                'table_name': table,
                'record_uuid': id,
                'winner_device_id': incoming['device_id'] ?? 'unknown',
                'loser_device_id': existing['device_id'] ?? 'unknown',
                'loser_payload_json': jsonEncode(existing),
                'detected_at': AppDateUtils.nowIsoUtc(),
              });
              await txn.update(table, incoming, where: '$pk = ?', whereArgs: [id]);
              updated++;
              conflicts++;
            }
          }
        }
      });
    } finally {
      await extDb.close();
    }

    return MergeSummary(inserted: inserted, updated: updated, conflicts: conflicts);
  }

  /// Creates a non-destructive Weekly, Monthly, or Yearly sealed archive DB
  /// and uploads it to Google Drive. NEVER deletes live records.
  Future<File> createPeriodArchive({
    required String tier, // 'weekly' | 'monthly' | 'yearly'
    required DateTime referenceDate,
    bool? useFinancialYear,
  }) async {
    final fy = useFinancialYear ?? AppConfig.useFinancialYearByDefault;
    final DateRange range;
    final List<String> driveSegments;

    if (tier == 'weekly') {
      range = AppDateUtils.weekRange(referenceDate);
      driveSegments = [GoogleDriveConfig.weeklyFolder, referenceDate.year.toString()];
    } else if (tier == 'monthly') {
      range = AppDateUtils.monthRange(referenceDate);
      driveSegments = [GoogleDriveConfig.monthlyFolder, referenceDate.year.toString()];
    } else {
      range = AppDateUtils.yearRange(referenceDate, financialYear: fy);
      driveSegments = [GoogleDriveConfig.yearlyFolder];
    }

    final baseDir = await AppDatabase.instance.getAppStorageDir();
    final archiveDir = Directory(p.join(baseDir.path, 'archives', tier));
    if (!await archiveDir.exists()) await archiveDir.create(recursive: true);

    final fileName = '${tier}_merge_${range.key}.db';
    final targetPath = p.join(archiveDir.path, fileName);
    final archiveFile = await AppDatabase.instance.createConsistentSnapshot(targetPath);

    final valid = await AppDatabase.instance.verifyIntegrity(archiveFile.path);
    if (!valid) {
      throw StateError('Archive integrity check failed for $fileName');
    }

    String? driveFileId;
    String status = 'local_only';
    try {
      final uploaded = await GoogleDriveService.instance.uploadFile(
        localFile: archiveFile,
        folderSegments: driveSegments,
      );
      driveFileId = uploaded.id;
      status = 'uploaded';
    } catch (_) {
      status = 'pending_upload';
    }

    final liveDb = await AppDatabase.instance.database;
    final counts = await liveDb.rawQuery('''
      SELECT COUNT(*) AS cnt,
             COALESCE(SUM(final_amount_paise + other_income_paise - discount_paise - rejection_paise), 0) AS rev
      FROM ${DbConstants.tableProductionEntries}
      WHERE is_deleted = 0 AND entry_date BETWEEN ? AND ?
    ''', [range.startIso, range.endIso]);
    final expAgg = await liveDb.rawQuery('''
      SELECT COALESCE(SUM(amount_paise), 0) AS exp
      FROM ${DbConstants.tableExpenses}
      WHERE is_deleted = 0 AND expense_date BETWEEN ? AND ?
    ''', [range.startIso, range.endIso]);

    final rev = (counts.first['rev'] as num).toInt();
    final exp = (expAgg.first['exp'] as num).toInt();

    await liveDb.insert(DbConstants.tableMergeLogs, {
      'merge_uuid': _uuid.v4(),
      'merge_tier': tier,
      'period_key': range.key,
      'start_date': range.startIso,
      'end_date': range.endIso,
      'record_count': (counts.first['cnt'] as num).toInt(),
      'total_revenue_paise': rev,
      'total_expense_paise': exp,
      'net_profit_paise': rev - exp,
      'archive_path': archiveFile.path,
      'drive_file_id': driveFileId,
      'status': status,
      'created_at': AppDateUtils.nowIsoUtc(),
    });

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

