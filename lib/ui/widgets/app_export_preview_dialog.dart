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

class ExportPreviewResult {
  final Set<String> enabledFields;
  final String companyHeader;
  final String documentTitle;
  final String subtitle;
  final String footerText;

  const ExportPreviewResult({
    required this.enabledFields,
    required this.companyHeader,
    required this.documentTitle,
    required this.subtitle,
    required this.footerText,
  });
}

/// Centralized **Split-Pane Before-Export Document Preview & Customizer**
/// for ALL PDFs, Challans, and Excel (`.xlsx`) exports:
/// - **Left Panel:** Editable Header, Document Title, Subtitle, Footer/Notes,
///   Field/Column/Sheet filters, and Row Search.
/// - **Right Panel:** Live `doc/*.pdf`-style A4 Document Paper Preview with
///   company banner, styled table, totals bar, and signature/footer block.
class AppExportPreviewDialog extends StatefulWidget {
  final String title;
  final String exportButtonLabel;
  final List<ExportFieldOption> fields;
  final ExportPreviewTableData Function(Set<String> enabledKeys) buildPreview;
  final String defaultCompanyHeader;
  final String defaultFooterText;

  const AppExportPreviewDialog({
    super.key,
    required this.title,
    required this.exportButtonLabel,
    required this.fields,
    required this.buildPreview,
    this.defaultCompanyHeader = 'OM MAVTAR',
    this.defaultFooterText = 'Receiver Sign & Stamp          |          Authorised Sign & Stamp (OM MAVTAR)',
  });

  /// Returns [ExportPreviewResult] with selected fields + edited header/footer,
  /// or `null` if cancelled.
  static Future<ExportPreviewResult?> show(
    BuildContext context, {
    required String title,
    required String exportButtonLabel,
    required List<ExportFieldOption> fields,
    required ExportPreviewTableData Function(Set<String> enabledKeys) buildPreview,
    String defaultCompanyHeader = 'OM MAVTAR',
    String defaultFooterText = 'Receiver Sign & Stamp          |          Authorised Sign & Stamp (OM MAVTAR)',
  }) {
    return showDialog<ExportPreviewResult>(
      context: context,
      builder: (_) => AppExportPreviewDialog(
        title: title,
        exportButtonLabel: exportButtonLabel,
        fields: fields,
        buildPreview: buildPreview,
        defaultCompanyHeader: defaultCompanyHeader,
        defaultFooterText: defaultFooterText,
      ),
    );
  }

  @override
  State<AppExportPreviewDialog> createState() => _AppExportPreviewDialogState();
}

