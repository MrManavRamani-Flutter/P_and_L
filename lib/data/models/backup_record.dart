class BackupRecord {
  static const String tableName = 'backup_history';
  static const String colUuid = 'backup_uuid';
  static const String colBackupType = 'backup_type';
  static const String colFileName = 'file_name';
  static const String colLocalPath = 'local_path';
  static const String colDriveFileId = 'drive_file_id';
  static const String colFileSizeBytes = 'file_size_bytes';
  static const String colSha256Checksum = 'sha256_checksum';
  static const String colStatus = 'status';
  static const String colErrorMessage = 'error_message';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';

  final String backupUuid;
  final String backupType;
  final String fileName;
  final String localPath;
  final String? driveFileId;
  final int fileSizeBytes;
  final String sha256Checksum;
  final String status;
  final String? errorMessage;
  final String deviceId;
  final String createdAt;

  const BackupRecord({
    required this.backupUuid,
    required this.backupType,
    required this.fileName,
    required this.localPath,
    this.driveFileId,
    required this.fileSizeBytes,
    required this.sha256Checksum,
    required this.status,
    this.errorMessage,
    required this.deviceId,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        colUuid: backupUuid,
        colBackupType: backupType,
        colFileName: fileName,
        colLocalPath: localPath,
        colDriveFileId: driveFileId,
        colFileSizeBytes: fileSizeBytes,
        colSha256Checksum: sha256Checksum,
        colStatus: status,
        colErrorMessage: errorMessage,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
      };
}
