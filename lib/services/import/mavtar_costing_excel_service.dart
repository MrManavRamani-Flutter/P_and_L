import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../../core/utils/date_utils.dart';
import '../../data/database/app_database.dart';

/// Parses `Mavtar costing design wise*.xlsx` including **embedded floating images**
/// (`xl/drawings/drawing*.xml` + `xl/media/*`) and maps each image to its exact
/// Design Costing card.
class MavtarCostingExcelService {
  MavtarCostingExcelService._();
  static final MavtarCostingExcelService instance = MavtarCostingExcelService._();

  Future<List<Map<String, dynamic>>> importFromXlsx(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    final base = await AppDatabase.instance.getAppStorageDir();
    final photoDir = Directory(p.join(base.path, 'costing_photos'));
    if (!await photoDir.exists()) await photoDir.create(recursive: true);

    // 1. Extract drawing images per drawing index (1-based: drawing1 -> sheet 0, drawing2 -> sheet 1)
    // Map: drawingIndex -> List<({int row, String photoPath})>
    final drawingImages = <int, List<({int row, String photoPath})>>{};
    final archiveByName = <String, ArchiveFile>{
      for (final f in archive)
        if (f.isFile) f.name: f,
    };

    final ts = DateTime.now().millisecondsSinceEpoch;
    for (var dIdx = 1; dIdx <= 10; dIdx++) {
      final drawFile = archiveByName['xl/drawings/drawing$dIdx.xml'];
      final relsFile = archiveByName['xl/drawings/_rels/drawing$dIdx.xml.rels'];
      if (drawFile == null || relsFile == null) continue;

      final relMap = <String, String>{};
      final relXml = XmlDocument.parse(utf8.decode(relsFile.content as List<int>, allowMalformed: true));
      for (final rel in relXml.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) {
          // Target is typically "../media/image7.jpg"
          final normalized = target.startsWith('../') ? 'xl/${target.substring(3)}' : target;
          relMap[id] = normalized;
        }
      }

      final drawXml = XmlDocument.parse(utf8.decode(drawFile.content as List<int>, allowMalformed: true));
      final anchors = <({int row, String photoPath})>[];
      for (final node in drawXml.rootElement.children.whereType<XmlElement>()) {
        final fromEl = node.findElements('xdr:from').firstOrNull ??
            node.findAllElements('from').firstOrNull;
        if (fromEl == null) continue;
        final rowEl = fromEl.findElements('xdr:row').firstOrNull ??
            fromEl.findAllElements('row').firstOrNull;
        final rowIdx = int.tryParse(rowEl?.innerText.trim() ?? '');
        if (rowIdx == null) continue;

        String? embedId;
        for (final blip in node.descendants.whereType<XmlElement>()) {
          if (blip.name.local == 'blip') {
            for (final attr in blip.attributes) {
              if (attr.name.local == 'embed') {
                embedId = attr.value;
                break;
              }
            }
          }
          if (embedId != null) break;
        }
        if (embedId == null) continue;

        final mediaPath = relMap[embedId];
        if (mediaPath == null) continue;
        final mediaFile = archiveByName[mediaPath];
        if (mediaFile == null) continue;

        final savedName = '${ts}_d${dIdx}_r${rowIdx}_${p.basename(mediaPath)}';
        final outFile = File(p.join(photoDir.path, savedName));
        await outFile.writeAsBytes(mediaFile.content as List<int>, flush: true);
        anchors.add((row: rowIdx, photoPath: outFile.path));
      }
      drawingImages[dIdx - 1] = anchors;
    }

    // 2. Decode cell values via package:excel
    final workbook = xl.Excel.decodeBytes(bytes);
    final results = <Map<String, dynamic>>[];
    final today = AppDateUtils.toIsoDate(DateTime.now());
    final seenNames = <String, int>{};

