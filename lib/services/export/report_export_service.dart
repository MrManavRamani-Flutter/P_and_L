import 'dart:io';

import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/date_utils.dart';

/// Cross-platform pure-Dart export service for Excel (.xlsx), CSV (.csv),
/// and PDF (.pdf) reports. Works on Windows, macOS, Android, and iOS.
class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  Future<Directory> _exportDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'EmbroideryPro_Exports'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Generates RFC-4180 safe CSV string for live preview & file saving.
  String buildCsvContent({
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    String escapeCell(String value) {
      final needsQuote =
          value.contains(',') || value.contains('"') || value.contains('\n');
      final escaped = value.replaceAll('"', '""');
      return needsQuote ? '"$escaped"' : escaped;
    }

    final buffer = StringBuffer();
    buffer.writeln(headers.map(escapeCell).join(','));
    for (final row in rows) {
      buffer.writeln(row.map(escapeCell).join(','));
    }
    return buffer.toString();
  }

  Future<File> exportCsv({
    required String baseName,
    required List<String> headers,
    required List<List<String>> rows,
  }) async {
    final dir = await _exportDir();
    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final file = File(p.join(dir.path, '${baseName}_$ts.csv'));
    final content = buildCsvContent(headers: headers, rows: rows);
    return file.writeAsString(content);
  }

  Future<File> exportExcel({
    required String baseName,
    required String sheetName,
    required List<String> headers,
    required List<List<String>> rows,
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    final targetSheet = sheetName.length > 31 ? sheetName.substring(0, 31) : sheetName;
    if (defaultSheet != null && defaultSheet != targetSheet) {
      excel.rename(defaultSheet, targetSheet);
    }
    final sheet = excel[targetSheet];

    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());
    for (final row in rows) {
      sheet.appendRow(row.map((c) => TextCellValue(c)).toList());
    }

    final bytes = excel.encode();
    if (bytes == null) {
      throw StateError('Failed to encode Excel (.xlsx) workbook.');
    }
    final dir = await _exportDir();
    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final file = File(p.join(dir.path, '${baseName}_$ts.xlsx'));
    return file.writeAsBytes(bytes);
  }

  Future<File> exportPdf({
    required String baseName,
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 18,
              fontWeight: pw.FontWeight.bold,
              color: const PdfColor.fromInt(0xFF17365D),
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            subtitle,
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF17365D),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            oddRowDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFF4F7FA),
            ),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    final dir = await _exportDir();
    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final file = File(p.join(dir.path, '${baseName}_$ts.pdf'));
    return file.writeAsBytes(bytes);
  }
}
