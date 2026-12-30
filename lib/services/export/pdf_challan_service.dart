import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/date_utils.dart';
import '../../ui/widgets/app_export_preview_dialog.dart';
import '../branding/app_branding_service.dart';

class ChallanPdfItem {
  final String sku;
  final String detail;
  final int givenQty;
  final int receivedQty;
  final int pendingQty;

  const ChallanPdfItem({
    required this.sku,
    required this.detail,
    required this.givenQty,
    this.receivedQty = 0,
    required this.pendingQty,
  });
}

/// Branded 1-Click PDF Challan / Slip Generator for Silai, EMB, Checking,
/// Press, and Production Job Work across Windows, macOS, Android & iOS.
class PdfChallanService {
  PdfChallanService._();
  static final PdfChallanService instance = PdfChallanService._();

  Future<String?> generateAndSaveChallan({
    required String stageTitle, // e.g. 'SILAI PROGRAM CHALLAN', 'EMB JOB-WORK CHALLAN'
    required String challanNo,
    required String partyName,
    required String issueDate,
    required List<ChallanPdfItem> items,
    String notes = '',
    BuildContext? context,
  }) async {
    Set<String> enabled = {'sku', 'detail', 'given', 'received', 'pending'};
    String effectiveCompany = 'OM MAVTAR';
    String effectiveTitle = stageTitle;
    if (context != null) {
      final chosen = await AppExportPreviewDialog.show(
        context,
        title: '$stageTitle — #$challanNo',
        exportButtonLabel: 'Save PDF',
        fields: const [
          ExportFieldOption(key: 'sku', label: 'SKU / Design'),
          ExportFieldOption(key: 'detail', label: 'Process / Detail'),
          ExportFieldOption(key: 'given', label: 'Given'),
          ExportFieldOption(key: 'received', label: 'Received'),
          ExportFieldOption(key: 'pending', label: 'Pending'),
        ],
        buildPreview: (cols) {
          final headers = <String>[
            if (cols.contains('sku')) 'SKU / Design',
            if (cols.contains('detail')) 'Detail',
            if (cols.contains('given')) 'Given',
            if (cols.contains('received')) 'Received',
            if (cols.contains('pending')) 'Pending',
          ];
          final rows = items
              .map((it) => <String>[
                    if (cols.contains('sku')) it.sku,
                    if (cols.contains('detail')) it.detail,
                    if (cols.contains('given')) '${it.givenQty}',
                    if (cols.contains('received')) '${it.receivedQty}',
                    if (cols.contains('pending')) '${it.pendingQty}',
                  ])
              .toList();
          final totGiven = items.fold<int>(0, (s, i) => s + i.givenQty);
          final totRecd = items.fold<int>(0, (s, i) => s + i.receivedQty);
          final totPend = items.fold<int>(0, (s, i) => s + i.pendingQty);
          return ExportPreviewTableData(
            subtitle: 'Party: $partyName  •  Date: $issueDate  •  ${items.length} row(s)',
            headers: headers,
            rows: rows,
            footerSummary: 'Total — Given: $totGiven  •  Received: $totRecd  •  Pending: $totPend',
          );
        },
      );
      if (chosen == null) return null;
      enabled = chosen.enabledFields;
      effectiveCompany = chosen.companyHeader.isNotEmpty ? chosen.companyHeader : 'OM MAVTAR';
      effectiveTitle = chosen.documentTitle.isNotEmpty ? chosen.documentTitle : stageTitle;
    }

    final safeCh = challanNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final fileName = 'Challan_${safeCh}_${AppDateUtils.toIsoDate(DateTime.now())}.pdf';
    final loc = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF Document', extensions: ['pdf']),
      ],
    );
    if (loc == null) return null;

    final bytes = await buildPdfBytes(
      stageTitle: effectiveTitle,
      challanNo: challanNo,
      partyName: partyName,
      issueDate: issueDate,
      items: items,
      notes: notes,
      enabledColumns: enabled,
    );
    final xfile = XFile.fromData(bytes, name: fileName, mimeType: 'application/pdf');
    await xfile.saveTo(loc.path);
    return effectiveCompany.isEmpty ? fileName : fileName;
  }

  Future<Uint8List> buildPdfBytes({
    required String stageTitle,
    required String challanNo,
    required String partyName,
    required String issueDate,
    required List<ChallanPdfItem> items,
    String notes = '',
    Set<String> enabledColumns = const {'sku', 'detail', 'given', 'received', 'pending'},
  }) async {
    final doc = pw.Document();
    final company = AppBrandingService.instance.currentAppName;
    final totGiven = items.fold<int>(0, (s, e) => s + e.givenQty);
    final totRecv = items.fold<int>(0, (s, e) => s + e.receivedQty);
    final totPend = items.fold<int>(0, (s, e) => s + e.pendingQty);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#1B365D'),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        company,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        stageTitle,
                        style: const pw.TextStyle(
                          color: PdfColors.grey300,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Challan #: $challanNo',
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 14,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        'Date: $issueDate',
                        style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Party / Karigar: $partyName',
                    style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                  ),
                  if (notes.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 4),
                    pw.Text('Notes: $notes', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ],
              ),
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#E2E8F0')),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
              cellStyle: const pw.TextStyle(fontSize: 10),
              cellAlignment: pw.Alignment.centerLeft,
              headers: [
                '#',
                if (enabledColumns.contains('sku')) 'SKU / Design',
                if (enabledColumns.contains('detail')) 'Part / Details',
                if (enabledColumns.contains('given')) 'Given',
                if (enabledColumns.contains('received')) 'Received',
                if (enabledColumns.contains('pending')) 'Pending',
              ],
              data: [
                for (var i = 0; i < items.length; i++)
                  [
                    '${i + 1}',
                    if (enabledColumns.contains('sku')) items[i].sku,
                    if (enabledColumns.contains('detail')) items[i].detail,
                    if (enabledColumns.contains('given')) '${items[i].givenQty}',
                    if (enabledColumns.contains('received')) '${items[i].receivedQty}',
                    if (enabledColumns.contains('pending')) '${items[i].pendingQty}',
                  ],
                [
                  '',
                  if (enabledColumns.contains('sku')) 'TOTAL',
                  if (enabledColumns.contains('detail')) '${items.length} item(s)',
                  if (enabledColumns.contains('given')) '$totGiven',
                  if (enabledColumns.contains('received')) '$totRecv',
                  if (enabledColumns.contains('pending')) '$totPend',
                ],
              ],
            ),
            pw.Spacer(),
            pw.Divider(color: PdfColors.grey400),
            pw.SizedBox(height: 18),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Receiver Signature', style: const pw.TextStyle(fontSize: 10)),
                pw.Text('Authorized Signatory ($company)', style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }
}

