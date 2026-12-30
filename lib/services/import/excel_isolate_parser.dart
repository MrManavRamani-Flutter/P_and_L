import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';

import '../../core/utils/date_utils.dart';

class ParsedSkuRow {
  final String skuCode;
  final int openingStock;
  final int fabricLeadDays;
  final int workLeadDays;
  final int silaiLeadDays;
  final double price2025;
  final double price2026;

  const ParsedSkuRow({
    required this.skuCode,
    required this.openingStock,
    required this.fabricLeadDays,
    required this.workLeadDays,
    required this.silaiLeadDays,
    required this.price2025,
    required this.price2026,
  });
}

class ParsedMovementRow {
  final String date;
  final String skuCode;
  final String type;
  final int qty;
  final String notes;

  const ParsedMovementRow({
    required this.date,
    required this.skuCode,
    required this.type,
    required this.qty,
    required this.notes,
  });
}

class ParsedPortalSaleRow {
  final String date;
  final String skuCode;
  final String channel;
  final int qty;

  const ParsedPortalSaleRow({
    required this.date,
    required this.skuCode,
    required this.channel,
    required this.qty,
  });
}

class ParsedSilaiLotRow {
  final int lotNo;
  final int qty;
  final String date;

  const ParsedSilaiLotRow({
    required this.lotNo,
    required this.qty,
    required this.date,
  });
}

class ParsedSilaiRow {
  final String proDate;
  final String givenDate;
  final String proNo;
  final String partyName;
  final String priority;
  final int timelineDays;
  final String skuCode;
  final int qty;
  final int repairingQty;
  final String notes;
  final List<ParsedSilaiLotRow> lots;

  const ParsedSilaiRow({
    required this.proDate,
    required this.givenDate,
    required this.proNo,
    required this.partyName,
    required this.priority,
    required this.timelineDays,
    required this.skuCode,
    required this.qty,
    required this.repairingQty,
    required this.notes,
    required this.lots,
  });
}

class ParsedEmbRow {
  final String issueDate;
  final String challanNo;
  final String poNo;
  final String skuCode;
  final String colour;
  final String part;
  final int issueQty;
  final int receivedQty;
  final String remark;

  const ParsedEmbRow({
    required this.issueDate,
    required this.challanNo,
    required this.poNo,
    required this.skuCode,
    required this.colour,
    required this.part,
    required this.issueQty,
    required this.receivedQty,
    required this.remark,
  });
}

class ParsedCheckingPressRow {
  final String stage;
  final String challanNo;
  final String partyName;
  final String skuCode;
  final int totalQty;
  final int receivedQty;

  const ParsedCheckingPressRow({
    required this.stage,
    required this.challanNo,
    required this.partyName,
    required this.skuCode,
    required this.totalQty,
    required this.receivedQty,
  });
}

class ParsedWorkbookPayload {
  final List<ParsedSkuRow> skus;
  final List<ParsedMovementRow> movements;
  final List<ParsedPortalSaleRow> portalSales;
  final List<ParsedSilaiRow> silaiPrograms;
  final List<ParsedEmbRow> embPrograms;
  final List<ParsedCheckingPressRow> checkingPress;
  final int skippedEmptyOrFormula;

  const ParsedWorkbookPayload({
    required this.skus,
    required this.movements,
    required this.portalSales,
    required this.silaiPrograms,
    required this.embPrograms,
    required this.checkingPress,
    required this.skippedEmptyOrFormula,
  });

  int get totalValidRecords =>
      skus.length +
      movements.length +
      portalSales.length +
      silaiPrograms.length +
      embPrograms.length +
      checkingPress.length;
}

