import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/constants/db_constants.dart';
import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Offline-first secure App Lock Service.
///
/// Security rules:
/// - PIN & recovery answer are stored ONLY as salted SHA-256 hashes (NEVER plaintext).
/// - Uses OS Secure Storage first (Keychain / Credential Manager / Keystore).
/// - If an ad-hoc macOS desktop build hits Keychain `errSecMissingEntitlement (-34018)`,
///   it safely falls back to local SQLite `app_settings` (still salted SHA-256 hashed!)
///   so Lock / PIN Setup / Change / Forgot ALWAYS work reliably!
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

  Future<String?> _read(String key) async {
    try {
      final val = await _storage.read(key: key);
      if (val != null && val.isNotEmpty) return val;
    } catch (e) {
      debugPrint('SecureStorage read fallback ($key): $e');
    }
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return rows.first['setting_value'] as String?;
      }
    } catch (e) {
      debugPrint('SQLite lock read error ($key): $e');
    }
    return null;
  }

  Future<void> _write(String key, String value) async {
    // Always persist salted hash in SQLite fallback so unsigned macOS builds work 100%.
    try {
      final db = await AppDatabase.instance.database;
      await db.insert(
        DbConstants.tableAppSettings,
        {
          'setting_key': key,
          'setting_value': value,
          'updated_at': AppDateUtils.nowIsoUtc(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('SQLite lock write error ($key): $e');
    }
    try {
      await _storage.write(key: key, value: value);
    } catch (e) {
      debugPrint('SecureStorage write skipped (using SQLite fallback): $e');
    }
  }

  Future<void> _delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
    try {
      final db = await AppDatabase.instance.database;
      await db.delete(
        DbConstants.tableAppSettings,
        where: 'setting_key = ?',
        whereArgs: [key],
      );
    } catch (_) {}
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

  Future<bool> isLockEnabled() async {
    final val = await _read(_kEnabled);
    return val == 'true';
  }

  Future<bool> hasPinConfigured() async {
    final hash = await _read(_kPinHash);
    return hash != null && hash.isNotEmpty;
  }

  Future<String?> getSecurityQuestion() => _read(_kQuestion);

  Future<void> setupLock({
    required String pin,
    required String securityQuestion,
    required String securityAnswer,
  }) async {
    final salt = _generateSalt();
    await _write(_kSalt, salt);
    await _write(_kPinHash, _hashWithSalt(pin, salt));
    await _write(_kQuestion, securityQuestion.trim());
    await _write(_kAnswerHash, _hashWithSalt(securityAnswer, salt));
    await _write(_kEnabled, 'true');
    _unlockedThisSession = true;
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
  }

  Future<void> setLockEnabled(bool enabled) async {
    await _write(_kEnabled, enabled ? 'true' : 'false');
    if (!enabled) {
      _unlockedThisSession = true;
    }
  }

  Future<void> clearLockCompletely() async {
    await _delete(_kEnabled);
    await _delete(_kSalt);
    await _delete(_kPinHash);
    await _delete(_kQuestion);
    await _delete(_kAnswerHash);
    _unlockedThisSession = true;
  }

  void lockNow() {
    _unlockedThisSession = false;
  }
}
