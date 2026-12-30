import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/date_utils.dart';
import '../branding/app_branding_service.dart';

/// Branded A4 **GST Tax Invoice PDF Generator** with CGST+SGST / IGST split
/// and Indian Rupees Amount-in-Words.
class PdfInvoiceService {
  PdfInvoiceService._();
  static final PdfInvoiceService instance = PdfInvoiceService._();

  Future<String?> generateAndSaveInvoice({
    required String invoiceNo,
    required String invoiceDate,
    required String buyerName,
    String buyerGstin = '',
    String sellerGstin = '',
    required String itemDescription,
    String hsnCode = '6204',
    required int qty,
    required double unitRate,
    required double gstPercent,
    bool isInterstateIgst = false,
  }) async {
    final safeNo = invoiceNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final fileName = 'GST_Invoice_${safeNo}_${AppDateUtils.toIsoDate(DateTime.now())}.pdf';
    final loc = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF Document', extensions: ['pdf']),
      ],
    );
    if (loc == null) return null;

    final bytes = await _buildBytes(
      invoiceNo: invoiceNo,
      invoiceDate: invoiceDate,
      buyerName: buyerName,
      buyerGstin: buyerGstin,
      sellerGstin: sellerGstin,
      itemDescription: itemDescription,
      hsnCode: hsnCode,
      qty: qty,
      unitRate: unitRate,
      gstPercent: gstPercent,
      isInterstateIgst: isInterstateIgst,
    );
    final xfile = XFile.fromData(bytes, name: fileName, mimeType: 'application/pdf');
    await xfile.saveTo(loc.path);
    return fileName;
  }

  Future<Uint8List> _buildBytes({
    required String invoiceNo,
    required String invoiceDate,
    required String buyerName,
    required String buyerGstin,
    required String sellerGstin,
    required String itemDescription,
    required String hsnCode,
    required int qty,
    required double unitRate,
    required double gstPercent,
    required bool isInterstateIgst,
  }) async {
    final doc = pw.Document();
    final company = AppBrandingService.instance.currentAppName;
    final logoPath = AppBrandingService.instance.currentLogoPath;
    pw.MemoryImage? logoImg;
    if (logoPath != null && await File(logoPath).exists()) {
      logoImg = pw.MemoryImage(await File(logoPath).readAsBytes());
    }

    final taxable = qty * unitRate;
    final gstTotal = taxable * (gstPercent / 100.0);
    final halfGst = gstTotal / 2.0;
    final grandTotal = taxable + gstTotal;
    final roundedGrand = grandTotal.round();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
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
                  pw.Row(
                    children: [
                      if (logoImg != null) ...[
                        pw.ClipRRect(
                          horizontalRadius: 4,
                          verticalRadius: 4,
                          child: pw.Image(logoImg, width: 38, height: 38),
                        ),
                        pw.SizedBox(width: 10),
                      ],
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            company,
                            style: pw.TextStyle(color: PdfColors.white, fontSize: 17, fontWeight: pw.FontWeight.bold),
                          ),
                          if (sellerGstin.trim().isNotEmpty)
                            pw.Text('GSTIN: $sellerGstin', style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 10)),
                        ],
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'TAX INVOICE',
                        style: pw.TextStyle(color: PdfColors.white, fontSize: 15, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text('No: $invoiceNo  |  Date: $invoiceDate',
                          style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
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
                  pw.Text('Bill To: $buyerName', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
                  if (buyerGstin.trim().isNotEmpty)
                    pw.Text('Buyer GSTIN: $buyerGstin', style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#E2E8F0')),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
              cellStyle: const pw.TextStyle(fontSize: 10),
              headers: const ['#', 'Description', 'HSN', 'Qty', 'Rate (Rs)', 'Taxable (Rs)'],
              data: [
                [
                  '1',
                  itemDescription,
                  hsnCode,
                  '$qty pcs',
                  unitRate.toStringAsFixed(2),
                  taxable.toStringAsFixed(2),
                ],
              ],
            ),
            pw.SizedBox(height: 14),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 260,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  children: [
                    _sumRow('Taxable Value', 'Rs ${taxable.toStringAsFixed(2)}'),
                    if (isInterstateIgst)
                      _sumRow('IGST (${gstPercent.toStringAsFixed(1)}%)', 'Rs ${gstTotal.toStringAsFixed(2)}')
                    else ...[
                      _sumRow('CGST (${(gstPercent / 2).toStringAsFixed(1)}%)', 'Rs ${halfGst.toStringAsFixed(2)}'),
                      _sumRow('SGST (${(gstPercent / 2).toStringAsFixed(1)}%)', 'Rs ${halfGst.toStringAsFixed(2)}'),
                    ],
                    pw.Divider(),
                    _sumRow('Grand Total', 'Rs ${grandTotal.toStringAsFixed(2)}', bold: true),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              'Amount in Words: Rupees ${_toIndianWords(roundedGrand)} Only',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5),
            ),
            pw.Spacer(),
            pw.Divider(color: PdfColors.grey400),
            pw.SizedBox(height: 18),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Receiver Signature', style: const pw.TextStyle(fontSize: 10)),
                pw.Text('For $company (Authorized Signatory)', style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  pw.Widget _sumRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: bold ? 11 : 10,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [pw.Text(label, style: style), pw.Text(value, style: style)],
      ),
    );
  }

  static String _toIndianWords(int n) {
    if (n <= 0) return 'Zero';
    const ones = [
      '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
      'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
      'Seventeen', 'Eighteen', 'Nineteen',
    ];
    const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

    String twoDigits(int v) {
      if (v < 20) return ones[v];
      return '${tens[v ~/ 10]}${v % 10 > 0 ? " ${ones[v % 10]}" : ""}';
    }

    String threeDigits(int v) {
      if (v < 100) return twoDigits(v);
      return '${ones[v ~/ 100]} Hundred${v % 100 > 0 ? " ${twoDigits(v % 100)}" : ""}';
    }

    final parts = <String>[];
    final crore = n ~/ 10000000;
    n %= 10000000;
    final lakh = n ~/ 100000;
    n %= 100000;
    final thousand = n ~/ 1000;
    n %= 1000;

    if (crore > 0) parts.add('${twoDigits(crore)} Crore');
    if (lakh > 0) parts.add('${twoDigits(lakh)} Lakh');
    if (thousand > 0) parts.add('${twoDigits(thousand)} Thousand');
    if (n > 0) parts.add(threeDigits(n));
    return parts.join(' ');
  }
}

