import 'dart:io';
import 'package:crypto/crypto.dart';

/// SHA-256 integrity checks for every backup, merge, and restore file.
class HashUtils {
  static Future<String> sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  static Future<bool> verifyFileSha256(File file, String expectedHex) async {
    if (!await file.exists()) return false;
    final actual = await sha256OfFile(file);
    return actual.toLowerCase() == expectedHex.toLowerCase();
  }
}

