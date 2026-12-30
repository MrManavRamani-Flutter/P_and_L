import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/report_export_service.dart';
import '../widgets/widgets.dart';

enum ExportSheetOption {
  allWorkbook,
  inventoryData,
  freshInward,
  returnInward,
  outwardSales,
  silaiProgram,
  embProgram,
}

enum ExportDatePreset { allTime, thisMonth, last30Days, custom }

/// Excel-only Viewer & Export Screen mirroring the EXACT reference workbook
/// (`OM MAVTAR STOCK-NOVEMBER-2026.xlsx`) with full filters for:
/// - INVENTORY DATA
/// - Fresh Inward
/// - Return Inward
/// - Outward (Portal Sales — 12 channels)
/// - silai program
/// - emb
class DataPreviewScreen extends StatefulWidget {
  const DataPreviewScreen({super.key});

  @override
  State<DataPreviewScreen> createState() => _DataPreviewScreenState();
}

class _DataPreviewScreenState extends State<DataPreviewScreen> {
  final _repo = StockRepository();
  final _searchCtrl = TextEditingController();

  ExportSheetOption _selectedSheet = ExportSheetOption.allWorkbook;
  ExportDatePreset _datePreset = ExportDatePreset.allTime;
  DateTime? _customStart;
  DateTime? _customEnd;
  String _channelFilter = 'All';
  String _statusFilter = 'All';
  String _searchQuery = '';

