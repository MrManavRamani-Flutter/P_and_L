import 'dart:io';
import 'package:path/path.dart' as p;

import '../../data/database/app_database.dart';
import '../drive/google_drive_service.dart';
import 'backup_service.dart';

/// 8-Step Safe Restore Service with automatic `pre_restore` backup & rollback.
class RestoreService {
  RestoreService._();
  static final RestoreService instance = RestoreService._();

  Future<void> restoreFromDriveFile({
    required String driveFileId,
    required String fileName,
  }) async {
    final baseDir = await AppDatabase.instance.getAppStorageDir();
    final tempPath = p.join(baseDir.path, 'temp_restore_$fileName');

    // Step 1-2: Download selected backup to temp file
    final downloaded = await GoogleDriveService.instance.downloadFile(
      driveFileId: driveFileId,
      destinationPath: tempPath,
    );

    // Step 3: Verify integrity BEFORE touching live database
    final isValid = await AppDatabase.instance.verifyIntegrity(downloaded.path);
    if (!isValid) {
      if (await downloaded.exists()) await downloaded.delete();
      throw StateError('Downloaded backup failed integrity check. Restore aborted.');
    }

    // Step 4-5: Create automatic pre_restore safety backup
    final safetyBackup = await BackupService.instance.createVerifiedLocalBackup(
      backupType: 'pre_restore',
    );

    final livePath = await AppDatabase.instance.getLiveDbPath();

    // Step 6: Safely checkpoint & close live database
    await AppDatabase.instance.closeSafely();

    // Step 7: Atomic swap with instant rollback if anything fails
    try {
      final liveFile = File(livePath);
      final walFile = File('$livePath-wal');
      final shmFile = File('$livePath-shm');
      if (await walFile.exists()) await walFile.delete();
      if (await shmFile.exists()) await shmFile.delete();
      if (await liveFile.exists()) await liveFile.delete();
      await downloaded.copy(livePath);
      await downloaded.delete();
    } catch (e) {
      // Instant rollback to pre_restore safety backup
      await File(safetyBackup.localPath).copy(livePath);
      rethrow;
    } finally {
      // Step 8: Safely reopen database
      await AppDatabase.instance.open();
    }
  }
}

