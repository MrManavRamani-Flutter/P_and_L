import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/pdf_challan_service.dart';
import '../widgets/widgets.dart';

/// Portal Channel Breakdown + Size Ratio (`S/M/L/XL/XXL`) +
/// Smart Auto-Reorder PO Generator (`Lead Days × Avg Sale/Day` shortages).
class StockAnalyticsScreen extends StatefulWidget {
  final List<InventorySummaryRow> rows;

  const StockAnalyticsScreen({super.key, required this.rows});

  @override
  State<StockAnalyticsScreen> createState() => _StockAnalyticsScreenState();
}

class _StockAnalyticsScreenState extends State<StockAnalyticsScreen> {
  bool _loading = true;
  List<MapEntry<String, int>> _channelSales = [];
  List<MapEntry<String, int>> _topDesigns = [];
  List<MapEntry<String, int>> _sizeBreakdown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final chRows = await db.rawQuery(
      'SELECT channel, COALESCE(SUM(qty), 0) AS total FROM portal_sales '
      'WHERE is_deleted = 0 GROUP BY channel ORDER BY total DESC',
    );
    final skuSalesRows = await db.rawQuery(
      'SELECT sku_code, COALESCE(SUM(qty), 0) AS total FROM portal_sales '
      'WHERE is_deleted = 0 GROUP BY sku_code ORDER BY total DESC',
    );

    final chList = chRows
        .map((r) => MapEntry('${r['channel'] ?? 'Offline'}', (r['total'] as num?)?.toInt() ?? 0))
        .where((e) => e.value > 0)
        .toList();

    final designMap = <String, int>{};
    final sizeMap = <String, int>{};
    for (final r in skuSalesRows) {
      final sku = '${r['sku_code'] ?? ''}'.trim().toUpperCase();
      final qty = (r['total'] as num?)?.toInt() ?? 0;
      if (sku.isEmpty || qty <= 0) continue;
      final parts = sku.split('-');
      final size = parts.length > 1 ? parts.last : 'OTHER';
      final design = parts.length > 1 ? parts.sublist(0, parts.length - 1).join('-') : sku;
      designMap[design] = (designMap[design] ?? 0) + qty;
      sizeMap[size] = (sizeMap[size] ?? 0) + qty;
    }