    var sheetIdx = 0;
    for (final entry in workbook.tables.entries) {
      final rows = entry.value.rows;
      final sheetAnchors = drawingImages[sheetIdx] ?? const [];
      sheetIdx++;

      String cell(int r, int c) {
        if (r < 0 || r >= rows.length) return '';
        final row = rows[r];
        if (c < 0 || c >= row.length) return '';
        return row[c]?.value?.toString().trim() ?? '';
      }

      double numCell(int r, int c) {
        final s = cell(r, c).replaceAll(',', '').trim();
        if (s.isEmpty || s == '-') return 0;
        return double.tryParse(s) ?? 0;
      }

      String? findNearestPhoto(int targetRow) {
        String? bestPath;
        int bestDist = 999;
        for (final a in sheetAnchors) {
          final dist = (a.row - targetRow).abs();
          if (dist <= 4 && dist < bestDist) {
            bestDist = dist;
            bestPath = a.photoPath;
          }
        }
        return bestPath;
      }

      for (var r = 1; r < rows.length; r++) {
        // Every design block has "Avg." in col F (5) and "Rate" in col G (6)
        if (!cell(r, 5).toLowerCase().contains('avg') || !cell(r, 6).toLowerCase().contains('rate')) {
          continue;
        }
        var designRaw = cell(r - 1, 4);
        var panno = '56';
        if (designRaw.toLowerCase().startsWith('panno') || designRaw.isEmpty) {
          panno = designRaw.replaceAll(RegExp(r'[^0-9]'), '');
          if (panno.isEmpty) panno = '56';
          designRaw = cell(r - 2, 4);
        } else {
          final eCell = cell(r, 4);
          if (eCell.toLowerCase().startsWith('panno')) {
            final pNum = eCell.replaceAll(RegExp(r'[^0-9]'), '');
            if (pNum.isNotEmpty) panno = pNum;
          }
        }
        if (designRaw.isEmpty ||
            designRaw.toLowerCase() == 'buying' ||
            designRaw.toLowerCase() == 'selling') {
          continue;
        }

        final count = (seenNames[designRaw] ?? 0) + 1;
        seenNames[designRaw] = count;
        final designName = count > 1 ? '$designRaw (#$count)' : designRaw;

        final photoPath = findNearestPhoto(r - 1) ?? findNearestPhoto(r - 2);

        // Read metadata in cols O (14) & P (15) near rows r-1..r+10
        String wsp = '700', topFab = '', botFab = '', dupFab = '', topLen = '', botLen = '', dupLen = '';
        for (var mr = r - 1; mr <= r + 10 && mr < rows.length; mr++) {
          final k = cell(mr, 14).toLowerCase();
          final v = cell(mr, 15);
          if (k.contains('wsp') && v.isNotEmpty) wsp = v;
          if (k.contains('top fabric') && v.isNotEmpty) topFab = v;
          if (k.contains('bottom fabric') && v.isNotEmpty) botFab = v;
          if (k.contains('dup') && k.contains('fabric') && v.isNotEmpty) dupFab = v;
          if (k.contains('top length') && v.isNotEmpty) topLen = v;
          if (k.contains('bottom length') && v.isNotEmpty) botLen = v;
          if (k.contains('dup') && k.contains('length') && v.isNotEmpty) dupLen = v;
        }

        final hasSelling = cell(r, 10).toLowerCase().contains('avg');
        final itemRows = <Map<String, String>>[];
        double buyTot = 0;
        double sellTot = 0;
        final colors = <String>[];

        for (var ir = r + 1; ir <= r + 14 && ir < rows.length; ir++) {
          final lbl = cell(ir, 4);
          final lblLower = lbl.toLowerCase();
          if (lblLower == 'color') {
            for (final cIdx in [5, 6, 7]) {
              final cVal = cell(ir, cIdx);
              if (cVal.isNotEmpty) colors.add(cVal);
            }
            if (ir + 1 < rows.length && cell(ir + 1, 4).isEmpty) {
              for (final cIdx in [5, 6, 7]) {
                final cVal = cell(ir + 1, cIdx);
                if (cVal.isNotEmpty) colors.add(cVal);
              }
            }
            break;
          }
          if (lbl.isEmpty) break;

          final bA = numCell(ir, 5);
          final bR = numCell(ir, 6);
          final sA = hasSelling ? numCell(ir, 10) : bA;
          final sR = hasSelling ? numCell(ir, 11) : bR;
          buyTot += bA * bR;
          sellTot += sA * sR;
          itemRows.add({
            'label': lbl,
            'bAvg': bA.toString(),
            'bRate': bR.toString(),
            'sAvg': sA.toString(),
            'sRate': sR.toString(),
          });
        }

        if (itemRows.isNotEmpty) {
          results.add({
            'design': designName,
            'date': today,
            'photoPath': photoPath,
            'panno': panno,
            'wsp': wsp,
            'topFab': topFab,
            'botFab': botFab,
            'dupFab': dupFab,
            'topLen': topLen,
            'botLen': botLen,
            'dupLen': dupLen,
            'colors': colors.join(', '),
            'buyingTotal': buyTot,
            'sellingTotal': sellTot,
            'rows': itemRows,
          });
        }
      }
    }

    return results;
  }
}
