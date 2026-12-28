import 'dart:io';

/// Identifies the current allowed platform ONLY among:
/// Windows, macOS, Android, iOS.
class DeviceInfoUtils {
  static String get deviceId {
    if (Platform.isWindows) return 'WINDOWS_PC';
    if (Platform.isMacOS) return 'MACOS_PC';
    if (Platform.isAndroid) return 'ANDROID_MOBILE';
    if (Platform.isIOS) return 'IPHONE_IOS';
    throw UnsupportedError(
      'Unsupported platform. Allowed: Windows, macOS, Android, iOS only.',
    );
  }

  static bool get isDesktop => Platform.isWindows || Platform.isMacOS;
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// Each device uploads to its own folder inside Google Drive's DeviceSync/
  /// so no device can EVER overwrite another device's file.
  static String get driveSyncFolderName => deviceId;
}

