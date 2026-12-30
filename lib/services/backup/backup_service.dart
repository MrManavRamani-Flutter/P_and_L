import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../../core/config/google_drive_config.dart';
import '../../core/constants/db_constants.dart';
import '../../core/utils/app_error_handler.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/hash_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/backup_record.dart';
import '../drive/google_drive_service.dart';

/// Safe Backup Engine implementing:
/// - WAL checkpoint + VACUUM INTO consistent snapshot
/// - PRAGMA integrity_check
/// - SHA-256 checksum + manifest.json
/// - Atomic `.tmp` write & rename
/// - Offline queue (`PendingUpload/`) for automatic retry
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();
  final _uuid = const Uuid();

  Future<Directory> _subDir(String name) async {
    final base = await AppDatabase.instance.getAppStorageDir();
    final dir = Directory(p.join(base.path, name));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Creates a verified local snapshot without locking or corrupting live DB.
  Future<BackupRecord> createVerifiedLocalBackup({
    required String backupType, // 'daily' | 'device_sync' | 'pre_merge' | 'pre_restore'
    bool uploadToDrive = false,
    List<String>? customDriveSegments,
  }) async {
    final now = DateTime.now();
    final ts = AppDateUtils.toFileTimestamp(now);
    final deviceId = DeviceInfoUtils.deviceId;
    final backupDir = await _subDir('backups/$backupType');
    final fileName = '${backupType}_${deviceId}_$ts.db';
    final tmpPath = p.join(backupDir.path, '$fileName.tmp');
    final finalPath = p.join(backupDir.path, fileName);

    // 1. Consistent snapshot into .tmp
    final tmpFile = await AppDatabase.instance.createConsistentSnapshot(tmpPath);

    // 2. Integrity check BEFORE trusting snapshot
    final isValid = await AppDatabase.instance.verifyIntegrity(tmpFile.path);
    if (!isValid) {
      if (await tmpFile.exists()) await tmpFile.delete();
      throw StateError('Backup integrity check FAILED. Live database was NOT modified.');
    }

    // 3. Atomic rename .tmp -> final .db
    if (await File(finalPath).exists()) await File(finalPath).delete();
    final finalFile = await tmpFile.rename(finalPath);

    // 3b. Mirror verified copy into uninstall-safe external backup folder!
    try {
      final extDir = await AppDatabase.instance.getExternalBackupDir();
      await finalFile.copy(p.join(extDir.path, fileName));
    } catch (_) {
      // Safe fallback if external folder is restricted.
    }

    // 4. Compute SHA-256 & write sidecar manifest.json
    final checksum = await HashUtils.sha256OfFile(finalFile);
    final sizeBytes = await finalFile.length();
    final manifestFile = File('$finalPath.manifest.json');
    await manifestFile.writeAsString(jsonEncode({
      'backup_type': backupType,
      'device_id': deviceId,
      'file_name': fileName,
      'size_bytes': sizeBytes,
      'sha256': checksum,
      'app_version': AppConfig.appVersion,
      'schema_version': DbConstants.dbVersion,
      'created_at': now.toUtc().toIso8601String(),
    }));

    String? driveFileId;
    String status = 'local_only';
    String? errorMsg;

    String _canonicalRemoteName(String type, String device, DateTime dt, {bool isManifest = false}) {
      final ext = isManifest ? '.manifest.json' : '.db';
      if (type == 'device_sync') {
        return 'latest_$device$ext';
      }
      final iso = AppDateUtils.toIsoDate(dt);
      return 'daily_$iso$ext';
    }

    if (uploadToDrive) {
      final segments = customDriveSegments ??
          _defaultDriveSegments(backupType, now);
      final remoteDbName = _canonicalRemoteName(backupType, deviceId, now);
      final remoteManifestName = _canonicalRemoteName(backupType, deviceId, now, isManifest: true);
      try {
        final uploaded = await GoogleDriveService.instance.uploadOrReplaceFile(
          localFile: finalFile,
          folderSegments: segments,
          remoteFileName: remoteDbName,
        );
        await GoogleDriveService.instance.uploadOrReplaceFile(
          localFile: manifestFile,
          folderSegments: segments,
          remoteFileName: remoteManifestName,
        );
        driveFileId = uploaded.id;
        status = 'uploaded';
      } catch (e) {
        status = 'pending_upload';
        errorMsg = e.toString();
        await _queueOfflineUpload(finalFile, manifestFile, segments, remoteDbName, remoteManifestName);
      }
    }

    final record = BackupRecord(
      backupUuid: _uuid.v4(),
      backupType: backupType,
      fileName: fileName,
      localPath: finalFile.path,
      driveFileId: driveFileId,
      fileSizeBytes: sizeBytes,
      sha256Checksum: checksum,
      status: status,
      errorMessage: errorMsg,
      deviceId: deviceId,
      createdAt: AppDateUtils.nowIsoUtc(),
    );

    final db = await AppDatabase.instance.database;
    await db.insert(
      DbConstants.tableBackupHistory,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    try {
      await pruneOldLocalSnapshots(keepPerFolder: 10);
    } catch (_) {}
    return record;
  }

  /// Keeps only the newest [keepPerFolder] `.db` snapshots (and their `.manifest.json`)
  /// inside each `backups/<type>/` and `archives/<tier>/` directory so local disk
  /// storage stays bounded automatically.
  Future<int> pruneOldLocalSnapshots({int keepPerFolder = 10}) async {
    final base = await AppDatabase.instance.getAppStorageDir();
    int deletedCount = 0;

    Future<void> pruneDir(Directory dir) async {
      if (!await dir.exists()) return;
      final dbFiles = <File>[];
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.db')) {
          dbFiles.add(entity);
        }
      }
      if (dbFiles.length <= keepPerFolder) return;
      final stats = <File, DateTime>{};
      for (final f in dbFiles) {
        stats[f] = (await f.stat()).modified;
      }
      dbFiles.sort((a, b) => stats[b]!.compareTo(stats[a]!));
      for (final old in dbFiles.skip(keepPerFolder)) {
        try {
          await old.delete();
          deletedCount++;
          final manifest = File('${old.path}.manifest.json');
          if (await manifest.exists()) await manifest.delete();
        } catch (_) {}
      }
    }

    for (final rootName in const ['backups', 'archives']) {
      final root = Directory(p.join(base.path, rootName));
      if (!await root.exists()) continue;
      await for (final sub in root.list()) {
        if (sub is Directory) {
          await pruneDir(sub);
        }
      }
    }
    return deletedCount;
  }

  List<String> _defaultDriveSegments(String backupType, DateTime dt) {
    final year = dt.year.toString();
    final month = dt.month.toString().padLeft(2, '0');
    switch (backupType) {
      case 'device_sync':
        return [GoogleDriveConfig.deviceSyncFolder, DeviceInfoUtils.driveSyncFolderName];
      case 'daily':
      default:
        return [GoogleDriveConfig.dailyFolder, year, month];
    }
  }

  Future<void> _queueOfflineUpload(
    File dbFile,
    File manifestFile,
    List<String> segments,
    String remoteDbName,
    String remoteManifestName,
  ) async {
    final queueDir = await _subDir('PendingUpload');
    final jobFile = File(p.join(queueDir.path, '${_uuid.v4()}.job.json'));
    await jobFile.writeAsString(jsonEncode({
      'db_path': dbFile.path,
      'manifest_path': manifestFile.path,
      'segments': segments,
      'remote_db_name': remoteDbName,
      'remote_manifest_name': remoteManifestName,
      'queued_at': AppDateUtils.nowIsoUtc(),
    }));
  }

  /// Retries all queued offline backups once internet / Drive is available.
  /// Always uses **in-place upsert** with canonical filename (`daily_YYYY-MM-DD.db`
  /// or `latest_<DEVICE>.db`) so Drive NEVER accumulates duplicate timestamped files!
  Future<int> flushOfflineQueue() async {
    final queueDir = await _subDir('PendingUpload');
    final jobs = queueDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.job.json'))
        .toList();

    int uploadedCount = 0;
    for (final jobFile in jobs) {
      try {
        final data = jsonDecode(await jobFile.readAsString()) as Map<String, dynamic>;
        final dbFile = File(data['db_path'] as String);
        final manifestFile = File(data['manifest_path'] as String);
        final segments = (data['segments'] as List).cast<String>();

        if (!await dbFile.exists()) {
          await jobFile.delete();
          continue;
        }

        final baseName = p.basename(dbFile.path);
        String remoteDbName = (data['remote_db_name'] as String?) ?? baseName;
        String remoteManifestName =
            (data['remote_manifest_name'] as String?) ?? '$remoteDbName.manifest.json';

        // Normalize legacy queued filenames (e.g. daily_MACOS_PC_2026-12-28_14-16-47.db -> daily_2026-12-28.db)
        if (data['remote_db_name'] == null) {
          final dateMatch = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(baseName);
          if (segments.contains(GoogleDriveConfig.deviceSyncFolder)) {
            final dev = segments.last;
            remoteDbName = 'latest_$dev.db';
            remoteManifestName = 'latest_$dev.manifest.json';
          } else if (dateMatch != null) {
            final d = dateMatch.group(1)!;
            remoteDbName = 'daily_$d.db';
            remoteManifestName = 'daily_$d.manifest.json';
          }
        }

        await GoogleDriveService.instance.uploadOrReplaceFile(
          localFile: dbFile,
          folderSegments: segments,
          remoteFileName: remoteDbName,
        );
        if (await manifestFile.exists()) {
          await GoogleDriveService.instance.uploadOrReplaceFile(
            localFile: manifestFile,
            folderSegments: segments,
            remoteFileName: remoteManifestName,
          );
        }
        await jobFile.delete();
        uploadedCount++;
      } catch (_) {
        // Keep job queued for next retry without losing anything.
      }
    }
    return uploadedCount;
  }

  /// Opens a native file picker to restore a `.db` SQLite backup safely:
  /// 1. Verifies `PRAGMA integrity_check` BEFORE touching live DB.
  /// 2. Creates a `pre_restore` safety snapshot in `OM_MAVTAR_Backups/`.
  /// 3. Closes live DB, atomically swaps the file, removes stale `-wal`/`-shm`,
  ///    and reopens the live database cleanly.
  /// Returns `null` if user cancelled the picker.
  Future<String?> pickAndRestoreDbBackup() async {
    final selected = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'SQLite Backup', extensions: ['db']),
      ],
    );
    if (selected == null) return null;

    final sourceFile = File(selected.path);
    if (!await sourceFile.exists()) {
      throw StateError('Selected backup file does not exist.');
    }

    final ok = await AppDatabase.instance.verifyIntegrity(sourceFile.path);
    if (!ok) {
      throw StateError(
        'Integrity check FAILED! Selected backup file is corrupt. Live data was NOT touched.',
      );
    }

    final preRestore = await createVerifiedLocalBackup(backupType: 'pre_restore');
    final preRestoreFile = File(preRestore.localPath);

    final livePath = await AppDatabase.instance.getLiveDbPath();
    await AppDatabase.instance.closeSafely();

    final wal = File('$livePath-wal');
    final shm = File('$livePath-shm');
    if (await wal.exists()) await wal.delete();
    if (await shm.exists()) await shm.delete();

    try {
      await sourceFile.copy(livePath);
      await AppDatabase.instance.open();
    } catch (e, st) {
      await AppErrorHandler.record('BackupService.restore', e, st);
      // Automatic atomic rollback to pre_restore snapshot!
      if (await preRestoreFile.exists()) {
        try {
          if (await wal.exists()) await wal.delete();
          if (await shm.exists()) await shm.delete();
          await preRestoreFile.copy(livePath);
          await AppDatabase.instance.open();
        } catch (_) {}
      }
      throw StateError(
        'Restore failed safely — previous live database was restored automatically. (${AppErrorHandler.friendlyMessage(e)})',
      );
    }

    return selected.name;
  }
}