  List<InventorySummaryRow> _inventory = [];
  List<StockMovement> _freshInwards = [];
  List<StockMovement> _returnInwards = [];
  List<PortalSale> _outwardSales = [];
  List<SilaiProgramSummary> _silai = [];
  List<EmbProgram> _emb = [];

  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  ({String? startIso, String? endIso, String label}) _activeDateRange() {
    final now = DateTime.now();
    return switch (_datePreset) {
      ExportDatePreset.allTime => (
          startIso: null,
          endIso: null,
          label: 'All Time',
        ),
      ExportDatePreset.thisMonth => () {
          final r = AppDateUtils.monthRange(now);
          return (startIso: r.startIso, endIso: r.endIso, label: r.key);
        }(),
      ExportDatePreset.last30Days => (
          startIso: AppDateUtils.toIsoDate(now.subtract(const Duration(days: 29))),
          endIso: AppDateUtils.toIsoDate(now),
          label: 'Last 30 Days',
        ),
      ExportDatePreset.custom => () {
          final s = _customStart ?? now.subtract(const Duration(days: 29));
          final e = _customEnd ?? now;
          final sIso = AppDateUtils.toIsoDate(s);
          final eIso = AppDateUtils.toIsoDate(e);
          return (startIso: sIso, endIso: eIso, label: '$sIso to $eIso');
        }(),
    };
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final range = _activeDateRange();

    final inv = await _repo.getInventoryDashboard();
    final fresh = await _repo.getMovementsForExport(
      movementType: 'fresh_inward',
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final ret = await _repo.getMovementsForExport(
      movementType: 'return_inward',
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final sales = await _repo.getSalesForExport(
      channel: _channelFilter == 'All' ? null : _channelFilter,
      startIso: range.startIso,
      endIso: range.endIso,
    );
    final silai = await _repo.getSilaiSummaries();
    final emb = await _repo.getEmbPrograms();

    if (!mounted) return;
    setState(() {
      _inventory = inv;
      _freshInwards = fresh;
      _returnInwards = ret;
      _outwardSales = sales;
      _silai = silai;
      _emb = emb;
      _loading = false;
    });
  }

  bool _matchesQuery(Iterable<String> fields) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return fields.any((f) => f.toLowerCase().contains(q));
  }

  bool _dateInRange(String isoDate) {
    final r = _activeDateRange();
    if (r.startIso == null || r.endIso == null) return true;
    return isoDate.compareTo(r.startIso!) >= 0 && isoDate.compareTo(r.endIso!) <= 0;
  }

  ExcelSheetData _buildInventorySheet() {
    final filtered = _inventory.where((r) {
      final matchesQ = _matchesQuery([r.sku.skuCode, r.sku.styleCode, r.sku.size]);
      if (!matchesQ) return false;
      return switch (_statusFilter) {
        'Out of Stock' => r.officeInventory <= 0,
        'Requirement' => r.productionRequirement > 0,
        'Silai Pending' => r.silaiPending > 0,
        'EMB Pending' => r.embPending > 0,
        _ => true,
      };
    }).toList();

    return ExcelSheetData(
      sheetName: 'INVENTORY DATA',
      totalRow: [
        'TOTAL',
        '${filtered.fold<int>(0, (s, r) => s + r.sku.openingStock)}',
        '${filtered.fold<int>(0, (s, r) => s + r.freshInward)}',
        '${filtered.fold<int>(0, (s, r) => s + r.returnInward)}',
        '${filtered.fold<int>(0, (s, r) => s + r.currentMonthOutward)}',
        '${filtered.fold<int>(0, (s, r) => s + r.officeInventory)}',
        '${filtered.fold<int>(0, (s, r) => s + r.lastMonthSale)}',
        '${filtered.fold<int>(0, (s, r) => s + r.currentMonthOutward)}',
        '${filtered.fold<int>(0, (s, r) => s + r.last30DaysSale)}',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '${filtered.fold<int>(0, (s, r) => s + r.silaiPending)}',
        '${filtered.fold<int>(0, (s, r) => s + r.totalSilaiProgram)}',
        '${filtered.fold<int>(0, (s, r) => s + r.embPending)}',
        '${filtered.fold<int>(0, (s, r) => s + r.totalEmbProgram)}',
        '',
        '',
        MoneyUtils.paiseToRupees(filtered.fold<int>(0, (s, r) => s + r.valuation2026Paise)).toStringAsFixed(2),
      ],
      headerBgHexes: const [
        '#EFEFEF', // SKU
        '#B4A7D6', // Opening Stock
        '#CFE2F3', // Fresh Inward
        '#FCE5CD', // Return Inward
        '#FCE5CD', // Outward
        '#38761D', // Office INVENTORY
        '#EFEFEF', // Last month sale
        '#EFEFEF', // CURRENT MONTH
        '#EFEFEF', // Last 30 Days Sale
        '#EFEFEF', // AVR SALE DAY
        '#D9EAD3', // Age 1
        '#FFFF00', // Lead
        '#FFFF00', // P req.
        '#FFFF00', // Fabric Lead
        '#FFFF00', // Work Lead
        '#FFFF00', // Silai Lead
        '#FFFF00', // SILAY PENDING
        '#D9EAD3', // Total Silai
        '#FFFF00', // EMB Pending
        '#D9EAD3', // Total EMB
        '#EFEFEF', // Price 2025
        '#EFEFEF', // Price 2026
        '#D9EAD3', // Valuation 2026
      ],
      headerFgHexes: const [
        '#000000', '#000000', '#000000', '#000000', '#000000',
        '#FFFFFF', // Office INVENTORY
        '#000000', '#000000', '#000000', '#000000', '#000000',
        '#000000', '#000000', '#000000', '#000000', '#000000',
        '#000000', '#000000', '#000000', '#000000', '#000000',
        '#000000', '#000000',
      ],
      cellBgHexes: filtered.map((r) {
        final bg = List<String?>.filled(23, null);
        bg[1] = '#38761D'; // Opening (deep green like sheet)
        bg[2] = '#CFE2F3'; // Fresh Inward
        bg[3] = '#FCE5CD'; // Return Inward
        bg[4] = '#FCE5CD'; // Outward
        bg[5] = r.officeInventory <= 0 ? '#FF0000' : '#38761D'; // Office Inventory conditional
        bg[10] = (r.stockAgeDays != null && r.stockAgeDays! >= 90) ? '#6AA84F' : '#D9EAD3';
        bg[12] = r.productionRequirement > 0 ? '#FF0000' : (r.productionRequirement.round() == 0 ? '#FFF2CC' : '#D9EAD3');
        bg[13] = '#FFFF99';
        bg[14] = '#FFFF99';
        bg[15] = '#FFFF99';
        if (r.silaiPending > 0) bg[16] = '#FFF2CC';
        if (r.embPending > 0) bg[18] = '#FFF2CC';
        return bg;
      }).toList(),
      cellFgHexes: filtered.map((r) {
        final fg = List<String?>.filled(23, '#0F172A');
        fg[1] = '#FFFFFF';
        fg[5] = '#FFFFFF';
        if (r.productionRequirement > 0) fg[12] = '#FFFFFF';
        return fg;
      }).toList(),
      headers: const [
        'SKU',
        'OPENING STOCK',
        'Fresh Inward',
        'Return Inward',
        'OUTWARD',
        'Office INVENTORY',
        'Last month sale',
        'CURRENT MONTH',
        'Last 30 Days Sale',
        'AVR SALE DAY',
        'Age 1',
        'Lead',
        'P req.',
        'Fabric lead time',
        'Work lead time',
        'Silai lead time',
        'SILAY PENDING',
        'TOTAL SILAI PROGRAM',
        'EMB Pending',
        'TOTAL EMB PROGRAM',
        'Price 2025',
        'Price 2026',
        'Valuation 2026',
      ],
      rows: filtered
          .map((r) => [
                r.sku.skuCode,
                '${r.sku.openingStock}',
                '${r.freshInward}',
                '${r.returnInward}',
                '${r.currentMonthOutward}',
                '${r.officeInventory}',
                '${r.lastMonthSale}',
                '${r.currentMonthOutward}',
                '${r.last30DaysSale}',
                r.avgSalePerDay.toStringAsFixed(2),
                r.stockAgeDays?.toString() ?? '',
                '${r.leadDays}',
                r.productionRequirement.toStringAsFixed(2),
                '${r.sku.fabricLeadDays}',
                '${r.sku.workLeadDays}',
                '${r.sku.silaiLeadDays}',
                '${r.silaiPending}',
                '${r.totalSilaiProgram}',
                '${r.embPending}',
                '${r.totalEmbProgram}',
                MoneyUtils.paiseToRupees(r.sku.price2025Paise).toStringAsFixed(2),
                MoneyUtils.paiseToRupees(r.sku.price2026Paise).toStringAsFixed(2),
                MoneyUtils.paiseToRupees(r.valuation2026Paise).toStringAsFixed(2),
              ])
          .toList(),
    );
  }

  ExcelSheetData _buildMovementSheet({
    required String sheetName,
    required List<StockMovement> items,
  }) {
    final filtered = items
        .where((m) => _matchesQuery([m.movementDate, m.skuCode, m.notes ?? '']))
        .toList();
    return ExcelSheetData(
      sheetName: sheetName,
      headers: const ['Date', 'SKU', 'Quantity', 'Notes'],
      rows: filtered
          .map((m) => [
                m.movementDate,
                m.skuCode,
                '${m.qty}',
                m.notes ?? '',
              ])
          .toList(),
    );
  }

  ExcelSheetData _buildOutwardSheet() {
    final filtered = _outwardSales
        .where((s) => _matchesQuery([s.saleDate, s.skuCode, s.channel]))
        .toList();
    return ExcelSheetData(
      sheetName: 'DAILY PORTAL SALES',
      headers: const ['Sale Date', 'SKU', 'Sales Channel', 'Quantity'],
      rows: filtered
          .map((s) => [s.saleDate, s.skuCode, s.channel, '${s.qty}'])
          .toList(),
    );
  }

  ExcelSheetData _buildSilaiSheet() {
    final filtered = _silai.where((s) {
      if (!_dateInRange(s.program.proDate)) return false;
      final qOk = _matchesQuery([
        s.program.proDate,
        s.program.proNo,
        s.program.partyName,
        s.program.skuCode,
        s.program.priority,
        s.program.notes ?? '',
      ]);
      if (!qOk) return false;
      return switch (_statusFilter) {
        'Pending' => s.pendingQty > 0,
        'Completed' => s.pendingQty <= 0,
        _ => true,
      };
    }).toList();

    return ExcelSheetData(
      sheetName: 'silai program',
      headers: const [
        'PRO Date',
        'Given Date',
        'Days Elapsed',
        'PRO No.',
        'Party Name',
        'Priority',
        'Timeline Days',
        'SKU',
        'Given Qty',
        'Total Received',
        'Lots Count',
        'Last Lot Date',
        'Repairing Qty',
        'Pending Qty',
        'Notes / Remark',
      ],
      rows: filtered.map((s) {
        final givenDt = DateTime.tryParse(s.program.givenDate) ??
            DateTime.tryParse(s.program.proDate) ??
            DateTime.now();
        final days = InventoryFormulas.exactDaysElapsed(givenDt);
        return [
          s.program.proDate,
          s.program.givenDate,
          '$days',
          s.program.proNo,
          s.program.partyName,
          s.program.priority,
          '${s.program.timelineDays}',
          s.program.skuCode,
          '${s.program.qty}',
          '${s.totalReceived}',
          '${s.lots.length}',
          s.lots.isNotEmpty ? s.lots.last.receivedDate : '',
          '${s.program.repairingQty}',
          '${s.pendingQty}',
          s.program.notes ?? '',
        ];
      }).toList(),
    );
  }

  ExcelSheetData _buildEmbSheet() {
    final filtered = _emb.where((e) {
      if (!_dateInRange(e.issueDate)) return false;
      final qOk = _matchesQuery([
        e.issueDate,
        e.issueChallanNo,
        e.poNo,
        e.skuCode,
        e.colour,
        e.part,
        e.status,
        e.remark ?? '',
      ]);
      if (!qOk) return false;
      return switch (_statusFilter) {
        'Pending' => e.pendingQty > 0,
        'Done' => e.pendingQty <= 0,
        _ => true,
      };
    }).toList();

    return ExcelSheetData(
      sheetName: 'emb',
      headers: const [
        'Issue Date',
        'Challan No.',
        'PO No.',
        'SKU',
        'Colour',
        'Part',
        'Issue Piece',
        'Received Piece',
        'Pending Piece',
        'Days',
        'Status',
        'Remark',
      ],
      rows: filtered.map((e) {
        final dt = DateTime.tryParse(e.issueDate) ?? DateTime.now();
        final days = InventoryFormulas.exactDaysElapsed(dt);
        return [
          e.issueDate,
          e.issueChallanNo,
          e.poNo,
          e.skuCode,
          e.colour,
          e.part,
          '${e.issueQty}',
          '${e.receivedQty}',
          '${e.pendingQty}',
          '$days',
          e.status,
          e.remark ?? '',
        ];
      }).toList(),
    );
  }

  List<ExcelSheetData> _buildSelectedSheets() {
    final inv = _buildInventorySheet();
    final fresh = _buildMovementSheet(
      sheetName: 'Fresh Inward',
      items: _freshInwards,
    );
    final ret = _buildMovementSheet(
      sheetName: 'Return Inward',
      items: _returnInwards,
    );
    final out = _buildOutwardSheet();
    final silai = _buildSilaiSheet();
    final emb = _buildEmbSheet();

    // Exact tab order matching `OM MAVTAR STOCK-NOVEMBER-2026.xlsx`:
    // INVENTORY DATA • Return Inward • Fresh Inward • DAILY PORTAL SALES • silai program • emb
    return switch (_selectedSheet) {
      ExportSheetOption.allWorkbook => [inv, ret, fresh, out, silai, emb],
      ExportSheetOption.inventoryData => [inv],
      ExportSheetOption.freshInward => [fresh],
      ExportSheetOption.returnInward => [ret],
      ExportSheetOption.outwardSales => [out],
      ExportSheetOption.silaiProgram => [silai],
      ExportSheetOption.embProgram => [emb],
    };
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
      initialDateRange: DateTimeRange(
        start: _customStart ?? now.subtract(const Duration(days: 29)),
        end: _customEnd ?? now,
      ),
    );
    if (picked == null) return;
    setState(() {
      _datePreset = ExportDatePreset.custom;
      _customStart = picked.start;
      _customEnd = picked.end;
    });
    await _loadAll();
  }

