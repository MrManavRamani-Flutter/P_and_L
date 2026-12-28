import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../services/branding/app_preferences_service.dart';
import 'app_buttons.dart';
import 'app_status_badge.dart';
import 'app_text_field.dart';

/// Excel-style, compact, range-safe searchable, sortable & paginated data table.
///
/// Desktop Optimization:
/// - Compact `columnSpacing` & `horizontalMargin` so ALL columns fit on ONE
///   Desktop screen with ZERO horizontal scroll.
/// - Still scrolls safely on narrow mobile phones so NO text is clipped.
/// - ZERO `RangeError` when filtering/sorting shrinks rows or changes page size.
class AppDataTable extends StatefulWidget {
  final List<String> columns;
  final List<List<Widget>> rows;
  final List<String>? searchTexts;
  final double minWidth;
  final double columnSpacing;
  final double horizontalMargin;
  final bool enablePagination;
  final bool enableSearch;
  final bool enableSort;
  final int initialRowsPerPage;
  final List<int> rowsPerPageOptions;

  const AppDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.searchTexts,
    this.minWidth = 600,
    this.columnSpacing = 10,
    this.horizontalMargin = 10,
    this.enablePagination = true,
    this.enableSearch = true,
    this.enableSort = true,
    this.initialRowsPerPage = 10,
    this.rowsPerPageOptions = const [10, 25, 50, 100],
  });

  /// Range-safe helper returning `(safePage, start, end, totalPages)`.
  static ({int safePage, int start, int end, int totalPages}) computeSlice({
    required int totalItems,
    required int requestedPage,
    required int rowsPerPage,
  }) {
    final safePerPage = rowsPerPage <= 0 ? 10 : rowsPerPage;
    if (totalItems <= 0) {
      return (safePage: 0, start: 0, end: 0, totalPages: 1);
    }
    final totalPages = ((totalItems + safePerPage - 1) ~/ safePerPage);
    final safePage = requestedPage.clamp(0, totalPages - 1);
    final start = (safePage * safePerPage).clamp(0, totalItems);
    final end = math.min(start + safePerPage, totalItems);
    return (safePage: safePage, start: start, end: end, totalPages: totalPages);
  }

  /// Extracts readable text from a table cell for searching & sorting.
  static String extractCellText(Widget cell) {
    if (cell is Text && cell.data != null) return cell.data!;
    if (cell is AppStatusBadge) return cell.label;
    if (cell is Container && cell.child is Text) {
      return (cell.child as Text).data ?? '';
    }
    return '';
  }

  @override
  State<AppDataTable> createState() => _AppDataTableState();
}

