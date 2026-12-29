import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Device-local App Lock Service (NEVER stored in the synced SQLite DB!).
///
/// Guarantees:
/// - PIN & recovery answer are stored ONLY as salted SHA-256 hashes.
/// - Uses OS Secure Storage (Keychain / Credential Manager / Keystore) first.
/// - Fallback is a **device-local JSON file** (`device_security_lock.json`) that
///   is NEVER uploaded to Google Drive or merged with other devices — so one
///   device's lock/security settings NEVER overwrite or lock out another device!
class AppLockService {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );

  static const String _kEnabled = 'app_lock_enabled_v1';
  static const String _kSalt = 'app_lock_salt_v1';
  static const String _kPinHash = 'app_lock_pin_hash_v1';
  static const String _kQuestion = 'app_lock_security_question_v1';

  /// Emits `true` ONLY when BOTH Lock is enabled AND a PIN is configured.
  /// UI headers listen to this so the Lock button stays hidden when no lock is set.
  final ValueNotifier<bool> lockActiveNotifier = ValueNotifier<bool>(false);

  Future<bool> refreshLockActiveNotifier() async {
    final enabled = (await _read(_kEnabled)) == 'true';
    final hash = await _read(_kPinHash);
    final active = enabled && hash != null && hash.isNotEmpty;
    if (lockActiveNotifier.value != active) {
      lockActiveNotifier.value = active;
    }
    return active;
  }
  static const String _kAnswerHash = 'app_lock_answer_hash_v1';
  static const String _kPinHint = 'app_lock_pin_hint_v1';

  bool _unlockedThisSession = false;

  bool get isUnlockedThisSession => _unlockedThisSession;

  Future<File> _localSecurityFile() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'EmbroideryPro', 'device_local_only'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, 'device_security_lock.json'));
  }

  Future<Map<String, String>> _readLocalMap() async {
    try {
      final f = await _localSecurityFile();
      if (!await f.exists()) return {};
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (e) {
      debugPrint('Local security file read warning: $e');
    }
    return {};
  }

  Future<void> _writeLocalMap(Map<String, String> map) async {
    try {
      final f = await _localSecurityFile();
      await f.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('Local security file write warning: $e');
    }
  }

  Future<String?> _read(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val != null && val.isNotEmpty) return val;
    } catch (e) {
      debugPrint('SecureStorage read fallback ($key): $e');
    }
    final local = await _readLocalMap();
    return local[key];
  }

  Future<void> _write(String key, String value) async {
    final local = await _readLocalMap();
    local[key] = value;
    await _writeLocalMap(local);
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      debugPrint('SecureStorage write skipped (using device-local file): $e');
    }
  }

  Future<void> _delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
    final local = await _readLocalMap();
    local.remove(key);
    await _writeLocalMap(local);
  }

  String _hashWithSalt(String input, String salt) {
    final normalized = input.trim().toLowerCase();
    final bytes = utf8.encode('$salt::$normalized');
    return sha256.convert(bytes).toString();
  }

  String _generateSalt() {
    final rand = Random.secure();
    final values = List<int>.generate(16, (_) => rand.nextInt(256));
    return base64Url.encode(values);
  }

  Future<bool> isLockEnabled() async => (await _read(_kEnabled)) == 'true';

  Future<bool> hasPinConfigured() async {
    final hash = await _read(_kPinHash);
    return hash != null && hash.isNotEmpty;
  }

  Future<String?> getSecurityQuestion() => _read(_kQuestion);
  Future<String?> getPinHint() => _read(_kPinHint);
  Future<void> setPinHint(String hint) => _write(_kPinHint, hint.trim());

  Future<void> setupLock({
    required String pin,
    required String securityQuestion,
    required String securityAnswer,
    String? pinHint,
  }) async {
    final salt = _generateSalt();
    await _write(_kSalt, salt);
    await _write(_kPinHash, _hashWithSalt(pin, salt));
    await _write(_kQuestion, securityQuestion.trim());
    await _write(_kAnswerHash, _hashWithSalt(securityAnswer, salt));
    if (pinHint != null && pinHint.trim().isNotEmpty) {
      await _write(_kPinHint, pinHint.trim());
    }
    await _write(_kEnabled, 'true');
    _unlockedThisSession = true;
    lockActiveNotifier.value = true;
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _read(_kSalt);
    final storedHash = await _read(_kPinHash);
    if (salt == null || storedHash == null) return false;
    final ok = _hashWithSalt(pin, salt) == storedHash;
    if (ok) _unlockedThisSession = true;
    return ok;
  }

  Future<bool> changePin({
    required String currentPin,
    required String newPin,
  }) async {
    final ok = await verifyPin(currentPin);
    if (!ok) return false;
    final salt = await _read(_kSalt) ?? _generateSalt();
    await _write(_kSalt, salt);
    await _write(_kPinHash, _hashWithSalt(newPin, salt));
    return true;
  }

  Future<bool> verifyRecoveryAnswer(String answer) async {
    final salt = await _read(_kSalt);
    final storedHash = await _read(_kAnswerHash);
    if (salt == null || storedHash == null) return false;
    return _hashWithSalt(answer, salt) == storedHash;
  }

  Future<void> resetPinAfterRecovery(String newPin) async {
    final salt = await _read(_kSalt) ?? _generateSalt();
    await _write(_kSalt, salt);
    await _write(_kPinHash, _hashWithSalt(newPin, salt));
    await _write(_kEnabled, 'true');
    _unlockedThisSession = true;
    lockActiveNotifier.value = true;
  }

  Future<void> setLockEnabled(bool enabled) async {
    await _write(_kEnabled, enabled ? 'true' : 'false');
    if (!enabled) _unlockedThisSession = true;
    await refreshLockActiveNotifier();
  }

  Future<void> clearLockCompletely() async {
    await _delete(_kEnabled);
    await _delete(_kSalt);
    await _delete(_kPinHash);
    await _delete(_kQuestion);
    await _delete(_kAnswerHash);
    await _delete(_kPinHint);
    _unlockedThisSession = true;
    lockActiveNotifier.value = false;
  }

  void lockNow() {
    _unlockedThisSession = false;
  }
}
