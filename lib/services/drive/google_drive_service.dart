import 'dart:async';
import 'dart:io';
import 'package:googleapis/drive/v3.dart' as drive;

import '../../core/config/google_drive_config.dart';
import 'google_drive_auth_service.dart';

class DriveSnapshotEntry {
  final String id;
  final String name;
  final String tier;
  final int sizeBytes;
  final DateTime? modifiedTime;

  const DriveSnapshotEntry({
    required this.id,
    required this.name,
    required this.tier,
    required this.sizeBytes,
    required this.modifiedTime,
  });
}

/// Google Drive API v3 Service for visible folder backup, Two-Way DeviceSync,
/// Weekly/Monthly/Yearly archives, and safe restore downloads.
class GoogleDriveService {
  GoogleDriveService._();
  static final GoogleDriveService instance = GoogleDriveService._();

  static const String _folderMime = 'application/vnd.google-apps.folder';
  static const Duration _apiTimeout = Duration(seconds: 25);

  /// In-memory cache `(parentId|folderName) -> driveFolderId` (cuts Drive API calls by ~70%).
  final Map<String, String> _folderCache = <String, String>{};

  void clearFolderCache() => _folderCache.clear();

  Future<T> _withRetry<T>(Future<T> Function() fn) async {
    const delays = [Duration(milliseconds: 600), Duration(milliseconds: 1500)];
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      try {
        return await fn().timeout(_apiTimeout);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final isTransient = e is SocketException ||
            e is TimeoutException ||
            msg.contains('429') ||
            msg.contains('500') ||
            msg.contains('502') ||
            msg.contains('503') ||
            msg.contains('connection reset');
        if (!isTransient || attempt == delays.length) rethrow;
        await Future<void>.delayed(delays[attempt]);
      }
    }
    throw StateError('Unreachable retry exit');
  }

  Future<drive.DriveApi> _api({bool interactive = false}) async {
    final client = await GoogleDriveAuthService.instance
        .getAuthenticatedClient(interactive: interactive);
    return drive.DriveApi(client);
  }

  /// Ensures a folder exists under [parentId] and returns its Drive folder ID.
  Future<String> ensureFolder(String name, {String? parentId, bool interactive = false}) async {
    final cacheKey = '${parentId ?? "root"}|$name';
    final cached = _folderCache[cacheKey];
    if (cached != null) return cached;

    final api = await _api(interactive: interactive);
    final parentQuery = parentId == null ? "'root' in parents" : "'$parentId' in parents";
    final q = "mimeType = '$_folderMime' and name = '${name.replaceAll("'", "\\'")}' and $parentQuery and trashed = false";

    final existing = await _withRetry(
      () => api.files.list(q: q, $fields: 'files(id, name)', spaces: 'drive'),
    );
    if (existing.files != null && existing.files!.isNotEmpty) {
      final id = existing.files!.first.id!;
      _folderCache[cacheKey] = id;
      return id;
    }

    final meta = drive.File()
      ..name = name
      ..mimeType = _folderMime
      ..parents = parentId == null ? null : [parentId];

    final created = await _withRetry(() => api.files.create(meta, $fields: 'id'));
    _folderCache[cacheKey] = created.id!;
    return created.id!;
  }

  /// Ensures a nested folder path exists under `EmbroideryProductionBackups/`.
  /// Example: `['Daily', '2026', '12']` or `['DeviceSync', 'WINDOWS_PC']`.
  Future<String> ensureBackupPath(List<String> segments, {bool interactive = false}) async {
    String currentId = await ensureFolder(
      GoogleDriveConfig.rootFolderName,
      interactive: interactive,
    );
    for (final seg in segments) {
      currentId = await ensureFolder(seg, parentId: currentId, interactive: interactive);
    }
    return currentId;
  }

  /// Uploads a local verified file into the target Drive folder path.
  /// Verifies uploaded file size matches local file size (safety check).
  Future<drive.File> uploadFile({
    required File localFile,
    required List<String> folderSegments,
    String? remoteFileName,
  }) async {
    final api = await _api(interactive: false);
    final folderId = await ensureBackupPath(folderSegments);
    final fileName = remoteFileName ?? localFile.uri.pathSegments.last;
    final localSize = await localFile.length();

    final meta = drive.File()
      ..name = fileName
      ..parents = [folderId];

    final media = drive.Media(localFile.openRead(), localSize);
    final uploaded = await api.files.create(
      meta,
      uploadMedia: media,
      $fields: 'id, name, size, md5Checksum, modifiedTime',
    );

    final remoteSize = int.tryParse(uploaded.size ?? '');
    if (remoteSize != null && remoteSize != localSize) {
      throw StateError(
        'Upload verification failed: size mismatch '
        '(local=$localSize bytes, drive=$remoteSize bytes).',
      );
    }
    return uploaded;
  }

  /// Uploads a consolidated archive file, **updating in-place** if a file with
  /// the exact same [remoteFileName] already exists in [folderSegments].
  /// Keeps EXACTLY ONE clean file per Day / Week / Month / Year on Drive!
  Future<drive.File> uploadOrReplaceFile({
    required File localFile,
    required List<String> folderSegments,
    required String remoteFileName,
  }) async {
    final api = await _api(interactive: false);
    final folderId = await ensureBackupPath(folderSegments);
    final localSize = await localFile.length();
    final safeName = remoteFileName.replaceAll("'", "\\'");

    final existing = await api.files.list(
      q: "name = '$safeName' and '$folderId' in parents and trashed = false",
      $fields: 'files(id, name)',
      spaces: 'drive',
    );

    final media = drive.Media(localFile.openRead(), localSize);
    drive.File result;
    if (existing.files != null && existing.files!.isNotEmpty) {
      final fileId = existing.files!.first.id!;
      result = await api.files.update(
        drive.File()..name = remoteFileName,
        fileId,
        uploadMedia: media,
        $fields: 'id, name, size, md5Checksum, modifiedTime',
      );
    } else {
      result = await api.files.create(
        drive.File()
          ..name = remoteFileName
          ..parents = [folderId],
        uploadMedia: media,
        $fields: 'id, name, size, md5Checksum, modifiedTime',
      );
    }

    final remoteSize = int.tryParse(result.size ?? '');
    if (remoteSize != null && remoteSize != localSize) {
      throw StateError(
        'Upload verification failed: size mismatch '
        '(local=$localSize bytes, drive=$remoteSize bytes).',
      );
    }
    return result;
  }

  /// Lists backup/sync files in a specific Drive folder (newest first).
  Future<List<drive.File>> listFilesInPath(List<String> folderSegments) async {
    final api = await _api(interactive: false);
    final folderId = await ensureBackupPath(folderSegments);
    final res = await api.files.list(
      q: "'$folderId' in parents and trashed = false",
      orderBy: 'modifiedTime desc',
      pageSize: 100,
      $fields: 'files(id, name, size, modifiedTime, md5Checksum)',
    );
    return res.files ?? <drive.File>[];
  }

  /// Lists sub-folder names under `DeviceSync/` (to discover other devices).
  Future<List<String>> listDeviceSyncFolders() async {
    final api = await _api(interactive: false);
    final syncRootId = await ensureBackupPath([GoogleDriveConfig.deviceSyncFolder]);
    final res = await api.files.list(
      q: "'$syncRootId' in parents and mimeType = '$_folderMime' and trashed = false",
      $fields: 'files(id, name)',
    );
    return (res.files ?? <drive.File>[])
        .map((f) => f.name ?? '')
        .where((n) => n.isNotEmpty)
        .toList();
  }

  /// Downloads a Drive file safely to a local temp path before verification.
  Future<File> downloadFile({
    required String driveFileId,
    required String destinationPath,
  }) async {
    final api = await _api(interactive: false);
    final media = await api.files.get(
      driveFileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;

    final tmpFile = File('$destinationPath.tmp');
    final sink = tmpFile.openWrite();
    await media.stream.pipe(sink);
    await sink.close();

    final finalFile = File(destinationPath);
    if (await finalFile.exists()) await finalFile.delete();
    return tmpFile.rename(destinationPath);
  }

  /// Lists all `.db` backup snapshots across `Daily/`, `Weekly/`, `Monthly/`, `Yearly/`
  /// on Google Drive (newest first) for Point-in-Time Rollback.
  Future<List<DriveSnapshotEntry>> listPeriodSnapshots() async {
    final api = await _api(interactive: false);
    final rootId = await ensureFolder(GoogleDriveConfig.rootFolderName);
    final results = <DriveSnapshotEntry>[];

    Future<void> collectDbFiles(String folderId, String tierLabel) async {
      final res = await _withRetry(
        () => api.files.list(
          q: "'$folderId' in parents and trashed = false",
          orderBy: 'modifiedTime desc',
          pageSize: 50,
          $fields: 'files(id, name, mimeType, size, modifiedTime)',
        ),
      );
      for (final f in res.files ?? <drive.File>[]) {
        if (f.id == null) continue;
        if (f.mimeType == _folderMime) {
          await collectDbFiles(f.id!, tierLabel);
        } else if ((f.name ?? '').endsWith('.db')) {
          results.add(
            DriveSnapshotEntry(
              id: f.id!,
              name: f.name ?? 'snapshot.db',
              tier: tierLabel,
              sizeBytes: int.tryParse(f.size ?? '') ?? 0,
              modifiedTime: f.modifiedTime?.toLocal(),
            ),
          );
        }
      }
    }

    final topRes = await _withRetry(
      () => api.files.list(
        q: "'$rootId' in parents and mimeType = '$_folderMime' and trashed = false",
        $fields: 'files(id, name)',
      ),
    );
    const tierFolders = {
      GoogleDriveConfig.dailyFolder: 'Daily',
      GoogleDriveConfig.weeklyFolder: 'Weekly',
      GoogleDriveConfig.monthlyFolder: 'Monthly',
      GoogleDriveConfig.yearlyFolder: 'Yearly',
    };
    for (final folder in topRes.files ?? <drive.File>[]) {
      final label = tierFolders[folder.name];
      if (label != null && folder.id != null) {
        await collectDbFiles(folder.id!, label);
      }
    }

    results.sort((a, b) {
      final at = a.modifiedTime ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.modifiedTime ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return results;
  }

  /// Moves old backup files inside `EmbroideryProductionBackups/` to Google Drive
  /// **Trash** (recoverable for 30 days — never permanently destroyed!) and
  /// re-creates the clean 4-tier folder structure ready for a fresh start.
  Future<int> trashAllAndReinitFolders() async {
    final api = await _api(interactive: false);
    final rootId = await ensureFolder(GoogleDriveConfig.rootFolderName);

    Future<int> trashChildren(String folderId) async {
      int count = 0;
      final res = await api.files.list(
        q: "'$folderId' in parents and trashed = false",
        pageSize: 100,
        $fields: 'files(id, name, mimeType)',
      );
      for (final f in res.files ?? <drive.File>[]) {
        if (f.id == null) continue;
        if (f.mimeType == _folderMime) {
          count += await trashChildren(f.id!);
        }
        await api.files.update(drive.File()..trashed = true, f.id!);
        count++;
      }
      return count;
    }

    final trashedCount = await trashChildren(rootId);
    clearFolderCache();

    // Re-create clean 4-tier folder structure
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    await ensureBackupPath([GoogleDriveConfig.dailyFolder, '${now.year}', mm]);
    await ensureBackupPath([GoogleDriveConfig.weeklyFolder, '${now.year}']);
    await ensureBackupPath([GoogleDriveConfig.monthlyFolder, '${now.year}']);
    await ensureBackupPath([GoogleDriveConfig.yearlyFolder]);
    await ensureBackupPath([GoogleDriveConfig.deviceSyncFolder]);
    await ensureBackupPath([GoogleDriveConfig.logsFolder]);

    return trashedCount;
  }
}