/// Runs `.xlsx` decoding & cell extraction completely off the main UI isolate,
/// streaming real `(stage, done, total)` updates without EVER freezing the app.
Future<ParsedWorkbookPayload> parseExcelInBackground(
  String filePath, {
  void Function(String stage, int done, int total)? onProgress,
}) async {
  final receivePort = ReceivePort();
  final isolate = await Isolate.spawn(
    _isolateEntry,
    (sendPort: receivePort.sendPort, filePath: filePath),
  );

  try {
    await for (final msg in receivePort) {
      if (msg is ({String stage, int done, int total})) {
        onProgress?.call(msg.stage, msg.done, msg.total);
      } else if (msg is ParsedWorkbookPayload) {
        return msg;
      } else if (msg is ({Object error})) {
        throw StateError('${msg.error}');
      }
    }
    throw StateError('Background Excel parser closed unexpectedly.');
  } finally {
    receivePort.close();
    isolate.kill(priority: Isolate.immediate);
  }
}

void _isolateEntry(({SendPort sendPort, String filePath}) args) {
  final send = args.sendPort;
  try {
    send.send((stage: 'Reading workbook file...', done: 0, total: 100));
    final bytes = File(args.filePath).readAsBytesSync();

    send.send((stage: 'Decoding Excel sheets (background)...', done: 10, total: 100));
    final excel = _safeDecodeExcel(bytes);

    final tables = excel.tables;
    final sheetCount = tables.length.clamp(1, 999);
    send.send((stage: 'Scanning $sheetCount sheets...', done: 25, total: 100));

    // 1. Detect sheet month/year from INVENTORY DATA
    var sheetYear = DateTime.now().year;
    var sheetMonth = DateTime.now().month;
    const monthMap = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    for (final entry in tables.entries) {
      if (entry.key.toLowerCase().contains('inventory')) {
        for (final row in entry.value.rows.take(4)) {
          for (final c in row) {
            final txt = (c?.value?.toString() ?? '').toLowerCase();
            final m = RegExp(r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s\-_,]+(\d{4})').firstMatch(txt);
            if (m != null) {
              sheetMonth = monthMap[m.group(1)!] ?? sheetMonth;
              sheetYear = int.tryParse(m.group(2)!) ?? sheetYear;
            }
          }
        }
      }
    }

    // 2. Pre-read Diwali 2025 & 2026 prices from `sku name`
    final price25Map = <String, double>{};
    final price26Map = <String, double>{};
    for (final entry in tables.entries) {
      if (entry.key.trim().toLowerCase().contains('sku name')) {
        final pRows = entry.value.rows;
        if (pRows.length <= 1) continue;
        final hIdx = _findHeaderRow(pRows, 'sku');
        final h = pRows[hIdx].map((c) => (c?.value?.toString() ?? '').trim().toLowerCase()).toList();
        final iSku = h.indexWhere((x) => x.contains('sku'));
        final i25 = h.indexWhere((x) => x.contains('2025'));
        final i26 = h.indexWhere((x) => x.contains('2026'));
        if (iSku < 0) continue;
        for (var r = hIdx + 1; r < pRows.length; r++) {
          final sku = _cellStr(pRows[r], iSku).toUpperCase();
          if (sku.isEmpty) continue;
          if (i25 >= 0) price25Map[sku] = _cellDouble(pRows[r], i25);
          if (i26 >= 0) price26Map[sku] = _cellDouble(pRows[r], i26);
        }
      }
    }

    final skus = <ParsedSkuRow>[];
    final movements = <ParsedMovementRow>[];
    final portalSales = <ParsedPortalSaleRow>[];
    final silaiPrograms = <ParsedSilaiRow>[];
    final embPrograms = <ParsedEmbRow>[];
    final checkingPress = <ParsedCheckingPressRow>[];
    var skipped = 0;

    var sheetIdx = 0;
    for (final entry in tables.entries) {
      sheetIdx++;
      final pct = 25 + ((sheetIdx / sheetCount) * 70).round();
      send.send((stage: 'Parsing ${entry.key}...', done: pct, total: 100));

      final name = entry.key.trim().toLowerCase();
      final rows = entry.value.rows;
      if (rows.length <= 1) continue;

      final headerIdx = _findHeaderRow(rows, 'sku');
      if (headerIdx + 1 >= rows.length) continue;
      final headers = rows[headerIdx]
          .map((c) => (c?.value?.toString() ?? '').trim().toLowerCase())
          .toList();

      int colOf(List<String> keys) {
        for (final k in keys) {
          final idx = headers.indexWhere((h) => h.contains(k));
          if (idx >= 0) return idx;
        }
        return -1;
      }

      if (name.contains('inventory')) {
        final iSku = colOf(['sku']);
        final iOpen = colOf(['opening']);
        final iFab = colOf(['fabric']);
        final iWork = colOf(['work']);
        final iSilai = colOf(['silai lead']);
        final iP25 = colOf(['2025']);
        final iP26 = colOf(['2026']);
        if (iSku < 0) continue;

        var emptyStreak = 0;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final row = rows[r];
          final sku = _cellStr(row, iSku).toUpperCase();
          if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') {
            emptyStreak++;
            if (emptyStreak > 60) break;
            skipped++;
            continue;
          }
          emptyStreak = 0;
          skus.add(ParsedSkuRow(
            skuCode: sku,
            openingStock: _cellInt(row, iOpen),
            fabricLeadDays: _cellInt(row, iFab, fallback: 10),
            workLeadDays: _cellInt(row, iWork, fallback: 10),
            silaiLeadDays: _cellInt(row, iSilai, fallback: 10),
            price2025: iP25 >= 0 ? _cellDouble(row, iP25) : (price25Map[sku] ?? 0),
            price2026: iP26 >= 0 ? _cellDouble(row, iP26) : (price26Map[sku] ?? 0),
          ));
        }
      } else if (name.contains('fresh inward') || name.contains('return inward')) {
        final isFresh = name.contains('fresh');
        final type = isFresh ? 'fresh_inward' : 'return_inward';
        final iDate = colOf(['date']);
        final iSku = colOf(['sku']);
        final iQty = colOf(['quantity', 'qty']);
        final iNote = colOf(['note', 'remark']);

        final dayCols = <({int col, int day})>[];
        for (var c = 0; c < headers.length; c++) {
          final numVal = double.tryParse(headers[c]);
          if (numVal != null && numVal >= 1 && numVal <= 31 && numVal == numVal.roundToDouble()) {
            dayCols.add((col: c, day: numVal.toInt()));
          }
        }

        if (iSku >= 0 && dayCols.length >= 10) {
          var emptyStreak = 0;
          for (var r = headerIdx + 1; r < rows.length; r++) {
            final sku = _cellStr(rows[r], iSku).toUpperCase();
            if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') {
              emptyStreak++;
              if (emptyStreak > 60) break;
              continue;
            }
            emptyStreak = 0;
            for (final dc in dayCols) {
              final qty = _cellInt(rows[r], dc.col);
              if (qty <= 0) continue;
              final dt =
                  '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-${dc.day.toString().padLeft(2, "0")}';
              movements.add(ParsedMovementRow(
                date: dt,
                skuCode: sku,
                type: type,
                qty: qty,
                notes: 'Excel Matrix Import',
              ));
            }
          }
          continue;
        }

        if (iSku < 0 || iQty < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final qty = _cellInt(rows[r], iQty);
          if (sku.isEmpty || qty <= 0) {
            skipped++;
            continue;
          }
          movements.add(ParsedMovementRow(
            date: _normDate(_cellStr(rows[r], iDate)),
            skuCode: sku,
            type: type,
            qty: qty,
            notes: _cellStr(rows[r], iNote),
          ));
        }
      } else if (name.contains('outward') || name.contains('portal sale')) {
        final iDate = colOf(['date']);
        final iSku = colOf(['sku']);
        final iCh = colOf(['channel']);
        final iQty = colOf(['quantity', 'qty']);

        if (iSku >= 0 && iQty < 0 && headerIdx >= 1 && headers.length > iSku + 5) {
          final dateRow = rows[0];
          var dayBlockIndex = 0;
          String activeDate =
              '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-01';
          final chCols = <({int col, String date, String channel})>[];
          for (var c = iSku + 1; c < headers.length; c++) {
            final cellVal = c < dateRow.length ? dateRow[c]?.value : null;
            bool parsedDateHere = false;
            if (cellVal is DateCellValue) {
              activeDate =
                  '${cellVal.year.toString().padLeft(4, "0")}-${cellVal.month.toString().padLeft(2, "0")}-${cellVal.day.toString().padLeft(2, "0")}';
              parsedDateHere = true;
            } else if (cellVal is DateTimeCellValue) {
              activeDate =
                  '${cellVal.year.toString().padLeft(4, "0")}-${cellVal.month.toString().padLeft(2, "0")}-${cellVal.day.toString().padLeft(2, "0")}';
              parsedDateHere = true;
            } else if (cellVal is IntCellValue || cellVal is DoubleCellValue) {
              final serial = cellVal is IntCellValue
                  ? cellVal.value
                  : (cellVal as DoubleCellValue).value.round();
              if (serial >= 40000 && serial <= 65000) {
                activeDate = AppDateUtils.toIsoDate(DateTime(1899, 12, 30).add(Duration(days: serial)));
                parsedDateHere = true;
              }
            } else {
              final rawDate = _cellStr(dateRow, c);
              if (rawDate.isNotEmpty) {
                final serial = int.tryParse(rawDate);
                if (serial != null && serial >= 40000 && serial <= 65000) {
                  activeDate = AppDateUtils.toIsoDate(DateTime(1899, 12, 30).add(Duration(days: serial)));
                  parsedDateHere = true;
                } else {
                  final parsed = DateTime.tryParse(rawDate);
                  if (parsed != null) {
                    activeDate = AppDateUtils.toIsoDate(parsed);
                    parsedDateHere = true;
                  } else {
                    final mIso = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(rawDate);
                    if (mIso != null) {
                      activeDate = mIso.group(1)!;
                      parsedDateHere = true;
                    }
                  }
                }
              }
            }
            final chName = _cellStr(rows[headerIdx], c).trim();
            if (chName.isEmpty) continue;
            if (chName.toLowerCase().contains('total')) {
              dayBlockIndex++;
              final nextDay = dayBlockIndex + 1;
              if (nextDay <= 31 && !parsedDateHere) {
                activeDate =
                    '${sheetYear.toString().padLeft(4, "0")}-${sheetMonth.toString().padLeft(2, "0")}-${nextDay.toString().padLeft(2, "0")}';
              }
              continue;
            }
            chCols.add((col: c, date: activeDate, channel: chName));
          }

          var emptyStreak = 0;
          for (var r = headerIdx + 1; r < rows.length; r++) {
            final row = rows[r];
            final sku = _cellStr(row, iSku).toUpperCase();
            if (sku.isEmpty || sku == 'TOTAL' || sku == 'N') {
              emptyStreak++;
              if (emptyStreak > 60) break;
              continue;
            }
            emptyStreak = 0;
            for (final cc in chCols) {
              final qty = _cellInt(row, cc.col);
              if (qty <= 0) continue;
              portalSales.add(ParsedPortalSaleRow(
                date: cc.date,
                skuCode: sku,
                channel: cc.channel,
                qty: qty,
              ));
            }
          }
          continue;
        }

        if (iSku < 0 || iQty < 0) continue;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final sku = _cellStr(rows[r], iSku).toUpperCase();
          final qty = _cellInt(rows[r], iQty);
          if (sku.isEmpty || qty <= 0) {
            skipped++;
            continue;
          }
          portalSales.add(ParsedPortalSaleRow(
            date: _normDate(_cellStr(rows[r], iDate)),
            skuCode: sku,
            channel: _cellStr(rows[r], iCh).isEmpty ? 'Offline' : _cellStr(rows[r], iCh),
            qty: qty,
          ));
        }
      } else if (name.contains('silai')) {
        final iProDate = colOf(['pro date']);
        final iGivenDate = colOf(['given date', 'given to party']);
        final iProNo = colOf(['pro no']);
        final iParty = colOf(['party']);
        final iPrio = colOf(['priority']);
        final iTime = colOf(['timeline']);
        final lastSku = headers.lastIndexWhere((h) => h == 'sku');
        final iSku = lastSku >= 0 ? lastSku : colOf(['sku']);
        final iQty = colOf(['given qty', 'qty']);
        final iRecv = colOf(['total received', 'received']);
        final iLastLotDate = colOf(['last lot date']);
        final iRep = colOf(['repair']);
        final iNotes = colOf(['note', 'remark']);
        if (iSku < 0 || iQty < 0) continue;

        final lotCols = <({int lotNo, int qtyCol, int dateCol})>[];
        for (var c = 0; c < headers.length; c++) {
          final m = RegExp(r'^lot\s*(\d+)$').firstMatch(headers[c]);
          if (m != null) {
            final lNo = int.tryParse(m.group(1)!) ?? (lotCols.length + 1);
            final dCol = (c + 1 < headers.length && headers[c + 1].contains('date')) ? c + 1 : -1;
            lotCols.add((lotNo: lNo, qtyCol: c, dateCol: dCol));
          }
        }

        var emptyStreak = 0;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final row = rows[r];
          final sku = _cellStr(row, iSku).toUpperCase();
          final qty = _cellInt(row, iQty);
          if (sku.isEmpty) {
            emptyStreak++;
            if (emptyStreak > 60) break;
            skipped++;
            continue;
          }
          emptyStreak = 0;
          if (qty <= 0) {
            skipped++;
            continue;
          }
          final proD = _normDate(_cellStr(row, iProDate));
          final lots = <ParsedSilaiLotRow>[];
          if (lotCols.isNotEmpty) {
            for (final lc in lotCols) {
              final lQty = _cellInt(row, lc.qtyCol);
              if (lQty <= 0) continue;
              final rawDate = lc.dateCol >= 0 ? _cellStr(row, lc.dateCol) : '';
              lots.add(ParsedSilaiLotRow(
                lotNo: lc.lotNo,
                qty: lQty,
                date: rawDate.isNotEmpty ? _normDate(rawDate) : proD,
              ));
            }
          }
          if (lots.isEmpty && iRecv >= 0) {
            final recvQty = _cellInt(row, iRecv);
            if (recvQty > 0) {
              final lDate = iLastLotDate >= 0 && _cellStr(row, iLastLotDate).isNotEmpty
                  ? _normDate(_cellStr(row, iLastLotDate))
                  : proD;
              lots.add(ParsedSilaiLotRow(lotNo: 1, qty: recvQty, date: lDate));
            }
          }
          silaiPrograms.add(ParsedSilaiRow(
            proDate: proD,
            givenDate: iGivenDate >= 0 ? _normDate(_cellStr(row, iGivenDate)) : proD,
            proNo: _cellStr(row, iProNo).isEmpty ? 'IMP' : _cellStr(row, iProNo),
            partyName: _cellStr(row, iParty).isEmpty ? 'Party' : _cellStr(row, iParty),
            priority: _cellStr(row, iPrio).isEmpty ? 'Medium' : _cellStr(row, iPrio),
            timelineDays: _cellInt(row, iTime, fallback: 7),
            skuCode: sku,
            qty: qty,
            repairingQty: _cellInt(row, iRep),
            notes: _cellStr(row, iNotes),
            lots: lots,
          ));
        }
      } else if (name.contains('emb')) {
        final iDate = colOf(['issue date', 'date']);
        final iCh = colOf(['challan', 'c.h', 'ch no']);
        final iPo = colOf(['po', 'p.o']);
        final iCol = colOf(['colour', 'color']);
        final blankSku = (iDate >= 0 && iDate + 1 < headers.length && headers[iDate + 1].isEmpty)
            ? iDate + 1
            : (iCol > 0 && headers[iCol - 1].isEmpty ? iCol - 1 : -1);
        final iSku = blankSku >= 0 ? blankSku : colOf(['sku']);
        final iPart = colOf(['part']);
        final iIssue = colOf(['issue piece', 'issue qty']);
        final iRecv = colOf(['received', 'recived']);
        final iRem = colOf(['remark', 'note']);
        if (iSku < 0 || iIssue < 0) continue;

        var emptyStreak = 0;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final row = rows[r];
          final sku = _cellStr(row, iSku).toUpperCase();
          final iss = _cellInt(row, iIssue);
          if (sku.isEmpty) {
            emptyStreak++;
            if (emptyStreak > 60) break;
            skipped++;
            continue;
          }
          emptyStreak = 0;
          if (iss <= 0) {
            skipped++;
            continue;
          }
          embPrograms.add(ParsedEmbRow(
            issueDate: _normDate(_cellStr(row, iDate)),
            challanNo: _cellStr(row, iCh).isEmpty ? 'CH-IMP' : _cellStr(row, iCh),
            poNo: _cellStr(row, iPo),
            skuCode: sku,
            colour: _cellStr(row, iCol),
            part: _cellStr(row, iPart).isEmpty ? 'SUIT' : _cellStr(row, iPart),
            issueQty: iss,
            receivedQty: _cellInt(row, iRecv),
            remark: _cellStr(row, iRem),
          ));
        }
      } else if (name == 'checking' || name == 'in press') {
        final stage = name == 'checking' ? 'CHECKING' : 'PRESS';
        final iSku = colOf(['sku']);
        final iParty = colOf(['given to party', 'party']);
        final iCh = colOf(['challan', 'c.h']);
        final iTot = colOf(['total pis', 'total pcs', 'total']);
        final iPend = colOf(['pending']);
        if (iSku < 0 || iTot < 0) continue;

        final lotCols = <int>[];
        for (var c = 0; c < headers.length; c++) {
          if (RegExp(r'^lot\s*\d+$').hasMatch(headers[c])) lotCols.add(c);
        }

        var emptyStreak = 0;
        for (var r = headerIdx + 1; r < rows.length; r++) {
          final row = rows[r];
          final sku = _cellStr(row, iSku).toUpperCase();
          final tot = _cellInt(row, iTot);
          if (sku.isEmpty) {
            emptyStreak++;
            if (emptyStreak > 60) break;
            continue;
          }
          emptyStreak = 0;
          if (tot <= 0) continue;
          var recv = 0;
          if (lotCols.isNotEmpty) {
            for (final lc in lotCols) {
              recv += _cellInt(row, lc);
            }
          } else if (iPend >= 0) {
            final pend = _cellInt(row, iPend);
            recv = tot > pend ? (tot - pend) : 0;
          }
          checkingPress.add(ParsedCheckingPressRow(
            stage: stage,
            challanNo: iCh >= 0 && _cellStr(row, iCh).isNotEmpty ? _cellStr(row, iCh) : 'CH',
            partyName: iParty >= 0 && _cellStr(row, iParty).isNotEmpty ? _cellStr(row, iParty) : 'Party',
            skuCode: sku,
            totalQty: tot,
            receivedQty: recv,
          ));
        }
      }
    }

    send.send((stage: 'Parsed ${skus.length} SKUs & ${portalSales.length} sales!', done: 100, total: 100));
    send.send(ParsedWorkbookPayload(
      skus: skus,
      movements: movements,
      portalSales: portalSales,
      silaiPrograms: silaiPrograms,
      embPrograms: embPrograms,
      checkingPress: checkingPress,
      skippedEmptyOrFormula: skipped,
    ));
  } catch (e) {
    send.send((error: e));
  }
}

