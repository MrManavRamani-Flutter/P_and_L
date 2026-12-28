import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/utils/date_utils.dart';
import '../branding/app_branding_service.dart';

/// Cross-platform pure-Dart/Flutter service to download SKU QR codes as:
/// - High-resolution PNG image (`512×512`)
/// - Printable PDF sticker label (`.pdf`)
/// Works on Windows, macOS, Android, and iOS with zero native crash risk.
class QrDownloadService {
  QrDownloadService._();
  static final QrDownloadService instance = QrDownloadService._();

  Future<Directory> _qrExportDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'EmbroideryPro_Exports', 'QR_Codes'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _safeFileSku(String skuCode) {
    return skuCode.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_-]'), '_');
  }

  /// Generates & saves a crisp high-resolution QR Code PNG (`512×512`) on a pure
  /// white background with quiet zone so any scanner reads it effortlessly.
  Future<File> downloadQrPng(String skuCode) async {
    final code = skuCode.trim().toUpperCase();
    if (code.isEmpty) {
      throw ArgumentError('SKU code cannot be empty.');
    }

    const double size = 512;
    const double pad = 40;
    const double labelSpace = 56;
    const double totalH = size + labelSpace;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Pure white sticker background
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, size, totalH),
      Paint()..color = Colors.white,
    );

    // Draw crisp QR matrix
    final painter = QrPainter(
      data: code,
      version: QrVersions.auto,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Colors.black,
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Colors.black,
      ),
    );
    canvas.save();
    canvas.translate(pad, pad);
    painter.paint(canvas, const Size(size - pad * 2, size - pad * 2));
    canvas.restore();

    // Draw SKU label centered underneath QR
    final textPainter = TextPainter(
      text: TextSpan(
        text: code,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 28,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: size - 32);

    textPainter.paint(
      canvas,
      Offset((size - textPainter.width) / 2, size - 6),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), totalH.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    if (byteData == null) {
      throw StateError('Failed to encode QR PNG bytes.');
    }

    final dir = await _qrExportDir();
    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final file = File(p.join(dir.path, 'QR_${_safeFileSku(code)}_$ts.png'));
    return file.writeAsBytes(byteData.buffer.asUint8List());
  }

  /// Generates & saves a printable PDF QR sticker label for the SKU.
  Future<File> downloadQrPdf(String skuCode) async {
    final code = skuCode.trim().toUpperCase();
    if (code.isEmpty) {
      throw ArgumentError('SKU code cannot be empty.');
    }

    final doc = pw.Document();
    final brand = AppBrandingService.instance.currentAppName;

    doc.addPage(
      pw.Page(
        pageFormat: const PdfPageFormat(
          100 * PdfPageFormat.mm,
          115 * PdfPageFormat.mm,
          marginAll: 8 * PdfPageFormat.mm,
        ),
        build: (context) => pw.Center(
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(
                brand,
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                  color: const PdfColor.fromInt(0xFF17365D),
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: 1),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: code,
                  width: 170,
                  height: 170,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                code,
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Scan for Inward / Outward',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
              ),
            ],
          ),
        ),
      ),
    );

    final bytes = await doc.save();
    final dir = await _qrExportDir();
    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final file = File(p.join(dir.path, 'QR_${_safeFileSku(code)}_$ts.pdf'));
    return file.writeAsBytes(bytes);
  }
}