  Future<void> _exportExcel() async {
    final allSheets = _buildSelectedSheets();
    final totalRows = allSheets.fold<int>(0, (s, x) => s + x.rows.length);
    if (totalRows == 0) {
      AppSnackbar.warning(context, 'No matching rows to export. Adjust filters.');
      return;
    }

    final selectedNames = await AppExportPreviewDialog.show(
      context,
      title: 'Excel Export Preview (${allSheets.length} sheet(s))',
      exportButtonLabel: 'Save Excel (.xlsx)',
      fields: allSheets
          .map((s) => ExportFieldOption(key: s.sheetName, label: '${s.sheetName} (${s.rows.length})'))
          .toList(),
      buildPreview: (enabled) {
        final chosen = allSheets.where((s) => enabled.contains(s.sheetName)).toList();
        final first = chosen.isNotEmpty ? chosen.first : null;
        final previewRows = <List<String>>[];
        if (first != null) {
          for (final r in first.rows.take(40)) {
            previewRows.add(r.take(8).toList());
          }
        }
        final selCount = chosen.fold<int>(0, (s, x) => s + x.rows.length);
        return ExportPreviewTableData(
          subtitle: first != null
              ? 'Previewing "${first.sheetName}" (first ${first.headers.take(8).length} cols) • ${chosen.length} sheet(s) selected'
              : 'Select at least 1 sheet',
          headers: first != null ? first.headers.take(8).toList() : const [],
          rows: previewRows,
          footerSummary: 'Total Rows to Export: $selCount across ${chosen.length} sheet(s)',
        );
      },
    );
    if (selectedNames == null || !mounted) return;
    final sheets = allSheets.where((s) => selectedNames.enabledFields.contains(s.sheetName)).toList();

    setState(() => _exporting = true);
    try {
      final baseName = switch (_selectedSheet) {
        ExportSheetOption.allWorkbook => 'OM_MAVTAR_STOCK_WORKBOOK',
        ExportSheetOption.inventoryData => 'INVENTORY_DATA',
        ExportSheetOption.freshInward => 'FRESH_INWARD',
        ExportSheetOption.returnInward => 'RETURN_INWARD',
        ExportSheetOption.outwardSales => 'OUTWARD_PORTAL_SALES',
        ExportSheetOption.silaiProgram => 'SILAI_PROGRAM',
        ExportSheetOption.embProgram => 'EMB_PROGRAM',
      };
      final file = await ReportExportService.instance.exportMultiSheetExcel(
        baseName: baseName,
        sheets: sheets,
      );
      if (!mounted) return;
      if (file == null) {
        setState(() => _exporting = false);
        return; // User cancelled Save As dialog.
      }
      AppSnackbar.success(
        context,
        'Excel exported (${sheets.length} sheet${sheets.length > 1 ? 's' : ''}, $totalRows rows): ${file.path}',
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Excel export failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<String> _statusOptionsForSheet() {
    return switch (_selectedSheet) {
      ExportSheetOption.inventoryData => const [
          'All',
          'Out of Stock',
          'Requirement',
          'Silai Pending',
          'EMB Pending',
        ],
      ExportSheetOption.silaiProgram => const ['All', 'Pending', 'Completed'],
      ExportSheetOption.embProgram => const ['All', 'Pending', 'Done'],
      _ => const ['All'],
    };
  }

  @override
  Widget build(BuildContext context) {
    final sheets = _buildSelectedSheets();
    final previewSheet = sheets.first;
    final totalRows = sheets.fold<int>(0, (s, x) => s + x.rows.length);
    final range = _activeDateRange();
    final statusOptions = _statusOptionsForSheet();
    final safeStatus = statusOptions.contains(_statusFilter) ? _statusFilter : 'All';

    return AppPageContainer(
      title: 'Excel Export & Viewer',
      subtitle: 'Reference workbook format (.xlsx) • Filtered Inward, Outward, Stock, Silai & EMB',
      maxWidth: 1600,
      onRefresh: _loadAll,
      actions: [
        AppStatusBadge(
          label: _selectedSheet == ExportSheetOption.allWorkbook
              ? '6 Sheets • $totalRows rows'
              : '${previewSheet.rows.length} rows',
          tone: AppStatusTone.info,
          icon: Icons.table_view_outlined,
        ),
        AppPrimaryButton(
          label: _selectedSheet == ExportSheetOption.allWorkbook
              ? 'Export Complete Excel'
              : 'Export Sheet (.xlsx)',
          icon: Icons.download_outlined,
          isLoading: _exporting,
          onPressed: _exportExcel,
        ),
      ],
      children: [
        AppSectionCard(
          title: 'Excel Sheet & Filter Settings',
          subtitle: 'Jo filters yahan select karenge, wahi exact filtered data Excel mein export hoga',
          icon: Icons.filter_alt_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiveGrid(
                minItemWidth: 220,
                maxColumns: 3,
                children: [
                  AppDropdownField<ExportSheetOption>(
                    label: 'Excel Sheet',
                    value: _selectedSheet,
                    items: const [
                      DropdownMenuItem(
                        value: ExportSheetOption.allWorkbook,
                        child: Text('Complete Workbook (All 6 Sheets)'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.inventoryData,
                        child: Text('INVENTORY DATA'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.freshInward,
                        child: Text('Fresh Inward'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.returnInward,
                        child: Text('Return Inward'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.outwardSales,
                        child: Text('Outward (Portal Sales)'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.silaiProgram,
                        child: Text('silai program'),
                      ),
                      DropdownMenuItem(
                        value: ExportSheetOption.embProgram,
                        child: Text('emb'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _selectedSheet = v;
                        _statusFilter = 'All';
                      });
                    },
                  ),
                  AppDropdownField<ExportDatePreset>(
                    label: 'Date Filter (${range.label})',
                    value: _datePreset,
                    items: const [
                      DropdownMenuItem(
                        value: ExportDatePreset.allTime,
                        child: Text('All Time'),
                      ),
                      DropdownMenuItem(
                        value: ExportDatePreset.thisMonth,
                        child: Text('This Month'),
                      ),
                      DropdownMenuItem(
                        value: ExportDatePreset.last30Days,
                        child: Text('Last 30 Days'),
                      ),
                      DropdownMenuItem(
                        value: ExportDatePreset.custom,
                        child: Text('Custom Range...'),
                      ),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      if (v == ExportDatePreset.custom) {
                        await _pickCustomDateRange();
                      } else {
                        setState(() => _datePreset = v);
                        await _loadAll();
                      }
                    },
                  ),
                  AppTextField(
                    controller: _searchCtrl,
                    label: 'Search Filter (SKU / Party / Notes)',
                    hint: 'e.g. 10021, Amazon, Radhe...',
                    prefixIcon: Icons.search,
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ],
              ),
              if (_selectedSheet == ExportSheetOption.outwardSales ||
                  _selectedSheet == ExportSheetOption.allWorkbook ||
                  statusOptions.length > 1) ...[
                const SizedBox(height: AppSpacing.md),
                ResponsiveGrid(
                  minItemWidth: 220,
                  maxColumns: 2,
                  children: [
                    if (_selectedSheet == ExportSheetOption.outwardSales ||
                        _selectedSheet == ExportSheetOption.allWorkbook)
                      AppDropdownField<String>(
                        label: 'Outward Sales Channel',
                        value: _channelFilter,
                        items: [
                          const DropdownMenuItem(value: 'All', child: Text('All 12 Channels')),
                          ...InventoryFormulas.salesChannels.map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          ),
                        ],
                        onChanged: (v) async {
                          if (v == null) return;
                          setState(() => _channelFilter = v);
                          await _loadAll();
                        },
                      ),
                    if (statusOptions.length > 1)
                      AppDropdownField<String>(
                        label: 'Status Filter',
                        value: safeStatus,
                        items: statusOptions
                            .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _statusFilter = v);
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
        else ...[
          if (_selectedSheet == ExportSheetOption.allWorkbook) ...[
            ResponsiveGrid(
              minItemWidth: 180,
              maxColumns: 6,
              children: sheets.map((s) {
                return SummaryCard(
                  title: s.sheetName,
                  value: '${s.rows.length}',
                  subtitle: '${s.headers.length} columns',
                  accentColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF93C5FD)
                      : AppColors.navyPrimary,
                  icon: Icons.description_outlined,
                );
              }).toList(),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (previewSheet.rows.isEmpty)
            const AppEmptyState(
              icon: Icons.table_rows_outlined,
              title: 'No Matching Rows',
              message: 'No data matches your current date, search, channel, or status filter.',
            )
          else
            AppSectionCard(
              title: 'Preview: ${previewSheet.sheetName} (${previewSheet.rows.length} rows)',
              subtitle: _selectedSheet == ExportSheetOption.allWorkbook
                  ? 'Showing sheet 1 preview. Export button includes ALL 6 filtered sheets.'
                  : 'Exact data ready to export as formatted .xlsx',
              icon: Icons.preview_outlined,
              child: AppDataTable(
                minWidth: previewSheet.headers.length > 10 ? 1180 : 760,
                columnSpacing: 14,
                horizontalMargin: 12,
                columns: previewSheet.headers
                    .map((h) => h.replaceFirst(' ', '\n'))
                    .toList(),
                rows: previewSheet.rows
                    .map((r) => r.map((cell) => Text(cell.isEmpty ? '—' : cell)).toList())
                    .toList(),
              ),
            ),
        ],
      ],
    );
  }
}
