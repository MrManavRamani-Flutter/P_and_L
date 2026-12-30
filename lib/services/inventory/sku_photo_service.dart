import 'dart:io';

import 'package:path/path.dart' as p;

import '../../data/database/app_database.dart';

/// Local Design / SKU Photo Attachment Store (`EmbroideryPro/sku_photos/`).
class SkuPhotoService {
  SkuPhotoService._();
  static final SkuPhotoService instance = SkuPhotoService._();

  String _safeName(String sku) => sku.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_-]'), '_');

  Future<Directory> _dir() async {
    final base = await AppDatabase.instance.getAppStorageDir();
    final d = Directory(p.join(base.path, 'sku_photos'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File?> getPhoto(String sku) async {
    final d = await _dir();
    final key = _safeName(sku);
    for (final ext in const ['.jpg', '.jpeg', '.png', '.webp']) {
      final f = File(p.join(d.path, '$key$ext'));
      if (await f.exists()) return f;
    }
    return null;
  }

  Future<File> savePhoto(String sku, String sourcePath) async {
    await deletePhoto(sku);
    final d = await _dir();
    final ext = p.extension(sourcePath).toLowerCase();
    final safeExt = const ['.jpg', '.jpeg', '.png', '.webp'].contains(ext) ? ext : '.jpg';
    final dest = File(p.join(d.path, '${_safeName(sku)}$safeExt'));
    return File(sourcePath).copy(dest.path);
  }

  Future<void> deletePhoto(String sku) async {
    final existing = await getPhoto(sku);
    if (existing != null && await existing.exists()) {
      await existing.delete();
    }
  }
}
