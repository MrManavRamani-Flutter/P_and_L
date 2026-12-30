import 'dart:io';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../production/production_manager_service.dart';

/// Generates all 17 Production Manager PDF Challans & Reports matching
/// `P_and_L/doc/*.pdf` (`Fabric-Report`, `Production-N`, `JobWork Challans`,
/// `Challan Final Reports`, `JobWork-Program-N`, `Final-Report-Program-N`,
/// `At-Warehouse-Report`, `Short-and-Fabric-Pending`, `Fabric-Return-Challan`,
/// and `Fabric-Return-Report`).
class PdfProductionReportsService {
  PdfProductionReportsService._();
  static final PdfProductionReportsService instance = PdfProductionReportsService._();

  final _svc = ProductionManagerService.instance;

  String _today() {
    final d = DateTime.now();
    return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
  }
  String _n(num v) => v == v.roundToDouble() ? '${v.toInt()}' : _svc.n2(v).toString();

  List<Map<String, dynamic>> _list(Map<String, dynamic> state, String key) {
    final raw = (state[key] as List?) ?? const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  Map<String, dynamic>? _findFabric(Map<String, dynamic> state, dynamic id) {
    if (id == null || '$id'.isEmpty) return null;
    final target = '$id';
    for (final f in _list(state, 'fabrics')) {
      if ('${f['id']}' == target) return f;
    }
    return null;
  }

  Map<String, dynamic>? _findPlan(Map<String, dynamic> state, dynamic planNo) {
    if (planNo == null) return null;
    final target = '$planNo';
    for (final p in _list(state, 'plans')) {
      if ('${p['no']}' == target) return p;
    }
    return null;
  }

  Future<String?> savePdfBytes(Uint8List bytes, String suggestedName) async {
    final loc = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF Document', extensions: ['pdf']),
      ],
    );
    if (loc == null) return null;
    await File(loc.path).writeAsBytes(bytes, flush: true);
    return loc.path;
  }

  pw.Widget _header(String title, {String? subtitle}) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'OM MAVTAR',
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.indigo900),
            ),
            pw.Text('Generated ${_today()}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          pw.SizedBox(height: 2),
          pw.Text(subtitle, style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700)),
        ],
        pw.Divider(color: PdfColors.grey400),
      ],
    );
  }

  pw.Widget _table(List<String> headers, List<List<String>> rows) {
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.indigo900),
      cellStyle: const pw.TextStyle(fontSize: 8),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
      oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
    );
  }

  pw.Widget _signFooter() {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 28),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            children: [
              pw.Container(width: 140, height: 0.8, color: PdfColors.grey700),
              pw.SizedBox(height: 4),
              pw.Text('Receiver Sign & Stamp', style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
          pw.Column(
            children: [
              pw.Container(width: 140, height: 0.8, color: PdfColors.grey700),
              pw.SizedBox(height: 4),
              pw.Text('Authorised Sign & Stamp (OM MAVTAR)', style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
        ],
      ),
    );
  }

  // 1. Fabric-Report.pdf
  Future<Uint8List> buildFabricReportPdf(Map<String, dynamic> state) async {
    final doc = pw.Document();
    final fabrics = _list(state, 'fabrics');
    final plans = _list(state, 'plans');
    final usage = _svc.computeAllFabricUsage(state);

    double totM = 0, totUsed = 0, totDam = 0, totRepl = 0, totAvail = 0;
    final fabRows = <List<String>>[];
    for (final f in fabrics) {
      final id = '${f['id']}';
      final t = _svc.fabricTotalMeters(f);
      final u = usage[id]?.used ?? 0;
      final d = usage[id]?.damaged ?? 0;
      final r = (f['repl'] as num?)?.toDouble() ?? 0;
      final av = _svc.n2(t - u - d + r);
      totM += t;
      totUsed += u;
      totDam += d;
      totRepl += r;
      totAvail += av;
      final tps = ((f['tps'] as List?) ?? const []).map((x) => '$x').join(', ');
      fabRows.add([
        '${f['name'] ?? ''}',
        '${f['party'] ?? ''}',
        '${f['date'] ?? ''}',
        '${_svc.daysSince(f['date'] as String?)}',
        '${f['rate'] ?? 0}',
        _n(t),
        _n(u),
        _n(d),
        _n(r),
        _n(av),
        tps,
      ]);
    }
    fabRows.add(['Total', '', '', '', '', _n(totM), _n(totUsed), _n(totDam), _n(totRepl), _n(totAvail), '']);

    // Design-wise usage
    final designRows = <List<String>>[];
    for (final p in plans) {
      final mainFab = '${_findFabric(state, p['fab'])?['name'] ?? ''}';
      final dupFab = '${_findFabric(state, p['dfab'])?['name'] ?? ''}';
      final inFab = '${_findFabric(state, p['ifab'])?['name'] ?? ''}';
      final outfitAvg = ((p['f'] as num?)?.toDouble() ?? 0) +
          ((p['b'] as num?)?.toDouble() ?? 0) +
          ((p['s'] as num?)?.toDouble() ?? 0) +
          ((p['bt'] as num?)?.toDouble() ?? 0);
      final dupAvg = (p['d'] as num?)?.toDouble() ?? 0;
      final inrAvg = (p['inr'] as num?)?.toDouble() ?? 0;
      for (final d in ((p['designs'] as List?) ?? const []).whereType<Map>()) {
        final pcs = (d['pcs'] as num?)?.toDouble() ?? 0;
        if (mainFab.isNotEmpty && outfitAvg > 0) {
          designRows.add([mainFab, '#${p['no']}', '${d['no'] ?? ''}', _n(pcs), 'Outfit', _n(pcs * outfitAvg)]);
        }
        if (dupFab.isNotEmpty && dupAvg > 0) {
          designRows.add([dupFab, '#${p['no']}', '${d['no'] ?? ''}', _n(pcs), 'Dupatta', _n(pcs * dupAvg)]);
        }
        if (inFab.isNotEmpty && inrAvg > 0) {
          designRows.add([inFab, '#${p['no']}', '${d['no'] ?? ''}', _n(pcs), 'Inner', _n(pcs * inrAvg)]);
        }
      }
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          _header('OM MAVTAR Fabric Report', subtitle: 'Fabric purchase & available stock + Design-wise usage'),
          _table(
            ['Fabric', 'Party', 'Purchase', 'Days', 'Rate', 'Total m', 'Used m', 'Damaged m', 'Repl m', 'Avail m', 'TPs'],
            fabRows,
          ),
          if (designRows.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text('Design-wise fabric usage', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            _table(['Fabric', 'Plan', 'Design no.', 'Pcs', 'Used for', 'Meters'], designRows),
          ],
        ],
      ),
    );
    return doc.save();
  }

  // 2. Production-N.pdf
  Future<Uint8List> buildProductionPlanPdf(Map<String, dynamic> state, Map<String, dynamic> p) async {
    final doc = pw.Document();
    final mainFab = '${_findFabric(state, p['fab'])?['name'] ?? '—'}';
    final dupFab = '${_findFabric(state, p['dfab'])?['name'] ?? '—'}';
    final inFab = '${_findFabric(state, p['ifab'])?['name'] ?? '—'}';
    final f = (p['f'] as num?)?.toDouble() ?? 0;
    final b = (p['b'] as num?)?.toDouble() ?? 0;
    final s = (p['s'] as num?)?.toDouble() ?? 0;
    final bt = (p['bt'] as num?)?.toDouble() ?? 0;
    final d = (p['d'] as num?)?.toDouble() ?? 0;
    final inr = (p['inr'] as num?)?.toDouble() ?? 0;
    final outfitAvg = _svc.n2(f + b + s + bt);

    double totPcs = 0, totF = 0, totB = 0, totS = 0, totBt = 0, totD = 0, totInr = 0;
    final rows = <List<String>>[];
    for (final des in ((p['designs'] as List?) ?? const []).whereType<Map>()) {
      final pcs = (des['pcs'] as num?)?.toDouble() ?? 0;
      totPcs += pcs;
      totF += pcs * f;
      totB += pcs * b;
      totS += pcs * s;
      totBt += pcs * bt;
      totD += pcs * d;
      totInr += pcs * inr;
      rows.add([
        '${des['no'] ?? ''}',
        _n(pcs),
        _n(pcs * f),
        _n(pcs * b),
        _n(pcs * s),
        _n(pcs * bt),
        _n(pcs * d),
        _n(pcs * inr),
      ]);
    }
    rows.add(['Total', _n(totPcs), _n(totF), _n(totB), _n(totS), _n(totBt), _n(totD), _n(totInr)]);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('PRODUCTION PLANNING · NO. ${p['no']}', subtitle: 'Date: ${p['date'] ?? ''}'),
            _table(
              ['Field', 'Value', 'Field', 'Value'],
              [
                ['Fabric', mainFab, 'Dupatta Fabric', dupFab],
                ['Inner Fabric', inFab, 'Embroidery Party', '${p['ep'] ?? '—'}'],
                ['Stitching Party', '${p['sp'] ?? '—'}', '1 PC Avg (Outfit)', '${_n(outfitAvg)} m'],
                ['Front / Back / Sleeve', '${_n(f)} / ${_n(b)} / ${_n(s)}', 'Bottom / Dupatta / Inner', '${_n(bt)} / ${_n(d)} / ${_n(inr)}'],
              ],
            ),
            pw.SizedBox(height: 14),
            _table(['Design no.', 'Pcs', 'Front m', 'Back m', 'Sleeve m', 'Bottom m', 'Dupatta m', 'Inner m'], rows),
            pw.SizedBox(height: 12),
            pw.Text('TOTAL OUTFIT METER: ${_n(totF + totB + totS + totBt)} m   |   DUPATTA TOTAL METER: ${_n(totD)} m',
                style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 3. Job Work Challan (Embroidery / Dyeing / Stitching / Press)
  Future<Uint8List> buildJobWorkChallanPdf(Map<String, dynamic> state, Map<String, dynamic> j) async {
    final doc = pw.Document();
    final stage = '${j['stage'] ?? 'Job Work'}';
    final stageLower = stage.trim().toLowerCase();
    final p = _findPlan(state, j['plan']);
    final mainFab = '${_findFabric(state, p?['fab'])?['name'] ?? '—'}';
    final dupFab = '${_findFabric(state, p?['dfab'])?['name'] ?? '—'}';
    final inFab = '${_findFabric(state, p?['ifab'])?['name'] ?? '—'}';
    final items = ((j['items'] as List?) ?? (p?['designs'] as List?) ?? const []).whereType<Map>().toList();

    final rows = <List<String>>[];
    final part = '${j['part'] ?? ''}';
    final fabName = part.toLowerCase() == 'dupatta' ? dupFab : mainFab;
    for (final it in items) {
      if (stageLower == 'stitching' || stageLower == 'silai' || stageLower == 'press') {
        rows.add(['${it['no'] ?? ''}', _n((it['pcs'] as num?) ?? 0)]);
      } else {
        rows.add(['${it['no'] ?? ''}', fabName, _n((it['pcs'] as num?) ?? 0), '']);
      }
    }
    if (stageLower == 'stitching' || stageLower == 'silai' || stageLower == 'press') {
      rows.add(['Total Pcs', _n((j['pcs'] as num?) ?? 0)]);
    } else {
      rows.add(['Total', '', _n((j['pcs'] as num?) ?? 0), _n((j['m'] as num?) ?? 0)]);
    }

    final isStitch = stageLower == 'stitching' || stageLower == 'silai';
    final fAvg = (p?['f'] as num?)?.toDouble() ?? 0;
    final bAvg = (p?['b'] as num?)?.toDouble() ?? 0;
    final sAvg = (p?['s'] as num?)?.toDouble() ?? 0;
    final btAvg = (p?['bt'] as num?)?.toDouble() ?? 0;
    final dAvg = (p?['d'] as num?)?.toDouble() ?? 0;
    final inrAvg = (p?['inr'] as num?)?.toDouble() ?? 0;
    final wAvg = (p?['w'] as num?)?.toDouble() ?? 0;
    final pcsTotal = (j['pcs'] as num?)?.toDouble() ?? 0;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('${stage.toUpperCase()} JOB WORK CHALLAN',
                subtitle: 'Challan No: ${j['ch'] ?? ''}  |  Date: ${j['date'] ?? ''}  |  Program No: ${j['plan'] ?? ''}'),
            _table(
              ['Detail', 'Value', 'Detail', 'Value'],
              [
                ['To (Party)', '${j['vendor'] ?? j['party'] ?? ''}', 'Process', stage],
                ['Part / SKU', part, 'Main / Dup Fabric', '$mainFab / $dupFab'],
              ],
            ),
            pw.SizedBox(height: 12),
            if (isStitch || stageLower == 'press')
              _table(['Design No. (size)', 'Pcs'], rows)
            else
              _table(['Design No.', 'Fabric / Item', 'Pcs', 'Meters'], rows),
            if (isStitch && p != null) ...[
              pw.SizedBox(height: 10),
              pw.Text('AVG (1 pc) - Part Wise & Fabric Totals', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 4),
              _table(
                ['Front', 'Back', 'Sleeve', 'Bottom', 'Inner', 'Work', 'Dupatta'],
                [['${_n(fAvg)} m', '${_n(bAvg)} m', '${_n(sAvg)} m', '${_n(btAvg)} m', '${_n(inrAvg)} m', '${_n(wAvg)} m', '${_n(dAvg)} m']],
              ),
              pw.SizedBox(height: 6),
              _table(
                ['Total Plain Fabric', 'Dupatta Total', 'Inner Fabric ($inFab)'],
                [['${_n((j['m'] as num?) ?? 0)} m', '${_n(pcsTotal * dAvg)} m', '${_n((j['im'] as num?) ?? 0)} m']],
              ),
            ],
            if ('${j['note'] ?? ''}'.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text('DESCRIPTION / TIPS: ${j['note']}', style: const pw.TextStyle(fontSize: 9.5)),
            ],
            _signFooter(),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 4. Challan Final Report
  Future<Uint8List> buildChallanFinalReportPdf(Map<String, dynamic> state, Map<String, dynamic> j) async {
    final doc = pw.Document();
    final given = (j['pcs'] as num?)?.toDouble() ?? 0;
    final recd = _svc.jobReceivedPcs(j);
    final short = _svc.jobShortPcs(j);
    final pend = _svc.jobPendingPcs(j);
    final mGiven = (j['m'] as num?)?.toDouble() ?? 0;
    final mRet = (j['fr'] as num?)?.toDouble() ?? 0;
    final mUsed = given > 0 ? _svc.n2((recd / given) * mGiven) : 0;
    final mWithParty = _svc.n2(mGiven - mUsed - mRet);

    final rcRows = <List<String>>[];
    for (final r in ((j['rc'] as List?) ?? (j['rec'] as List?) ?? const []).whereType<Map>()) {
      rcRows.add(['${r['d'] ?? r['date'] ?? ''}', '${j['des'] ?? '-'}', _n((r['p'] ?? r['pcs'] as num?) ?? 0)]);
    }
    if (rcRows.isEmpty) rcRows.add(['—', 'Nothing received yet', '0']);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('CHALLAN FINAL REPORT — #${j['ch'] ?? ''}', subtitle: 'Program #${j['plan'] ?? ''} • ${j['stage'] ?? ''}'),
            _table(
              ['Detail', 'Value', 'Detail', 'Value'],
              [
                ['Party', '${j['vendor'] ?? j['party'] ?? ''}', 'Process', '${j['stage'] ?? ''}'],
                ['Part / SKU', '${j['part'] ?? ''}', 'Date Given', '${j['date'] ?? ''}'],
                ['Days', '${_svc.daysSince(j['date'] as String?)}', 'Status', j['closed'] == true ? 'Done (Closed)' : (pend <= 0 ? 'Done' : 'Pending ${_n(pend)} pcs')],
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Text('Pieces', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            _table(['Given pcs', 'Received pcs', 'Short pcs', 'Pending pcs'], [[_n(given), _n(recd), _n(short), _n(pend)]]),
            pw.SizedBox(height: 10),
            pw.Text('Fabric (meters)', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            _table(
              ['Fabric given', 'Needed', 'Used (recd pcs)', 'Returned', 'With party'],
              [[_n(mGiven), _n(mGiven), _n(mUsed), _n(mRet), _n(mWithParty)]],
            ),
            pw.SizedBox(height: 10),
            pw.Text('Pieces received (date wise)', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            _table(['Date', 'Design', 'Pcs'], rcRows),
            pw.SizedBox(height: 10),
            pw.Text('Fabric received back from party: ${_n(mRet)} m', style: const pw.TextStyle(fontSize: 9.5)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 5. JobWork-Program-N.pdf & Final-Report-Program-N.pdf (7-Section Complete Report)
  Future<Uint8List> buildProgramReportPdf(Map<String, dynamic> state, Map<String, dynamic> p, {bool isFinal = false}) async {
    final doc = pw.Document();
    final pNo = '${p['no']}';
    final jobs = _list(state, 'jobs').where((j) => '${j['plan']}' == pNo).toList();
    final mainFabMap = _findFabric(state, p['fab']);
    final dupFabMap = _findFabric(state, p['dfab']);
    final inFabMap = _findFabric(state, p['ifab']);
    final mainFab = '${mainFabMap?['name'] ?? '—'}';
    final dupFab = '${dupFabMap?['name'] ?? '—'}';
    final inFab = '${inFabMap?['name'] ?? '—'}';
    final plannedPcs = _svc.planTotalPcs(p);

    final jobRows = <List<String>>[];
    double sumGiven = 0, sumRecd = 0, sumShort = 0, sumPend = 0, sumM = 0, sumRet = 0, sumWithParty = 0;
    final shortRows = <List<String>>[];
    final innerRows = <List<String>>[];
    double mainGivenM = 0, dupGivenM = 0, inGivenM = 0;
    double pressRecdPcs = 0;

    for (final j in jobs) {
      final pcs = (j['pcs'] as num?)?.toDouble() ?? 0;
      final recd = _svc.jobReceivedPcs(j);
      final short = _svc.jobShortPcs(j);
      final pend = _svc.jobPendingPcs(j);
      final m = (j['m'] as num?)?.toDouble() ?? 0;
      final fr = (j['fr'] as num?)?.toDouble() ?? 0;
      final used = pcs > 0 ? _svc.n2((recd / pcs) * m) : 0;
      final withParty = _svc.n2(m - used - fr);
      final stLower = '${j['stage'] ?? ''}'.toLowerCase();
      final partLower = '${j['part'] ?? ''}'.toLowerCase();

      if (stLower != 'press') {
        if (partLower == 'dupatta') {
          dupGivenM += max(0, m - fr);
        } else {
          mainGivenM += max(0, m - fr);
        }
      } else {
        pressRecdPcs += recd;
      }
      final im = (j['im'] as num?)?.toDouble() ?? 0;
      if (im > 0) {
        inGivenM += im;
        innerRows.add([
          '${j['vendor'] ?? j['party'] ?? ''}',
          '#${j['ch'] ?? ''}',
          '${j['date'] ?? ''}',
          inFab,
          _n(im),
          _n(im),
          _n(pcs > 0 ? _svc.n2((recd / pcs) * im) : 0),
          _n(pcs > 0 ? _svc.n2(im - ((recd / pcs) * im)) : im),
        ]);
      }

      sumGiven += pcs;
      sumRecd += recd;
      sumShort += short;
      sumPend += pend;
      sumM += m;
      sumRet += fr;
      sumWithParty += withParty;

      jobRows.add([
        '#${j['ch'] ?? ''}',
        '${j['stage'] ?? ''}',
        '${j['part'] ?? ''}',
        '${j['vendor'] ?? j['party'] ?? ''}',
        '${j['date'] ?? ''}',
        _n(pcs),
        _n(m),
        _n(recd),
        _n(short),
        _n(pend),
        pend <= 0 ? 'Done' : 'Pending',
      ]);

      if (short > 0 || withParty.abs() > 0.05) {
        shortRows.add([
          '${j['vendor'] ?? j['party'] ?? ''}',
          '#${j['ch'] ?? ''}',
          '${j['stage'] ?? ''}',
          '${j['part'] ?? ''}',
          _n(short),
          _n(withParty),
        ]);
      }
    }

    if (!isFinal) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => [
            _header(
              'Job Work Report - Program #$pNo',
              subtitle: 'Fabric: $mainFab  |  Dupatta: $dupFab  |  Planned Pcs: ${_n(plannedPcs)}',
            ),
            _table(
              ['Challan', 'Process', 'Part / SKU', 'Party', 'Given', 'Sent pcs', 'Meters', 'Received', 'Short', 'Pending', 'Status'],
              jobRows,
            ),
          ],
        ),
      );
      return doc.save();
    }

    jobRows.add(['Total', '', '', '', '', _n(sumGiven), _n(sumM), _n(sumRecd), _n(sumShort), _n(sumPend), '']);

    final fAvg = (p['f'] as num?)?.toDouble() ?? 0;
    final bAvg = (p['b'] as num?)?.toDouble() ?? 0;
    final sAvg = (p['s'] as num?)?.toDouble() ?? 0;
    final btAvg = (p['bt'] as num?)?.toDouble() ?? 0;
    final dAvg = (p['d'] as num?)?.toDouble() ?? 0;
    final inrAvg = (p['inr'] as num?)?.toDouble() ?? 0;
    final wAvg = (p['w'] as num?)?.toDouble() ?? 0;

    final inwardPcs = pressRecdPcs > 0 ? pressRecdPcs : ((p['inward'] as num?)?.toDouble() ?? 0);
    final skuRows = <List<String>>[];
    for (final des in ((p['designs'] as List?) ?? const []).whereType<Map>()) {
      final dPcs = (des['pcs'] as num?)?.toDouble() ?? 0;
      final dInw = plannedPcs > 0 ? _svc.n2((dPcs / plannedPcs) * inwardPcs) : 0;
      skuRows.add(['${des['no'] ?? ''}', _n(dPcs), _n(dInw), _n(max(0, dPcs - dInw))]);
    }
    skuRows.add(['Total', _n(plannedPcs), _n(inwardPcs), _n(max(0, plannedPcs - inwardPcs))]);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        build: (_) => [
          _header(
            'Final Report - Program #$pNo',
            subtitle: 'Fabric: $mainFab | Dupatta: $dupFab | Inner: $inFab | Planned: ${_n(plannedPcs)} | Inward: ${_n(inwardPcs)}',
          ),
          pw.Text('1. Fabric stock (meters)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          _table(
            ['Used for', 'Fabric', 'Party', 'Total m', 'Given m', 'Available m'],
            [
              if (mainFabMap != null) ['Main', mainFab, '${mainFabMap['party'] ?? ''}', _n(_svc.fabricTotalMeters(mainFabMap)), _n(mainGivenM), _n(_svc.fabricAvailableMeters(state, mainFabMap))],
              if (dupFabMap != null) ['Dupatta', dupFab, '${dupFabMap['party'] ?? ''}', _n(_svc.fabricTotalMeters(dupFabMap)), _n(dupGivenM), _n(_svc.fabricAvailableMeters(state, dupFabMap))],
              if (inFabMap != null) ['Inner', inFab, '${inFabMap['party'] ?? ''}', _n(_svc.fabricTotalMeters(inFabMap)), _n(inGivenM), _n(_svc.fabricAvailableMeters(state, inFabMap))],
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text('2. Fabric used / not used (part-wise)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          _table(
            ['Part', 'Avg (1 pc)', 'Planned m'],
            [
              ['Front', _n(fAvg), _n(plannedPcs * fAvg)],
              ['Back', _n(bAvg), _n(plannedPcs * bAvg)],
              ['Sleeve', _n(sAvg), _n(plannedPcs * sAvg)],
              ['Bottom', _n(btAvg), _n(plannedPcs * btAvg)],
              ['Work', _n(wAvg), _n(plannedPcs * wAvg)],
              ['Dupatta', _n(dAvg), _n(plannedPcs * dAvg)],
              ['Inner', _n(inrAvg), _n(plannedPcs * inrAvg)],
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text('3. Job work tracking (pieces & meters)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          _table(
            ['Challan', 'Process', 'Part / SKU', 'Party', 'Given', 'Sent pcs', 'Meters', 'Received', 'Short', 'Pending', 'Status'],
            jobRows,
          ),
          pw.SizedBox(height: 8),
          pw.Text('4. Average per received piece', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          _table(
            ['Fabric', 'Given m', 'Pcs received', 'Avg per pc m'],
            [
              ['Main fabric', _n(mainGivenM), _n(inwardPcs), inwardPcs > 0 ? _n(mainGivenM / inwardPcs) : '0'],
              ['Dupatta fabric', _n(dupGivenM), _n(inwardPcs), inwardPcs > 0 ? _n(dupGivenM / inwardPcs) : '0'],
              ['Inner fabric', _n(inGivenM), _n(inwardPcs), inwardPcs > 0 ? _n(inGivenM / inwardPcs) : '0'],
            ],
          ),
          if (innerRows.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text('5. Inner fabric given to stitching parties', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            _table(['Party', 'Challan', 'Given', 'Inner fabric', 'Given m', 'Needed m', 'Used m', 'With party m'], innerRows),
          ],
          if (shortRows.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text('6. Short pcs & fabric pending at party', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 4),
            _table(['Party', 'Challan', 'Process', 'Part / SKU', 'Short pcs', 'Fabric with party m'], shortRows),
          ],
          pw.SizedBox(height: 8),
          pw.Text('7. Inward (SKU-wise)', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          _table(['Design / SKU', 'Planned pcs', 'Inward pcs', 'Pending pcs'], skuRows),
          pw.SizedBox(height: 6),
          pw.Text('Total Fabric Returned: ${_n(sumRet)} m  |  Net With Party: ${_n(sumWithParty)} m', style: const pw.TextStyle(fontSize: 8.5)),
        ],
      ),
    );
    return doc.save();
  }

  // 6. At-Warehouse-Report.pdf
  Future<Uint8List> buildAtWarehouseReportPdf(Map<String, dynamic> state) async {
    final doc = pw.Document();
    final jobs = _list(state, 'jobs');
    final rows = <List<String>>[];
    for (final j in jobs) {
      final st = '${j['stage'] ?? ''}'.toLowerCase();
      if (st == 'embroidery' || st == 'dyeing') {
        final rec = _svc.jobReceivedPcs(j);
        if (rec > 0) {
          rows.add(['#${j['plan'] ?? ''}', '${j['stage']} received', '${j['part'] ?? '-'}', _n(rec), 'Stitching']);
        }
      }
    }
    if (rows.isEmpty) rows.add(['—', 'All clear', '—', '0', '—']);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('At Warehouse Report', subtitle: 'As on ${_today()}'),
            _table(['Program', 'Item', 'Part / Design', 'At warehouse pcs', 'Waiting for'], rows),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 7. Short-and-Fabric-Pending.pdf
  Future<Uint8List> buildShortAndFabricPendingPdf(Map<String, dynamic> state) async {
    final doc = pw.Document();
    final rows = <List<String>>[];
    for (final j in _list(state, 'jobs')) {
      final given = (j['pcs'] as num?)?.toDouble() ?? 0;
      final recd = _svc.jobReceivedPcs(j);
      final short = max(0, _svc.n2(given - recd));
      final m = (j['m'] as num?)?.toDouble() ?? 0;
      final fr = (j['fr'] as num?)?.toDouble() ?? 0;
      final withParty = given > 0 ? _svc.n2(m - ((recd / given) * m) - fr) : 0;
      if (short > 0 || withParty.abs() > 0.05) {
        rows.add([
          '#${j['ch'] ?? ''}',
          '#${j['plan'] ?? ''}',
          '${j['vendor'] ?? ''}',
          '${j['stage'] ?? ''}',
          '${j['part'] ?? ''}',
          _n(given),
          _n(recd),
          _n(short),
          _n(withParty),
        ]);
      }
    }
    if (rows.isEmpty) rows.add(['—', '—', 'All clear', '—', '—', '0', '0', '0', '0']);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('Short Pcs & Fabric Pending', subtitle: 'As on ${_today()}'),
            _table(['Challan', 'Plan', 'Party', 'Process', 'Part / SKU', 'Given', 'Received', 'Short', 'Fabric with party m'], rows),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 8. Fabric-Return-Challan-N.pdf
  Future<Uint8List> buildFabricReturnChallanPdf(Map<String, dynamic> state, Map<String, dynamic> d) async {
    final doc = pw.Document();
    final fab = _findFabric(state, d['fab']);
    final rate = double.tryParse('${fab?['rate'] ?? 0}') ?? 0;
    final meters = (d['m'] as num?)?.toDouble() ?? 0;
    final val = (d['amt'] as num?)?.toDouble() ?? _svc.n2(meters * rate);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header('FABRIC RETURN CHALLAN',
                subtitle: 'Return Challan No: ${d['cn'] ?? '—'}  |  Return Date: ${d['rd'] ?? d['date'] ?? '—'}'),
            _table(
              ['Detail', 'Value'],
              [
                ['To (Supplier)', '${fab?['party'] ?? d['party'] ?? '—'}'],
                ['Transport / LR', '${d['lr'] ?? '-'}'],
                ['Purchase Date', '${fab?['date'] ?? '-'}'],
                ['Damage Found On', '${d['d'] ?? d['date'] ?? '-'}'],
                ['Reason for Return', '${d['reason'] ?? '-'}'],
              ],
            ),
            pw.SizedBox(height: 12),
            _table(
              ['Fabric', 'TP no.', 'Meters', 'Rate', 'Value Rs'],
              [['${fab?['name'] ?? '—'}', '${d['tp'] ?? '-'}', _n(meters), _n(rate), _n(val)]],
            ),
            if ('${d['note'] ?? ''}'.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text('NOTE: ${d['note']}', style: const pw.TextStyle(fontSize: 9.5)),
            ],
            _signFooter(),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // 9. Fabric-Return-Report.pdf
  Future<Uint8List> buildFabricReturnReportPdf(Map<String, dynamic> state) async {
    final doc = pw.Document();
    final damages = _list(state, 'damages');
    double totM = 0, totAmt = 0;
    final rows = <List<String>>[];
    for (final d in damages) {
      final fab = _findFabric(state, d['fab']);
      final rate = double.tryParse('${fab?['rate'] ?? 0}') ?? 0;
      final m = (d['m'] as num?)?.toDouble() ?? 0;
      final amt = (d['amt'] as num?)?.toDouble() ?? _svc.n2(m * rate);
      totM += m;
      totAmt += amt;
      rows.add([
        '${fab?['name'] ?? '—'}',
        '${fab?['party'] ?? d['party'] ?? '—'}',
        '${d['tp'] ?? '-'}',
        _n(m),
        '${d['reason'] ?? ''}',
        '${d['d'] ?? d['date'] ?? ''}',
        '${d['rd'] ?? ''}',
        '#${d['cn'] ?? '-'}',
        _n(amt),
        '${d['st'] ?? d['status'] ?? ''}',
      ]);
    }
    rows.add(['Total', '', '', _n(totM), '', '', '', '', _n(totAmt), '']);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          _header('OM MAVTAR Damaged Fabric & Return Report'),
          _table(['Fabric', 'Party', 'TP', 'Meters', 'Reason', 'Found on', 'Returned on', 'Challan', 'Value Rs', 'Status'], rows),
        ],
      ),
    );
    return doc.save();
  }
}