Excel _safeDecodeExcel(List<int> bytes) {
  try {
    return Excel.decodeBytes(bytes);
  } catch (_) {
    final decoded = ZipDecoder().decodeBytes(bytes);
    final repaired = Archive();
    for (final file in decoded) {
      if (!file.isFile) {
        repaired.addFile(file);
        continue;
      }
      var content = file.content as List<int>;
      if (file.name == 'xl/_rels/workbook.xml.rels') {
        final txt = utf8.decode(content, allowMalformed: true).replaceAll('Target="/xl/', 'Target="');
        content = utf8.encode(txt);
      } else if (file.name.startsWith('xl/worksheets/sheet') && file.name.endsWith('.xml')) {
        var txt = utf8.decode(content, allowMalformed: true);
        txt = txt.replaceAll(RegExp(r'<is\s*/>'), '<is><t></t></is>');
        txt = txt.replaceAll('<is></is>', '<is><t></t></is>');
        txt = txt.replaceAllMapped(
          RegExp(r'<c([^>]*)t="inlineStr"([^>]*)/\s*>'),
          (m) => '<c${m.group(1)}t="inlineStr"${m.group(2)}><is><t></t></is></c>',
        );
        content = utf8.encode(txt);
      }
      repaired.addFile(ArchiveFile(file.name, content.length, content));
    }
    final fixedBytes = ZipEncoder().encode(repaired);
    if (fixedBytes == null) rethrow;
    return Excel.decodeBytes(fixedBytes);
  }
}

