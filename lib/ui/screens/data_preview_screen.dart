import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/repositories/expense_repository.dart';
import '../../data/repositories/pnl_repository.dart';
import '../../data/repositories/production_repository.dart';
import '../../services/export/report_export_service.dart';
import '../widgets/widgets.dart';

enum PreviewFormat { excel, csv, pdf }

enum PreviewDataset { production, expenses, pnl }

/// Dedicated PDF, Excel (.xlsx), and CSV Viewer / Preview Screen.
/// Uses 100% customizable responsive widgets with zero text clipping.
class DataPreviewScreen extends StatefulWidget {
  const DataPreviewScreen({super.key});

  @override
  State<DataPreviewScreen> createState() => _DataPreviewScreenState();
}

class _DataPreviewScreenState extends State<DataPreviewScreen> {
  final _prodRepo = ProductionRepository();
  final _expRepo = ExpenseRepository();
  final _pnlRepo = PnlRepository();

  PreviewDataset _dataset = PreviewDataset.production;
  PreviewFormat _format = PreviewFormat.excel;

  List<String> _headers = [];
  List<List<String>> _rows = [];
  String _periodLabel = '';
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final range = AppDateUtils.monthRange(DateTime.now());
    _periodLabel = range.key;

    if (_dataset == PreviewDataset.production) {
      final entries = await _prodRepo.getByDateRange(range.startIso, range.endIso);
      _headers = ['No.', 'Date', 'Design No.', 'Type', 'Total Stitch', 'Heads', 'Final Amount', 'Status'];
      _rows = entries.asMap().entries.map((e) {
        final item = e.value;
        return [
          '${e.key + 1}',
          item.entryDate,
          item.designNo,
          item.entryType.toUpperCase(),
          item.totalStitch.toString(),
          item.heads.toString(),
          MoneyUtils.formatPaise(item.netRevenuePaise),
          item.paymentStatus.toUpperCase(),
        ];
      }).toList();
    } else if (_dataset == PreviewDataset.expenses) {
      final cats = await _expRepo.getCategories();
      final catMap = {
        for (final c in cats) c['category_uuid'] as String: c['name'] as String,
      };
      final expenses = await _expRepo.getByDateRange(range.startIso, range.endIso);
      _headers = ['Date', 'Category', 'Vendor', 'Bill No.', 'Mode', 'Amount', 'Status'];
      _rows = expenses
          .map((x) => [
                x.expenseDate,
                catMap[x.categoryUuid] ?? 'General',
                (x.vendorName?.isNotEmpty ?? false) ? x.vendorName! : '—',
                (x.billNo?.isNotEmpty ?? false) ? x.billNo! : '—',
                x.paymentMode.toUpperCase(),
                MoneyUtils.formatPaise(x.amountPaise),
                x.paymentStatus.toUpperCase(),
              ])
          .toList();
    } else {
      final pnl = await _pnlRepo.computePnl(
        label: range.key,
        startIso: range.startIso,
        endIso: range.endIso,
      );
      _headers = ['P&L Line Item', 'Amount'];
      _rows = [
        ['Production Income', MoneyUtils.formatPaise(pnl.productionIncomePaise)],
        ['Other Income', MoneyUtils.formatPaise(pnl.otherIncomePaise)],
        ['Discounts (−)', MoneyUtils.formatPaise(-pnl.discountsPaise)],
        ['Rejections (−)', MoneyUtils.formatPaise(-pnl.rejectionsPaise)],
        ['Gross Revenue', MoneyUtils.formatPaise(pnl.grossRevenuePaise)],
        ['Direct Expenses (−)', MoneyUtils.formatPaise(-pnl.directExpensesPaise)],
        ['Gross Profit', MoneyUtils.formatPaise(pnl.grossProfitPaise)],
        ['Fixed / Overhead (−)', MoneyUtils.formatPaise(-pnl.fixedExpensesPaise)],
        ['Misc Expenses (−)', MoneyUtils.formatPaise(-pnl.miscExpensesPaise)],
        [
          pnl.isProfitable ? 'NET PROFIT' : 'NET LOSS',
          MoneyUtils.formatPaise(pnl.netProfitPaise),
        ],
      ];
    }

