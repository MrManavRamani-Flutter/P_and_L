import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/date_utils.dart';

/// Represents a single worksheet inside an exported Excel (.xlsx) workbook
/// with optional reference-style Row 1 totals, per-column header colors, and
/// conditional cell background/text colors.
class ExcelSheetData {
  final String sheetName;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String>? totalRow; // Optional Row 1 summary bar (matches Google Sheet!)
  final List<String>? headerBgHexes; // Optional per-column header hex (e.g. '#38761D')
  final List<String>? headerFgHexes; // Optional per-column header text hex
  final List<List<String?>>? cellBgHexes; // Optional per-cell fill hex
  final List<List<String?>>? cellFgHexes; // Optional per-cell text hex

  const ExcelSheetData({
    required this.sheetName,
    required this.headers,
    required this.rows,
    this.totalRow,
    this.headerBgHexes,
    this.headerFgHexes,
    this.cellBgHexes,
    this.cellFgHexes,
  });
}

/// Cross-platform pure-Dart export service for styled Excel (.xlsx), CSV, and PDF.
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

  /// Opens native Save As dialog on macOS & Windows so user can save directly
  /// to Desktop / Downloads / any folder. Returns `null` if cancelled.
  Future<File?> _pickSaveFile(String suggestedName, String extension, String label) async {
    if (Platform.isMacOS || Platform.isWindows) {
      final location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: [
          XTypeGroup(label: label, extensions: [extension]),
        ],
      );
      if (location == null) return null;
      var path = location.path;
      if (!path.toLowerCase().endsWith('.$extension')) {
        path = '$path.$extension';
      }
      return File(path);
    }
    final dir = await _exportDir();
    return File(p.join(dir.path, suggestedName));
  }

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
    return file.writeAsString(buildCsvContent(headers: headers, rows: rows));
  }

  Future<File> exportExcel({
    required String baseName,
    required String sheetName,
    required List<String> headers,
    required List<List<String>> rows,
  }) async {
    final f = await exportMultiSheetExcel(
      baseName: baseName,
      useSaveDialog: false,
      sheets: [ExcelSheetData(sheetName: sheetName, headers: headers, rows: rows)],
    );
    return f!;
  }

  /// Exports one OR multiple reference-styled sheets into a single `.xlsx`
  /// workbook matching `OM MAVTAR STOCK-NOVEMBER-2026.xlsx`:
  /// - Optional Row 1 grand total bar
  /// - Per-column color-coded header row
  /// - Conditional Red/Amber/Green cell formatting
  /// - Typed numbers so Excel/Numbers formulas & filters work cleanly
  /// - Auto-fit column widths (zero clipped text!)
  Future<File?> exportMultiSheetExcel({
    required String baseName,
    required List<ExcelSheetData> sheets,
    bool useSaveDialog = true,
  }) async {
    if (sheets.isEmpty) {
      throw ArgumentError('At least one sheet is required for Excel export.');
    }

    final ts = AppDateUtils.toFileTimestamp(DateTime.now());
    final suggestedName = '${baseName}_$ts.xlsx';
    final targetFile = useSaveDialog
        ? await _pickSaveFile(suggestedName, 'xlsx', 'Excel Workbook')
        : File(p.join((await _exportDir()).path, suggestedName));
    if (targetFile == null) return null;

    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    final thinBorder = Border(
      borderStyle: BorderStyle.Thin,
      borderColorHex: ExcelColor.fromHexString('#CBD5E1'),
    );

    String safeSheetName(String raw) {
      final cleaned = raw.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
      return cleaned.length > 31 ? cleaned.substring(0, 31) : cleaned;
    }

    CellValue toCellValue(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return TextCellValue('');
      final asInt = int.tryParse(trimmed);
      if (asInt != null && trimmed == asInt.toString()) {
        return IntCellValue(asInt);
      }
      final asDouble = double.tryParse(trimmed);
      if (asDouble != null && !trimmed.contains('-') && !trimmed.contains('/')) {
        return DoubleCellValue(asDouble);
      }
      return TextCellValue(raw);
    }

    for (var i = 0; i < sheets.length; i++) {
      final spec = sheets[i];
      final targetName = safeSheetName(spec.sheetName);
      if (i == 0 && defaultSheet != null && defaultSheet != targetName) {
        excel.rename(defaultSheet, targetName);
      }
      final sheet = excel[targetName];
      var rowCursor = 0;

      // Optional Row 1 Grand Total Summary Bar (matches Google Sheet Row 1!)
      if (spec.totalRow != null) {
        for (var c = 0; c < spec.totalRow!.length; c++) {
          final cell = sheet.cell(
            CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowCursor),
          );
          cell.value = toCellValue(spec.totalRow![c]);
          final bgHex = (c >= 1 && c <= 5)
              ? '#D5A6BD'
              : (c >= 10 && c <= 19)
                  ? '#B6D7A8'
                  : '#EFEFEF';
          cell.cellStyle = CellStyle(
            bold: true,
            backgroundColorHex: ExcelColor.fromHexString(bgHex),
            fontColorHex: ExcelColor.fromHexString('#000000'),
            horizontalAlign: c == 0 ? HorizontalAlign.Left : HorizontalAlign.Right,
            verticalAlign: VerticalAlign.Center,
            leftBorder: thinBorder,
            rightBorder: thinBorder,
            topBorder: thinBorder,
            bottomBorder: thinBorder,
          );
        }
        rowCursor++;
      }

      // Header row (reference color-coded columns or classic Navy)
      for (var c = 0; c < spec.headers.length; c++) {
        final bgHex = (spec.headerBgHexes != null && c < spec.headerBgHexes!.length)
            ? spec.headerBgHexes![c]
            : '#17365D';
        final fgHex = (spec.headerFgHexes != null && c < spec.headerFgHexes!.length)
            ? spec.headerFgHexes![c]
            : '#FFFFFF';
        final cell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowCursor),
        );
        cell.value = TextCellValue(spec.headers[c]);
        cell.cellStyle = CellStyle(
          bold: true,
          backgroundColorHex: ExcelColor.fromHexString(bgHex),
          fontColorHex: ExcelColor.fromHexString(fgHex),
          horizontalAlign: HorizontalAlign.Center,
          verticalAlign: VerticalAlign.Center,
          textWrapping: TextWrapping.WrapText,
          leftBorder: thinBorder,
          rightBorder: thinBorder,
          topBorder: thinBorder,
          bottomBorder: thinBorder,
        );
      }
      rowCursor++;

      // Data rows with optional conditional Red/Amber/Green formatting
      for (var r = 0; r < spec.rows.length; r++) {
        final row = spec.rows[r];
        for (var c = 0; c < row.length; c++) {
          final cell = sheet.cell(
            CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowCursor + r),
          );
          cell.value = toCellValue(row[c]);

          final bgHex = (spec.cellBgHexes != null &&
                  r < spec.cellBgHexes!.length &&
                  c < spec.cellBgHexes![r].length)
              ? spec.cellBgHexes![r][c]
              : null;
          final fgHex = (spec.cellFgHexes != null &&
                  r < spec.cellFgHexes!.length &&
                  c < spec.cellFgHexes![r].length)
              ? spec.cellFgHexes![r][c]
              : null;

          cell.cellStyle = CellStyle(
            bold: bgHex == '#FF0000' || c == 0,
            backgroundColorHex: bgHex != null
                ? ExcelColor.fromHexString(bgHex)
                : (r.isOdd ? ExcelColor.fromHexString('#F8FAFC') : ExcelColor.fromHexString('#FFFFFF')),
            fontColorHex: ExcelColor.fromHexString(fgHex ?? '#0F172A'),
            leftBorder: thinBorder,
            rightBorder: thinBorder,
            topBorder: thinBorder,
            bottomBorder: thinBorder,
          );
        }
      }

      // Auto-fit column widths so headers/values never clip in Excel or Numbers.
      for (var c = 0; c < spec.headers.length; c++) {
        var maxLen = spec.headers[c].length;
        for (var r = 0; r < spec.rows.length && r < 200; r++) {
          if (c < spec.rows[r].length && spec.rows[r][c].length > maxLen) {
            maxLen = spec.rows[r][c].length;
          }
        }
        sheet.setColumnWidth(c, (maxLen + 4).clamp(11, 32).toDouble());
      }
    }

    final bytes = excel.encode();
    if (bytes == null) {
      throw StateError('Failed to encode multi-sheet Excel (.xlsx) workbook.');
    }
    return targetFile.writeAsBytes(bytes);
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