String _cellStr(List<Data?> row, int idx) {
  if (idx < 0 || idx >= row.length) return '';
  return row[idx]?.value?.toString().trim() ?? '';
}

int _cellInt(List<Data?> row, int idx, {int fallback = 0}) {
  final v = _cellDouble(row, idx, fallback: double.nan);
  return v.isNaN ? fallback : v.round();
}

double _cellDouble(List<Data?> row, int idx, {double fallback = 0}) {
  final s = _cellStr(row, idx).replaceAll(',', '');
  final direct = double.tryParse(s);
  if (direct != null) return direct;
  if (s.startsWith('=')) {
    final expr = s.substring(1).replaceAll(' ', '');
    final m = RegExp(r'^(\d+(?:\.\d+)?)([+\-*/])(\d+(?:\.\d+)?)$').firstMatch(expr);
    if (m != null) {
      final a = double.tryParse(m.group(1)!) ?? 0;
      final op = m.group(2)!;
      final b = double.tryParse(m.group(3)!) ?? 0;
      return switch (op) {
        '+' => a + b,
        '-' => a - b,
        '*' => a * b,
        '/' => b != 0 ? a / b : fallback,
        _ => fallback,
      };
    }
  }
  return fallback;
}

String _normDate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(trimmed)) {
    var iso = trimmed.substring(0, 10);
    if (iso.startsWith('0226-')) iso = '2026-${iso.substring(5)}';
    return iso;
  }
  final dmy = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(trimmed);
  if (dmy != null) {
    final d = int.tryParse(dmy.group(1)!) ?? 1;
    final m = int.tryParse(dmy.group(2)!) ?? 1;
    var y = int.tryParse(dmy.group(3)!) ?? DateTime.now().year;
    if (y == 226) y = 2026;
    return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
  }
  final dt = DateTime.tryParse(trimmed);
  if (dt != null) return AppDateUtils.toIsoDate(dt);
  return AppDateUtils.toIsoDate(DateTime.now());
}

int _findHeaderRow(List<List<Data?>> rows, String requiredKeyword) {
  final limit = rows.length < 5 ? rows.length : 5;
  for (var i = 0; i < limit; i++) {
    final hasKey = rows[i].any(
      (c) => (c?.value?.toString() ?? '').trim().toLowerCase().contains(requiredKeyword),
    );
    if (hasKey) return i;
  }
  return 0;
}