    final designsSorted = designMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final sizesSorted = sizeMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    if (!mounted) return;
    setState(() {
      _channelSales = chList;
      _topDesigns = designsSorted.take(10).toList();
      _sizeBreakdown = sizesSorted;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reorderRows = widget.rows.where((r) => r.productionRequirement > 0).toList()
      ..sort((a, b) => b.productionRequirement.compareTo(a.productionRequirement));
    final totReorderPcs = reorderRows.fold<int>(0, (s, r) => s + r.productionRequirement.ceil());
    final totalSold = _channelSales.fold<int>(0, (s, e) => s + e.value);

    return Scaffold(
      appBar: AppBar(title: const Text('Portal Analytics & Smart Auto-Reorder')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AppPageContainer(
              title: 'Channel, Size & Auto-Reorder Insights',
              subtitle: 'Live Portal Sales breakdown + 1-click PO generation for low-stock SKUs',
              actions: [
                if (reorderRows.isNotEmpty) ...[
                  AppSecondaryButton(
                    label: 'Copy WhatsApp PO',
                    icon: Icons.chat_outlined,
                    onPressed: () {
                      final lines = [
                        '*OM MAVTAR — Auto-Reorder PO (${reorderRows.length} SKUs, $totReorderPcs pcs)*',
                        ...reorderRows.take(30).map((r) =>
                            '• ${r.sku.skuCode}: *+${r.productionRequirement.ceil()} pcs* (Office: ${r.officeInventory})'),
                      ];
                      Clipboard.setData(ClipboardData(text: lines.join('\n')));
                      AppSnackbar.success(context, 'Reorder PO copied (${reorderRows.length} SKUs)!');
                    },
                  ),
                  AppPrimaryButton(
                    label: 'Save PO PDF',
                    icon: Icons.picture_as_pdf_outlined,
                    onPressed: () async {
                      final saved = await PdfChallanService.instance.generateAndSaveChallan(
                        stageTitle: 'AUTO-REORDER PURCHASE / PRODUCTION ORDER',
                        challanNo: 'PO-AUTO',
                        partyName: 'Production / Supplier',
                        issueDate: DateTime.now().toIso8601String().substring(0, 10),
                        notes: 'Generated from Lead Days × Avg Sale/Day',
                        items: reorderRows
                            .map((r) => ChallanPdfItem(
                                  sku: r.sku.skuCode,
                                  detail: 'Office: ${r.officeInventory} • Avg: ${r.avgSalePerDay.toStringAsFixed(1)}/d',
                                  givenQty: r.productionRequirement.ceil(),
                                  pendingQty: r.productionRequirement.ceil(),
                                ))
                            .toList(),
                      );
                      if (saved != null && context.mounted) {
                        AppSnackbar.success(context, 'Saved PO PDF: $saved');
                      }
                    },
                  ),
                ],
              ],
              children: [
                ResponsiveGrid(
                  minItemWidth: 200,
                  maxColumns: 3,
                  children: [
                    SummaryCard(
                      title: 'Total Portal Sales',
                      value: '$totalSold pcs',
                      subtitle: '${_channelSales.length} active channels',
                      accentColor: AppColors.info,
                      icon: Icons.shopping_cart_outlined,
                    ),
                    SummaryCard(
                      title: 'Top Channel',
                      value: _channelSales.isNotEmpty ? _channelSales.first.key : '—',
                      subtitle: _channelSales.isNotEmpty ? '${_channelSales.first.value} pcs sold' : 'No sales yet',
                      accentColor: AppColors.profit,
                      icon: Icons.storefront_outlined,
                    ),
                    SummaryCard(
                      title: 'SKUs Needing Reorder',
                      value: '${reorderRows.length} SKUs',
                      subtitle: 'Suggested PO: +$totReorderPcs pcs',
                      accentColor: reorderRows.isNotEmpty ? AppColors.loss : AppColors.profit,
                      icon: Icons.warning_amber_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                ResponsiveGrid(
                  minItemWidth: 320,
                  maxColumns: 3,
                  children: [
                    AppSectionCard(
                      title: 'Channel-Wise Sales',
                      icon: Icons.storefront_outlined,
                      child: _channelSales.isEmpty
                          ? const Text('No portal sales recorded yet.')
                          : Column(
                              children: _channelSales.map((e) {
                                final pct = totalSold > 0 ? (e.value * 100 / totalSold).toStringAsFixed(1) : '0';
                                return AppStatRow(label: e.key, value: '${e.value} pcs ($pct%)');
                              }).toList(),
                            ),
                    ),
                    AppSectionCard(
                      title: 'Size Demand Ratio',
                      icon: Icons.straighten_outlined,
                      child: _sizeBreakdown.isEmpty
                          ? const Text('No size sales data yet.')
                          : Column(
                              children: _sizeBreakdown.take(8).map((e) {
                                final pct = totalSold > 0 ? (e.value * 100 / totalSold).toStringAsFixed(1) : '0';
                                return AppStatRow(label: 'Size ${e.key}', value: '${e.value} pcs ($pct%)');
                              }).toList(),
                            ),
                    ),
                    AppSectionCard(
                      title: 'Top 10 Selling Designs',
                      icon: Icons.emoji_events_outlined,
                      child: _topDesigns.isEmpty
                          ? const Text('No sales data yet.')
                          : Column(
                              children: _topDesigns
                                  .map((e) => AppStatRow(label: e.key, value: '${e.value} pcs'))
                                  .toList(),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppSectionCard(
                  title: 'Auto-Reorder List (${reorderRows.length} SKUs)',
                  icon: Icons.assignment_outlined,
                  child: reorderRows.isEmpty
                      ? const Text('All SKUs have healthy stock coverage!')
                      : AppDataTable(
                          columns: const ['SKU', 'Office Stock', 'Avg Sale/Day', 'Lead Days', 'Silai+EMB Pend', 'Order Qty'],
                          rows: reorderRows.map((r) {
                            return [
                              Text(r.sku.skuCode, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text('${r.officeInventory}'),
                              Text(r.avgSalePerDay.toStringAsFixed(2)),
                              Text('${r.leadDays}d'),
                              Text('${r.silaiPending + r.embPending}'),
                              AppStatusBadge(
                                label: '+${r.productionRequirement.ceil()} pcs',
                                tone: AppStatusTone.danger,
                              ),
                            ];
                          }).toList(),
                        ),
                ),
              ],
            ),
    );
  }
}
