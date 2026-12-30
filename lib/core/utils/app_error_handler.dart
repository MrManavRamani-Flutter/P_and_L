import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Centralized Runtime Error Formatter & Rolling Log Writer.
///
/// Converts raw technical exceptions into clear, actionable messages for users
/// while persisting recent error diagnostics in `EmbroideryPro/error_logs.txt`
/// (capped at 500 KB) for support & debugging.
class AppErrorHandler {
  AppErrorHandler._();

  static const int _maxLogBytes = 500 * 1024;

  /// Converts any exception into a short, user-friendly message.
  static String friendlyMessage(Object error, {String fallback = 'Something went wrong. Please try again.'}) {
    final raw = error.toString();
    final lower = raw.toLowerCase();

    if (error is SocketException ||
        lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable')) {
      return 'Internet connection issue. Offline mode active — data local pe safe hai.';
    }
    if (error is TimeoutException || lower.contains('timed out')) {
      return 'Server response slow hai (Timeout). Thodi der mein dobara try karein.';
    }
    if (lower.contains('401') || lower.contains('unauthorized') || lower.contains('invalid_grant')) {
      return 'Google Drive session expire ho gaya hai. Settings → Drive se dobara Connect karein.';
    }
    if (lower.contains('403') || lower.contains('quota') || lower.contains('rate limit')) {
      return 'Google Drive rate limit / permission issue. 1–2 minute baad retry karein.';
    }
    if (lower.contains('database is locked') || lower.contains('sqlite_busy')) {
      return 'Database abhi busy hai. 2 second ruk kar dobara try karein.';
    }
    if (lower.contains('no space left') || lower.contains('enospc')) {
      return 'Device storage full hai. Kuch space free karke phir try karein.';
    }
    if (raw.startsWith('Bad state: ')) {
      return raw.replaceFirst('Bad state: ', '');
    }
    return raw.isEmpty ? fallback : raw;
  }

  /// Appends a timestamped diagnostic entry to `EmbroideryPro/error_logs.txt` silently.
  static Future<void> record(String source, Object error, [StackTrace? stack]) async {
    debugPrint('[$source] $error');
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'EmbroideryPro'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File(p.join(dir.path, 'error_logs.txt'));

      if (await file.exists() && await file.length() > _maxLogBytes) {
        final bak = File(p.join(dir.path, 'error_logs.prev.txt'));
        if (await bak.exists()) await bak.delete();
        await file.rename(bak.path);
      }

      final ts = DateTime.now().toIso8601String();
      final stackSnippet = stack == null
          ? ''
          : '\n  ${stack.toString().split('\n').take(4).join('\n  ')}';
      await file.writeAsString(
        '[$ts] [$source] $error$stackSnippet\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Never throw from an error logger.
    }
  }

  /// Reads the most recent diagnostic lines from `EmbroideryPro/error_logs.txt`.
  static Future<String> readRecentLogs({int maxLines = 40}) async {
    try {
      final base = await getApplicationSupportDirectory();
      final file = File(p.join(base.path, 'EmbroideryPro', 'error_logs.txt'));
      if (!await file.exists()) return 'No runtime errors recorded. System healthy!';
      final lines = await file.readAsLines();
      if (lines.isEmpty) return 'No runtime errors recorded. System healthy!';
      final tail = lines.length > maxLines ? lines.sublist(lines.length - maxLines) : lines;
      return tail.join('\n');
    } catch (e) {
      return 'Unable to read error logs: $e';
    }
  }

  /// Clears `EmbroideryPro/error_logs.txt`.
  static Future<void> clearLogs() async {
    try {
      final base = await getApplicationSupportDirectory();
      final file = File(p.join(base.path, 'EmbroideryPro', 'error_logs.txt'));
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

