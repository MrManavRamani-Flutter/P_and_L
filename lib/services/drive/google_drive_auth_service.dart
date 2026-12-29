import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/google_drive_config.dart';
import '../../core/utils/device_info_utils.dart';

/// Platform-aware Google Drive OAuth 2.0 Auth Service.
///
/// - Windows & macOS: Loopback OAuth 2.0 Desktop flow (`googleapis_auth`),
///   refresh token securely stored in Windows Credential Manager / macOS Keychain.
/// - Android & iOS: Native `google_sign_in` plugin with `drive.file` scope.
///
/// Uses a SINGLE Dedicated Normal @gmail.com account across all 4 devices.
class GoogleDriveAuthService {
  GoogleDriveAuthService._();
  static final GoogleDriveAuthService instance = GoogleDriveAuthService._();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );
  final GoogleSignIn _mobileGoogleSignIn = GoogleSignIn(
    scopes: GoogleDriveConfig.scopes,
  );

  AutoRefreshingAuthClient? _desktopClient;

  Future<File> _tokenFallbackFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, 'gdrive_token_local.json'));
  }

  Future<String?> _readDesktopToken() async {
    try {
      final raw = await _secureStorage.read(key: GoogleDriveConfig.tokenStorageKey);
      if (raw != null && raw.isNotEmpty) return raw;
    } catch (_) {
      // Fallback for ad-hoc signed macOS builds where Keychain returns -34018.
    }
    try {
      final f = await _tokenFallbackFile();
      if (await f.exists()) {
        final content = await f.readAsString();
        if (content.trim().isNotEmpty) return content;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeDesktopToken(String value) async {
    var savedSecurely = false;
    try {
      await _secureStorage.write(key: GoogleDriveConfig.tokenStorageKey, value: value);
      savedSecurely = true;
    } catch (_) {
      // Fallback for ad-hoc signed macOS builds where Keychain returns -34018.
    }
    if (!savedSecurely) {
      final f = await _tokenFallbackFile();
      await f.writeAsString(value, flush: true);
    }
  }

  Future<void> _deleteDesktopToken() async {
    try {
      await _secureStorage.delete(key: GoogleDriveConfig.tokenStorageKey);
    } catch (_) {}
    try {
      final f = await _tokenFallbackFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<bool> isSignedIn() async {
    if (DeviceInfoUtils.isDesktop) {
      final raw = await _readDesktopToken();
      return raw != null && raw.isNotEmpty;
    }
    return _mobileGoogleSignIn.isSignedIn();
  }

  /// Returns an authenticated HTTP client ready for Drive API v3 calls.
  Future<http.Client> getAuthenticatedClient({bool interactive = false}) async {
    if (DeviceInfoUtils.isDesktop) {
      return _getDesktopClient(interactive: interactive);
    }
    return _getMobileClient(interactive: interactive);
  }

  Future<http.Client> _getDesktopClient({required bool interactive}) async {
    if (_desktopClient != null) return _desktopClient!;

    if (!GoogleDriveConfig.isDesktopConfigured) {
      throw StateError(
        'Google Desktop OAuth Client ID is not configured. '
        'Follow GOOGLE_DRIVE_SETUP.md and pass --dart-define values.',
      );
    }

    final clientId = ClientId(
      GoogleDriveConfig.desktopClientId,
      GoogleDriveConfig.desktopClientSecret,
    );

    final savedJson = await _readDesktopToken();

    if (savedJson != null && savedJson.isNotEmpty) {
      final map = jsonDecode(savedJson) as Map<String, dynamic>;
      final creds = AccessCredentials.fromJson(map);
      _desktopClient = autoRefreshingClient(clientId, creds, http.Client());
      _listenAndPersistDesktopTokens(_desktopClient!);
      return _desktopClient!;
    }

    if (!interactive) {
      throw StateError('Google Drive is not signed in on this computer.');
    }

    final client = await clientViaUserConsent(
      clientId,
      GoogleDriveConfig.scopes,
      (String authUrl) async {
        final uri = Uri.parse(authUrl);
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          throw StateError('Could not open browser for Google Sign-In.');
        }
      },
    );

    _desktopClient = client;
    await _persistDesktopCredentials(client.credentials);
    _listenAndPersistDesktopTokens(client);
    return client;
  }

  void _listenAndPersistDesktopTokens(AutoRefreshingAuthClient client) {
    client.credentialUpdates.listen((creds) async {
      await _persistDesktopCredentials(creds);
    });
  }

  Future<void> _persistDesktopCredentials(AccessCredentials creds) async {
    await _writeDesktopToken(jsonEncode(creds.toJson()));
  }

  Future<http.Client> _getMobileClient({required bool interactive}) async {
    GoogleSignInAccount? account = await _mobileGoogleSignIn.signInSilently();
    if (account == null && interactive) {
      account = await _mobileGoogleSignIn.signIn();
    }
    if (account == null) {
      throw StateError('Google Drive sign-in cancelled or not connected.');
    }
    final headers = await account.authHeaders;
    return _GoogleAuthHeaderClient(headers);
  }

  Future<void> signOut() async {
    if (DeviceInfoUtils.isDesktop) {
      _desktopClient?.close();
      _desktopClient = null;
      await _deleteDesktopToken();
    } else {
      await _mobileGoogleSignIn.signOut();
    }
  }
}

class _GoogleAuthHeaderClient extends http.BaseClient {
  final Map<String, String> _headers;
  final http.Client _inner = http.Client();

  _GoogleAuthHeaderClient(this._headers);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