    if (mounted) setState(() => _loading = false);
  }

  String get _datasetTitle => switch (_dataset) {
        PreviewDataset.production => 'Production Report',
        PreviewDataset.expenses => 'Expense Report',
        PreviewDataset.pnl => 'Profit & Loss Statement',
      };

  String get _datasetSlug => switch (_dataset) {
        PreviewDataset.production => 'production_report',
        PreviewDataset.expenses => 'expense_report',
        PreviewDataset.pnl => 'pnl_statement',
      };

  Future<void> _exportCurrent() async {
    if (_rows.isEmpty) {
      AppSnackbar.warning(context, 'No data available to export.');
      return;
    }
    setState(() => _exporting = true);
    try {
      final svc = ReportExportService.instance;
      final file = switch (_format) {
        PreviewFormat.excel => await svc.exportExcel(
            baseName: _datasetSlug,
            sheetName: _datasetTitle,
            headers: _headers,
            rows: _rows,
          ),
        PreviewFormat.csv => await svc.exportCsv(
            baseName: _datasetSlug,
            headers: _headers,
            rows: _rows,
          ),
        PreviewFormat.pdf => await svc.exportPdf(
            baseName: _datasetSlug,
            title: '$_datasetTitle ($_periodLabel)',
            subtitle: 'Generated by Embroidery Production Pro • Offline-First Verified Data',
            headers: _headers,
            rows: _rows,
          ),
      };
      if (!mounted) return;
      AppSnackbar.success(context, 'Saved: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageContainer(
      title: 'PDF / Excel / CSV Viewer',
      subtitle: 'Preview and export live data cleanly • Period: $_periodLabel',
      onRefresh: _loadData,
      actions: [
        AppStatusBadge(
          label: '${_rows.length} rows',
          tone: AppStatusTone.info,
          icon: Icons.table_rows_outlined,
        ),
        AppPrimaryButton(
          label: 'Export ${_format.name.toUpperCase()}',
          icon: Icons.download_outlined,
          isLoading: _exporting,
          onPressed: _exportCurrent,
        ),
      ],
      children: [
        AppSectionCard(
          title: 'Choose Dataset & Preview Format',
          icon: Icons.preview_outlined,
          child: ResponsiveGrid(
            minItemWidth: 240,
            maxColumns: 2,
            children: [
              AppDropdownField<PreviewDataset>(
                label: 'Report Data',
                value: _dataset,
                items: const [
                  DropdownMenuItem(value: PreviewDataset.production, child: Text('Production Entries')),
                  DropdownMenuItem(value: PreviewDataset.expenses, child: Text('Expenses')),
                  DropdownMenuItem(value: PreviewDataset.pnl, child: Text('Profit & Loss (P&L)')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _dataset = v);
                  _loadData();
                },
              ),
              AppDropdownField<PreviewFormat>(
                label: 'Viewer Format',
                value: _format,
                items: const [
                  DropdownMenuItem(value: PreviewFormat.excel, child: Text('Excel (.xlsx) Grid View')),
                  DropdownMenuItem(value: PreviewFormat.csv, child: Text('CSV Raw Text Preview')),
                  DropdownMenuItem(value: PreviewFormat.pdf, child: Text('PDF A4 Page Preview')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _format = v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_loading)
          const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
        else if (_rows.isEmpty)
          const AppEmptyState(
            icon: Icons.description_outlined,
            title: 'No Data To Preview',
            message: 'Add entries in Entry or Expenses tab, then come back here to preview & export PDF, Excel, or CSV.',
          )
        else
          _buildPreviewBody(),
      ],
    );
  }

  Widget _buildPreviewBody() {
    if (_format == PreviewFormat.excel) {
      return AppDataTable(
        columns: _headers,
        rows: _rows
            .map((r) => r.map((cell) => Text(cell, softWrap: true)).toList())
            .toList(),
      );
    }

    if (_format == PreviewFormat.csv) {
      final csvText = ReportExportService.instance.buildCsvContent(
        headers: _headers,
        rows: _rows,
      );
      return AppSectionCard(
        title: 'CSV Raw Preview (RFC-4180)',
        subtitle: 'Selectable text ready to export as .csv',
        icon: Icons.code_outlined,
        backgroundColor: AppColors.surfaceMuted,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(
            csvText,
            style: const TextStyle(
              fontFamily: 'Courier',
              fontSize: 13,
              height: 1.5,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      );
    }

    // Styled A4 PDF Print Preview Card
    return AppSectionCard(
      title: '$_datasetTitle — PDF Page Preview (A4 Landscape)',
      subtitle: 'Embroidery Production Pro • Period: $_periodLabel',
      icon: Icons.picture_as_pdf_outlined,
      borderColor: AppColors.navyPrimary,
      child: AppDataTable(
        columns: _headers,
        rows: _rows
            .map((r) => r.map((cell) => Text(cell, softWrap: true)).toList())
            .toList(),
      ),
    );
  }
}

