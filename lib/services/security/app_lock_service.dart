import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Offline-first secure App Lock Service.
///
/// Security rules:
/// - PIN & recovery answer are stored ONLY as salted SHA-256 hashes inside
///   OS secure storage (Windows Credential Manager / macOS Keychain /
///   Android Keystore / iOS Keychain).
/// - Unlock state is strictly in-memory so closing & reopening the app ALWAYS
///   prompts the Login / Lock screen when Lock is enabled.
class AppLockService {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  static const String _kEnabled = 'app_lock_enabled_v1';
  static const String _kSalt = 'app_lock_salt_v1';
  static const String _kPinHash = 'app_lock_pin_hash_v1';
  static const String _kQuestion = 'app_lock_security_question_v1';
  static const String _kAnswerHash = 'app_lock_answer_hash_v1';

  bool _unlockedThisSession = false;

  bool get isUnlockedThisSession => _unlockedThisSession;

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

  Future<bool> isLockEnabled() async {
    final val = await _storage.read(key: _kEnabled);
    return val == 'true';
  }

  Future<bool> hasPinConfigured() async {
    final hash = await _storage.read(key: _kPinHash);
    return hash != null && hash.isNotEmpty;
  }

  Future<String?> getSecurityQuestion() async {
    return _storage.read(key: _kQuestion);
  }

  Future<void> setupLock({
    required String pin,
    required String securityQuestion,
    required String securityAnswer,
  }) async {
    final salt = _generateSalt();
    await _storage.write(key: _kSalt, value: salt);
    await _storage.write(key: _kPinHash, value: _hashWithSalt(pin, salt));
    await _storage.write(key: _kQuestion, value: securityQuestion.trim());
    await _storage.write(key: _kAnswerHash, value: _hashWithSalt(securityAnswer, salt));
    await _storage.write(key: _kEnabled, value: 'true');
    _unlockedThisSession = true;
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _storage.read(key: _kSalt);
    final storedHash = await _storage.read(key: _kPinHash);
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
    final salt = await _storage.read(key: _kSalt) ?? _generateSalt();
    await _storage.write(key: _kSalt, value: salt);
    await _storage.write(key: _kPinHash, value: _hashWithSalt(newPin, salt));
    return true;
  }

  Future<bool> verifyRecoveryAnswer(String answer) async {
    final salt = await _storage.read(key: _kSalt);
    final storedHash = await _storage.read(key: _kAnswerHash);
    if (salt == null || storedHash == null) return false;
    return _hashWithSalt(answer, salt) == storedHash;
  }

  Future<void> resetPinAfterRecovery(String newPin) async {
    final salt = await _storage.read(key: _kSalt) ?? _generateSalt();
    await _storage.write(key: _kSalt, value: salt);
    await _storage.write(key: _kPinHash, value: _hashWithSalt(newPin, salt));
    await _storage.write(key: _kEnabled, value: 'true');
    _unlockedThisSession = true;
  }

  Future<void> setLockEnabled(bool enabled) async {
    await _storage.write(key: _kEnabled, value: enabled ? 'true' : 'false');
    if (!enabled) {
      _unlockedThisSession = true;
    }
  }

  Future<void> clearLockCompletely() async {
    await _storage.delete(key: _kEnabled);
    await _storage.delete(key: _kSalt);
    await _storage.delete(key: _kPinHash);
    await _storage.delete(key: _kQuestion);
    await _storage.delete(key: _kAnswerHash);
    _unlockedThisSession = true;
  }

  void lockNow() {
    _unlockedThisSession = false;
  }
}

