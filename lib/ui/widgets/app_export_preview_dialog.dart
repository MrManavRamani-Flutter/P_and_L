import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

class ExportFieldOption {
  final String key;
  final String label;
  final bool defaultEnabled;

  const ExportFieldOption({
    required this.key,
    required this.label,
    this.defaultEnabled = true,
  });
}

class ExportPreviewTableData {
  final String subtitle;
  final List<String> headers;
  final List<List<String>> rows;
  final String? footerSummary;

  const ExportPreviewTableData({
    required this.subtitle,
    required this.headers,
    required this.rows,
    this.footerSummary,
  });
}

/// Universal **Before-Export Preview & Field Selector Dialog** for ALL PDF,
/// Challan, and Excel (`.xlsx`) exports across the app.
///
/// Lets the user:
/// 1. Choose exactly which columns / sections to include or hide
/// 2. Inspect the live formatted rows & totals before saving
/// 3. Confirm `Export / Save` or `Cancel`
class AppExportPreviewDialog extends StatefulWidget {
  final String title;
  final String exportButtonLabel;
  final List<ExportFieldOption> fields;
  final ExportPreviewTableData Function(Set<String> enabledKeys) buildPreview;

  const AppExportPreviewDialog({
    super.key,
    required this.title,
    required this.exportButtonLabel,
    required this.fields,
    required this.buildPreview,
  });

  /// Returns the confirmed `Set<String>` of enabled field keys, or `null` if cancelled.
  static Future<Set<String>?> show(
    BuildContext context, {
    required String title,
    required String exportButtonLabel,
    required List<ExportFieldOption> fields,
    required ExportPreviewTableData Function(Set<String> enabledKeys) buildPreview,
  }) {
    return showDialog<Set<String>>(
      context: context,
      builder: (_) => AppExportPreviewDialog(
        title: title,
        exportButtonLabel: exportButtonLabel,
        fields: fields,
        buildPreview: buildPreview,
      ),
    );
  }

  @override
  State<AppExportPreviewDialog> createState() => _AppExportPreviewDialogState();
}

class _AppExportPreviewDialogState extends State<AppExportPreviewDialog> {
  late Set<String> _enabled;

  @override
  void initState() {
    super.initState();
    _enabled = widget.fields
        .where((f) => f.defaultEnabled)
        .map((f) => f.key)
        .toSet();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.buildPreview(_enabled);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.preview_outlined, color: AppColors.info),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 860,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              preview.subtitle,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (widget.fields.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Include Fields:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  ...widget.fields.map((f) {
                    final active = _enabled.contains(f.key);
                    return FilterChip(
                      label: Text(f.label, style: const TextStyle(fontSize: 11.5)),
                      selected: active,
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _enabled.add(f.key);
                          } else if (_enabled.length > 1) {
                            _enabled.remove(f.key);
                          }
                        });
                      },
                    );
                  }),
                  TextButton(
                    onPressed: () => setState(() {
                      _enabled = widget.fields.map((f) => f.key).toSet();
                    }),
                    child: const Text('Select All', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.5)),
                ),
                child: preview.headers.isEmpty
                    ? const Center(child: Text('Select at least 1 field to preview.'))
                    : Scrollbar(
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowHeight: 36,
                              dataRowMinHeight: 34,
                              dataRowMaxHeight: 40,
                              columnSpacing: 18,
                              headingRowColor: WidgetStatePropertyAll(
                                isDark
                                    ? Theme.of(context).colorScheme.surfaceContainerHighest
                                    : AppColors.info.withValues(alpha: 0.1),
                              ),
                              columns: preview.headers
                                  .map((h) => DataColumn(
                                        label: Text(
                                          h,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ))
                                  .toList(),
                              rows: preview.rows
                                  .take(150)
                                  .map(
                                    (r) => DataRow(
                                      cells: r
                                          .map((c) => DataCell(
                                                Text(c, style: const TextStyle(fontSize: 12)),
                                              ))
                                          .toList(),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            if (preview.footerSummary != null && preview.footerSummary!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  preview.footerSummary!,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.download_outlined),
          label: Text(widget.exportButtonLabel),
          onPressed: () => Navigator.of(context).pop(_enabled),
        ),
      ],
    );
  }
}
