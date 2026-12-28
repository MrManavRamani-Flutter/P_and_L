/// Google Drive OAuth 2.0 & Folder Configuration.
///
/// SECURITY RULE:
/// Never commit real client secrets to Git!
/// Load Desktop OAuth credentials from a local secure file or --dart-define.
class GoogleDriveConfig {
  /// Minimum required scope — ONLY accesses files/folders created by this app.
  /// Keeps backup files VISIBLE in Google Drive inside [rootFolderName].
  static const List<String> scopes = <String>[
    'https://www.googleapis.com/auth/drive.file',
  ];

  /// Visible root folder name inside the dedicated @gmail.com Google Drive.
  static const String rootFolderName = 'EmbroideryProductionBackups';

  /// Standard sub-folders created automatically on Google Drive.
  static const String deviceSyncFolder = 'DeviceSync';
  static const String dailyFolder = 'Daily';
  static const String weeklyFolder = 'Weekly';
  static const String monthlyFolder = 'Monthly';
  static const String yearlyFolder = 'Yearly';
  static const String conflictArchiveFolder = 'ConflictArchive';
  static const String logsFolder = 'Logs';

  /// Desktop (Windows & macOS) OAuth 2.0 Client ID from Google Cloud Console.
  /// Pass via: flutter run --dart-define=GOOGLE_DESKTOP_CLIENT_ID=...
  static const String desktopClientId = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_ID',
    defaultValue: 'YOUR_DESKTOP_CLIENT_ID.apps.googleusercontent.com',
  );

  /// Desktop (Windows & macOS) OAuth 2.0 Client Secret.
  /// Pass via: flutter run --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=...
  static const String desktopClientSecret = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_SECRET',
    defaultValue: 'YOUR_DESKTOP_CLIENT_SECRET',
  );

  /// Secure storage keys (Windows Credential Manager / macOS Keychain /
  /// Android Keystore / iOS Keychain).
  static const String tokenStorageKey = 'gdrive_oauth_credentials_json_v1';
  static const String rootFolderIdStorageKey = 'gdrive_root_folder_id_v1';

  static bool get isDesktopConfigured =>
      desktopClientId.isNotEmpty &&
      !desktopClientId.startsWith('YOUR_DESKTOP_CLIENT_ID');
}