class _AppDataTableState extends State<AppDataTable> {
  final _searchCtrl = TextEditingController();
  final _rowsCtrl = TextEditingController();
  late int _rowsPerPage;
  int _currentPage = 0;
  int? _sortColumnIndex;
  bool _sortAscending = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _rowsPerPage = AppPreferencesService.instance.defaultRowsPerPage;
    _rowsCtrl.text = _rowsPerPage.toString();
    AppPreferencesService.instance.defaultRowsNotifier.addListener(_onGlobalRowsChanged);
  }

  void _onGlobalRowsChanged() {
    final globalVal = AppPreferencesService.instance.defaultRowsPerPage;
    if (!mounted || globalVal == _rowsPerPage) return;
    setState(() {
      _rowsPerPage = globalVal;
      _rowsCtrl.text = globalVal.toString();
      _currentPage = 0;
    });
  }

  void _applyCustomRows(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed < 1) return;
    final clamped = parsed.clamp(1, 500);
    setState(() {
      _rowsPerPage = clamped;
      _currentPage = 0;
    });
  }

  @override
  void dispose() {
    AppPreferencesService.instance.defaultRowsNotifier.removeListener(_onGlobalRowsChanged);
    _searchCtrl.dispose();
    _rowsCtrl.dispose();
    super.dispose();
  }

  String _rowSearchBlob(int index, List<Widget> cells) {
    if (widget.searchTexts != null && index < widget.searchTexts!.length) {
      return widget.searchTexts![index].toLowerCase();
    }
    return cells.map(AppDataTable.extractCellText).join(' ').toLowerCase();
  }

  int _compareCells(String a, String b) {
    final cleanA = a.replaceAll(RegExp(r'[,₹$%\sd—]'), '').trim();
    final cleanB = b.replaceAll(RegExp(r'[,₹$%\sd—]'), '').trim();
    final numA = double.tryParse(cleanA);
    final numB = double.tryParse(cleanB);
    if (numA != null && numB != null) return numA.compareTo(numB);
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    var filteredRows = q.isEmpty
        ? List<List<Widget>>.from(widget.rows)
        : [
            for (int i = 0; i < widget.rows.length; i++)
              if (_rowSearchBlob(i, widget.rows[i]).contains(q)) widget.rows[i],
          ];

    final sortCol = _sortColumnIndex;
    if (widget.enableSort && sortCol != null && sortCol < widget.columns.length) {
      filteredRows.sort((a, b) {
        final ta = sortCol < a.length ? AppDataTable.extractCellText(a[sortCol]) : '';
        final tb = sortCol < b.length ? AppDataTable.extractCellText(b[sortCol]) : '';
        final cmp = _compareCells(ta, tb);
        return _sortAscending ? cmp : -cmp;
      });
    }

    final slice = widget.enablePagination
        ? AppDataTable.computeSlice(
            totalItems: filteredRows.length,
            requestedPage: _currentPage,
            rowsPerPage: _rowsPerPage,
          )
        : (safePage: 0, start: 0, end: filteredRows.length, totalPages: 1);

    final visibleRows = filteredRows.sublist(slice.start, slice.end);
    const headerStyle = TextStyle(
      fontSize: 11.5,
      color: AppColors.textOnPrimary,
      fontWeight: FontWeight.w700,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.enableSearch && widget.rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
              ),
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: AppTextField(
                      controller: _searchCtrl,
                      label: 'Search / Filter Table',
                      hint: 'Type SKU, date, party, status...',
                      prefixIcon: Icons.search,
                      onChanged: (val) => setState(() {
                        _query = val;
                        _currentPage = 0;
                      }),
                    ),
                  ),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      if (_query.isNotEmpty || _sortColumnIndex != null)
                        AppSecondaryButton(
                          label: 'Clear',
                          icon: Icons.filter_alt_off_outlined,
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {
                              _query = '';
                              _sortColumnIndex = null;
                              _currentPage = 0;
                            });
                          },
                        ),
                      if (widget.enablePagination)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            SizedBox(
                              width: 112,
                              child: AppTextField(
                                controller: _rowsCtrl,
                                label: 'Rows / Page',
                                hint: 'e.g. 20',
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.done,
                                onSubmitted: _applyCustomRows,
                              ),
                            ),
                            const SizedBox(width: 4),
                            PopupMenuButton<int>(
                              tooltip: 'Quick Rows / Page',
                              icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                              onSelected: (val) {
                                _rowsCtrl.text = val.toString();
                                _applyCustomRows(val.toString());
                              },
                              itemBuilder: (ctx) => widget.rowsPerPageOptions
                                  .map((n) => PopupMenuItem(value: n, child: Text('$n rows')))
                                  .toList(),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          if (visibleRows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(
                child: Text(
                  'No matching rows found for the current filter.',
                  softWrap: true,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final availW = constraints.maxWidth;
                final needsScroll = availW < widget.minWidth;
                final tableWidth = needsScroll ? widget.minWidth : availW;

                final tableWidget = ConstrainedBox(
                  constraints: BoxConstraints(minWidth: tableWidth),
                  child: DataTable(
                    sortColumnIndex: _sortColumnIndex,
                    sortAscending: _sortAscending,
                    headingRowHeight: 54,
                    headingRowColor: WidgetStateProperty.all(
                      Theme.of(context).colorScheme.primary,
                    ),
                    dataRowMinHeight: 46,
                    dataRowMaxHeight: double.infinity,
                    columnSpacing: widget.columnSpacing,
                    horizontalMargin: widget.horizontalMargin,
                    dividerThickness: 0.8,
                    columns: widget.columns.asMap().entries.map((entry) {
                      final colIdx = entry.key;
                      final label = entry.value;
                      final isSorted = _sortColumnIndex == colIdx;
                      return DataColumn(
                        onSort: widget.enableSort
                            ? (index, asc) => setState(() {
                                  _sortColumnIndex = index;
                                  _sortAscending = asc;
                                  _currentPage = 0;
                                })
                            : null,
                        label: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                softWrap: true,
                                textAlign: TextAlign.left,
                                maxLines: 2,
                                style: headerStyle.copyWith(height: 1.25),
                              ),
                              if (widget.enableSort && isSorted) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  _sortAscending
                                      ? Icons.arrow_upward
                                      : Icons.arrow_downward,
                                  size: 13,
                                  color: AppColors.textOnPrimary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                    rows: visibleRows.asMap().entries.map((entry) {
                      final index = entry.key;
                      final cells = entry.value;
                      final theme = Theme.of(context);
                      final isDark = theme.brightness == Brightness.dark;
                      final rowBg = index.isOdd
                          ? (isDark
                              ? const Color(0xFF263349)
                              : const Color(0xFFF4F7FA))
                          : theme.colorScheme.surface;
                      return DataRow(
                        color: WidgetStateProperty.all(rowBg),
                        cells: cells
                            .map(
                              (cell) => DataCell(
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: DefaultTextStyle.merge(
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.3,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                    child: cell,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      );
                    }).toList(),
                  ),
                );

                if (!needsScroll) return tableWidget;

                return Scrollbar(
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: tableWidget,
                  ),
                );
              },
            ),
          if (widget.enablePagination && filteredRows.isNotEmpty) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  Text(
                    'Showing ${slice.start + 1}–${slice.end} of ${filteredRows.length}  (Page ${slice.safePage + 1}/${slice.totalPages})',
                    softWrap: true,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      AppSecondaryButton(
                        label: 'Prev',
                        icon: Icons.chevron_left,
                        onPressed: slice.safePage > 0
                            ? () => setState(() => _currentPage = slice.safePage - 1)
                            : null,
                      ),
                      AppSecondaryButton(
                        label: 'Next',
                        icon: Icons.chevron_right,
                        onPressed: slice.safePage + 1 < slice.totalPages
                            ? () => setState(() => _currentPage = slice.safePage + 1)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