class _AppExportPreviewDialogState extends State<AppExportPreviewDialog> {
  late Set<String> _enabled;
  late final TextEditingController _companyCtrl;
  late final TextEditingController _docTitleCtrl;
  late final TextEditingController _subtitleCtrl;
  late final TextEditingController _footerCtrl;
  final _rowSearchCtrl = TextEditingController();
  bool _subtitleInitialized = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.fields
        .where((f) => f.defaultEnabled)
        .map((f) => f.key)
        .toSet();
    _companyCtrl = TextEditingController(text: widget.defaultCompanyHeader);
    _docTitleCtrl = TextEditingController(text: widget.title);
    _subtitleCtrl = TextEditingController();
    _footerCtrl = TextEditingController(text: widget.defaultFooterText);
  }

  @override
  void dispose() {
    _companyCtrl.dispose();
    _docTitleCtrl.dispose();
    _subtitleCtrl.dispose();
    _footerCtrl.dispose();
    _rowSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.buildPreview(_enabled);
    if (!_subtitleInitialized) {
      _subtitleCtrl.text = preview.subtitle;
      _subtitleInitialized = true;
    }

    final q = _rowSearchCtrl.text.trim().toLowerCase();
    final filteredRows = q.isEmpty
        ? preview.rows
        : preview.rows.where((r) => r.any((c) => c.toLowerCase().contains(q))).toList();

    final screenSize = MediaQuery.sizeOf(context);
    final dialogW = (screenSize.width * 0.92).clamp(640.0, 1220.0);
    final dialogH = (screenSize.height * 0.86).clamp(480.0, 780.0);
    final isWide = dialogW >= 840;

    final leftControls = Container(
      width: isWide ? 310 : double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '1. Edit Header & Footer',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _companyCtrl,
              decoration: const InputDecoration(
                labelText: 'Company / Top Header',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _docTitleCtrl,
              decoration: const InputDecoration(
                labelText: 'Document Title',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _subtitleCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Subtitle / Party / Info',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _footerCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Footer / Sign Line',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const Divider(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '2. Columns / Fields',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _enabled = widget.fields.map((f) => f.key).toSet();
                  }),
                  child: const Text('Select All', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
            if (widget.fields.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: widget.fields.map((f) {
                  final active = _enabled.contains(f.key);
                  return FilterChip(
                    label: Text(f.label, style: const TextStyle(fontSize: 11)),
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
                }).toList(),
              ),
            const Divider(height: 22),
            const Text(
              '3. Filter Preview Rows',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _rowSearchCtrl,
              decoration: const InputDecoration(
                hintText: 'Search SKU, party, status...',
                prefixIcon: Icon(Icons.search, size: 17),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    );

    final rightPaperPreview = Container(
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
      ),
      padding: const EdgeInsets.all(14),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Doc-style Header Banner
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _companyCtrl.text.trim().isEmpty ? 'OM MAVTAR' : _companyCtrl.text.trim(),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _docTitleCtrl.text.trim(),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _subtitleCtrl.text.trim(),
                        style: const TextStyle(fontSize: 11, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0E7FF),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Rows: ${filteredRows.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E3A8A),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(color: Colors.black26, height: 18),
            Expanded(
              child: preview.headers.isEmpty
                  ? const Center(
                      child: Text(
                        'Select at least 1 field on the left.',
                        style: TextStyle(color: Colors.black54),
                      ),
                    )
                  : Scrollbar(
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.vertical,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowHeight: 34,
                            dataRowMinHeight: 30,
                            dataRowMaxHeight: 36,
                            columnSpacing: 16,
                            border: TableBorder.all(color: Colors.grey.shade300, width: 0.6),
                            headingRowColor: const WidgetStatePropertyAll(Color(0xFF1E3A8A)),
                            columns: preview.headers
                                .map((h) => DataColumn(
                                      label: Text(
                                        h,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ))
                                .toList(),
                            rows: filteredRows.take(150).toList().asMap().entries.map((e) {
                              final odd = e.key % 2 == 1;
                              return DataRow(
                                color: WidgetStatePropertyAll(
                                  odd ? Colors.grey.shade100 : Colors.white,
                                ),
                                cells: e.value
                                    .map((c) => DataCell(
                                          Text(
                                            c,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ))
                                    .toList(),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
            ),
            if (preview.footerSummary != null && preview.footerSummary!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Text(
                  preview.footerSummary!,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
              ),
            ],
            if (_footerCtrl.text.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(color: Colors.black26, height: 12),
              Text(
                _footerCtrl.text.trim(),
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.black54,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.description_outlined, color: AppColors.info),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: dialogW,
        height: dialogH,
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  leftControls,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: rightPaperPreview),
                ],
              )
            : Column(
                children: [
                  SizedBox(height: 220, child: leftControls),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(child: rightPaperPreview),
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
          onPressed: () => Navigator.of(context).pop(
            ExportPreviewResult(
              enabledFields: _enabled,
              companyHeader: _companyCtrl.text.trim(),
              documentTitle: _docTitleCtrl.text.trim(),
              subtitle: _subtitleCtrl.text.trim(),
              footerText: _footerCtrl.text.trim(),
            ),
          ),
        ),
      ],
    );
  }
}
