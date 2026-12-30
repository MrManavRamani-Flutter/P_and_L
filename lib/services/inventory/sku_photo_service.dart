import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../security/audit_log_service.dart';

/// Cross-platform & Google-Drive-Synced Design / SKU Photo Store.
/// - Uses `XFile.readAsBytes()` (100% safe on Android scoped storage, iOS, macOS & Windows)
/// - Persists inside SQLite `sku_photos` (for multi-device Drive sync) + local cache
/// - Evicts Flutter `ImageCache` automatically so photo updates appear immediately!
class SkuPhotoService {
  SkuPhotoService._();
  static final SkuPhotoService instance = SkuPhotoService._();
  static const String tableName = 'sku_photos';

  String _normSku(String sku) => sku.trim().toUpperCase();
  String _safeName(String sku) => _normSku(sku).replaceAll(RegExp(r'[^A-Z0-9_-]'), '_');

  Future<Directory> _dir() async {
    final base = await AppDatabase.instance.getAppStorageDir();
    final d = Directory(p.join(base.path, 'sku_photos'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Set<String>> listSkusWithPhotos() async {
    final db = await AppDatabase.instance.database;
    try {
      final rows = await db.query(tableName, columns: ['sku_code'], where: 'is_deleted = 0');
      return rows.map((r) => _normSku('${r['sku_code'] ?? ''}')).where((s) => s.isNotEmpty).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<File?> getPhoto(String sku) async {
    final norm = _normSku(sku);
    final d = await _dir();
    final key = _safeName(norm);
    for (final ext in const ['.jpg', '.jpeg', '.png', '.webp']) {
      final f = File(p.join(d.path, '$key$ext'));
      if (await f.exists()) return f;
    }

    // Fallback: materialize from synced SQLite `sku_photos` table (e.g. synced from another device)
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        tableName,
        where: 'sku_code = ? AND is_deleted = 0',
        whereArgs: [norm],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final b64 = '${rows.first['image_base64'] ?? ''}';
      final ext = '${rows.first['ext'] ?? '.jpg'}';
      if (b64.isEmpty) return null;
      final bytes = base64Decode(b64);
      final dest = File(p.join(d.path, '$key$ext'));
      await dest.writeAsBytes(bytes, flush: true);
      return dest;
    } catch (_) {
      return null;
    }
  }

  Future<File> savePhotoFromXFile(String sku, XFile picked) async {
    final norm = _normSku(sku);
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('Selected image file is empty.');
    }
    if (bytes.length > 5 * 1024 * 1024) {
      throw StateError('Image size 5 MB se kam honi chahiye.');
    }

    await _deleteLocalFiles(norm);
    final d = await _dir();
    final rawExt = p.extension(picked.name).toLowerCase();
    final ext = const ['.jpg', '.jpeg', '.png', '.webp'].contains(rawExt) ? rawExt : '.jpg';
    final dest = File(p.join(d.path, '${_safeName(norm)}$ext'));
    await dest.writeAsBytes(bytes, flush: true);

    try {
      await FileImage(dest).evict();
    } catch (_) {}

    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    await db.insert(
      tableName,
      {
        'sku_code': norm,
        'image_base64': base64Encode(bytes),
        'ext': ext,
        'device_id': DeviceInfoUtils.deviceId,
        'updated_at': now,
        'is_deleted': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    await AuditLogService.instance.log(
      action: 'UPDATE',
      table: tableName,
      recordId: norm,
      summary: 'Attached design photo for $norm (${(bytes.length / 1024).toStringAsFixed(0)} KB)',
    );
    return dest;
  }

  Future<void> _deleteLocalFiles(String normSku) async {
    final d = await _dir();
    final key = _safeName(normSku);
    for (final ext in const ['.jpg', '.jpeg', '.png', '.webp']) {
      final f = File(p.join(d.path, '$key$ext'));
      if (await f.exists()) {
        try {
          await FileImage(f).evict();
        } catch (_) {}
        await f.delete();
      }
    }
  }

  Future<void> deletePhoto(String sku) async {
    final norm = _normSku(sku);
    await _deleteLocalFiles(norm);
    final db = await AppDatabase.instance.database;
    await db.update(
      tableName,
      {
        'is_deleted': 1,
        'updated_at': AppDateUtils.nowIsoUtc(),
      },
      where: 'sku_code = ?',
      whereArgs: [norm],
    );
    await AuditLogService.instance.log(
      action: 'DELETE',
      table: tableName,
      recordId: norm,
      summary: 'Removed design photo for $norm',
    );
  }
}
