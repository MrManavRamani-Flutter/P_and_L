import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import 'app_buttons.dart';
import 'app_text_field.dart';

/// Excel-style, range-safe paginated & searchable data table widget.
///
/// Guarantees:
/// - ZERO `RangeError` when filtering reduces rows or changes page size.
/// - Built-in Search bar (filters across row text in real time).
/// - Built-in Pagination (`10 / 25 / 50 / 100` rows per page).
/// - Horizontal scroll so NO column or text is ever clipped/ellipsized.
/// - Works identically across Windows, macOS, Android, and iOS.
class AppDataTable extends StatefulWidget {
  final List<String> columns;
  final List<List<Widget>> rows;
  final List<String>? searchTexts;
  final double minWidth;
  final double columnSpacing;
  final bool enablePagination;
  final bool enableSearch;
  final int initialRowsPerPage;
  final List<int> rowsPerPageOptions;

  const AppDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.searchTexts,
    this.minWidth = 640,
    this.columnSpacing = AppSpacing.lg,
    this.enablePagination = true,
    this.enableSearch = true,
    this.initialRowsPerPage = 10,
    this.rowsPerPageOptions = const [10, 25, 50, 100],
  });

  /// Range-safe helper that returns `(safePage, startIndex, endIndex, totalPages)`.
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

  @override
  State<AppDataTable> createState() => _AppDataTableState();
}

class _AppDataTableState extends State<AppDataTable> {
  final _searchCtrl = TextEditingController();
  late int _rowsPerPage;
  int _currentPage = 0;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _rowsPerPage = widget.rowsPerPageOptions.contains(widget.initialRowsPerPage)
        ? widget.initialRowsPerPage
        : widget.rowsPerPageOptions.first;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _rowSearchBlob(int index, List<Widget> cells) {
    if (widget.searchTexts != null && index < widget.searchTexts!.length) {
      return widget.searchTexts![index].toLowerCase();
    }
    final buffer = StringBuffer();
    for (final cell in cells) {
      if (cell is Text && cell.data != null) {
        buffer.write('${cell.data} ');
      }
    }
    return buffer.toString().toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filteredRows = q.isEmpty
        ? widget.rows
        : [
            for (int i = 0; i < widget.rows.length; i++)
              if (_rowSearchBlob(i, widget.rows[i]).contains(q)) widget.rows[i],
          ];

    final slice = widget.enablePagination
        ? AppDataTable.computeSlice(
            totalItems: filteredRows.length,
            requestedPage: _currentPage,
            rowsPerPage: _rowsPerPage,
          )
        : (safePage: 0, start: 0, end: filteredRows.length, totalPages: 1);

    final visibleRows = filteredRows.sublist(slice.start, slice.end);
    final headerStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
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
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: AppTextField(
                      controller: _searchCtrl,
                      label: 'Search / Filter Table',
                      hint: 'Type design, date, category, status...',
                      prefixIcon: Icons.search,
                      onChanged: (val) => setState(() {
                        _query = val;
                        _currentPage = 0;
                      }),
                    ),
                  ),
                  if (widget.enablePagination)
                    SizedBox(
                      width: 150,
                      child: AppDropdownField<int>(
                        label: 'Rows / Page',
                        value: _rowsPerPage,
                        items: widget.rowsPerPageOptions
                            .map((n) => DropdownMenuItem(value: n, child: Text('$n rows')))
                            .toList(),
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() {
                            _rowsPerPage = val;
                            _currentPage = 0;
                          });
                        },
                      ),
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
                final tableWidth = constraints.maxWidth > widget.minWidth
                    ? constraints.maxWidth
                    : widget.minWidth;

                return Scrollbar(
                  thumbVisibility: constraints.maxWidth < widget.minWidth,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: tableWidth),
                      child: DataTable(
                        headingRowColor:
                            WidgetStateProperty.all(AppColors.navyPrimary),
                        dataRowMinHeight: 48,
                        dataRowMaxHeight: double.infinity,
                        columnSpacing: widget.columnSpacing,
                        horizontalMargin: AppSpacing.md,
                        dividerThickness: 1,
                        columns: widget.columns
                            .map(
                              (label) => DataColumn(
                                label: Text(
                                  label,
                                  softWrap: true,
                                  style: headerStyle,
                                ),
                              ),
                            )
                            .toList(),
                        rows: visibleRows.asMap().entries.map((entry) {
                          final index = entry.key;
                          final cells = entry.value;
                          return DataRow(
                            color: WidgetStateProperty.all(
                              index.isOdd
                                  ? AppColors.surfaceMuted
                                  : AppColors.surface,
                            ),
                            cells: cells
                                .map(
                                  (cell) => DataCell(
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: AppSpacing.sm,
                                      ),
                                      child: cell,
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        }).toList(),
                      ),
                    ),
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
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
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
