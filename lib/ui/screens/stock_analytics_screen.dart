import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/pdf_challan_service.dart';
import '../widgets/channel_badge_icon.dart';
import '../widgets/widgets.dart';

/// Portal Channel Breakdown (with branded icons & visual share bars) +
/// Size Ratio (`S/M/L/XL/XXL`) + Top-10 Designs +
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
  List<({String sku, String design, int qty, double rateRs, double revenueRs})> _last30TopSkus = [];
  int _last30TotalSold = 0;
  String _last30WindowLabel = 'Last 30 Days';
  List<({String sku, String design, int qty, String topReason})> _topReturnedSkus = [];
  List<MapEntry<String, int>> _returnReasons = [];
  int _totalReturnedPcs = 0;
  DatePeriodSelection _period = DatePeriodSelection.fromPreset(DatePeriodPreset.last30Days);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final hasRange = _period.startIso != null && _period.endIso != null;
    final whereClause = hasRange
        ? 'WHERE is_deleted = 0 AND sale_date >= ? AND sale_date <= ?'
        : 'WHERE is_deleted = 0';
    final whereArgs = hasRange ? [_period.startIso!, _period.endIso!] : const <Object?>[];

    final chRows = await db.rawQuery(
      'SELECT channel, COALESCE(SUM(qty), 0) AS total FROM portal_sales '
      '$whereClause GROUP BY channel ORDER BY total DESC',
      whereArgs,
    );
    final skuSalesRows = await db.rawQuery(
      'SELECT sku_code, COALESCE(SUM(qty), 0) AS total FROM portal_sales '
      '$whereClause GROUP BY sku_code ORDER BY total DESC',
      whereArgs,
    );

    // Merge case-variants like "aumira.in" & "Aumira.in" cleanly
    final chMerged = <String, int>{};
    for (final r in chRows) {
      final raw = '${r['channel'] ?? 'Offline'}'.trim();
      final qty = (r['total'] as num?)?.toInt() ?? 0;
      if (qty <= 0) continue;
      final label = _prettyChannelName(raw);
      chMerged[label] = (chMerged[label] ?? 0) + qty;
    }
    final chList = chMerged.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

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

    // Top Selling Products — Figure Wise for active period
    final priceBySku = <String, double>{
      for (final r in widget.rows)
        r.sku.skuCode.toUpperCase(): MoneyUtils.paiseToRupees(r.sku.price2026Paise),
    };
    final last30List = <({String sku, String design, int qty, double rateRs, double revenueRs})>[];
    int last30Sum = 0;
    for (final r in skuSalesRows) {
      final sku = '${r['sku_code'] ?? ''}'.trim().toUpperCase();
      final qty = (r['total'] as num?)?.toInt() ?? 0;
      if (sku.isEmpty || qty <= 0) continue;
      last30Sum += qty;
      final parts = sku.split('-');
      final design = parts.length > 1 ? parts.sublist(0, parts.length - 1).join('-') : sku;
      final rateRs = priceBySku[sku] ?? 0;
      last30List.add((
        sku: sku,
        design: design,
        qty: qty,
        rateRs: rateRs,
        revenueRs: rateRs * qty,
      ));
    }

    // Product Returns & Reason Analysis (stock_movements where movement_type = 'return_inward')
    final retWhere = hasRange
        ? "WHERE is_deleted = 0 AND movement_type = 'return_inward' AND movement_date >= ? AND movement_date <= ?"
        : "WHERE is_deleted = 0 AND movement_type = 'return_inward'";
    final retRows = await db.rawQuery(
      'SELECT sku_code, qty, notes FROM stock_movements $retWhere',
      whereArgs,
    );
    final retBySku = <String, int>{};
    final retReasonBySku = <String, Map<String, int>>{};
    final retReasonTotals = <String, int>{};
    int retSum = 0;
    for (final r in retRows) {
      final sku = '${r['sku_code'] ?? ''}'.trim().toUpperCase();
      final qty = (r['qty'] as num?)?.toInt() ?? 0;
      if (sku.isEmpty || qty <= 0) continue;
      retSum += qty;
      retBySku[sku] = (retBySku[sku] ?? 0) + qty;
      final rawNote = '${r['notes'] ?? ''}'.trim();
      final reason = rawNote.isEmpty ? 'Customer / General Return' : rawNote;
      retReasonTotals[reason] = (retReasonTotals[reason] ?? 0) + qty;
      final skuReasons = retReasonBySku.putIfAbsent(sku, () => <String, int>{});
      skuReasons[reason] = (skuReasons[reason] ?? 0) + qty;
    }
    final retSkuList = retBySku.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final topRetList = retSkuList.take(20).map((e) {
      final parts = e.key.split('-');
      final design = parts.length > 1 ? parts.sublist(0, parts.length - 1).join('-') : e.key;
      final rMap = retReasonBySku[e.key] ?? const <String, int>{};
      final topReason = rMap.isEmpty
          ? '—'
          : (rMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      return (sku: e.key, design: design, qty: e.value, topReason: topReason);
    }).toList();
    final reasonList = retReasonTotals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    if (!mounted) return;
    setState(() {
      _channelSales = chList;
      _topDesigns = designsSorted.take(10).toList();
      _sizeBreakdown = sizesSorted;
      _last30TopSkus = last30List.take(25).toList();
      _last30TotalSold = last30Sum;
      _last30WindowLabel = _period.label;
      _topReturnedSkus = topRetList;
      _returnReasons = reasonList;
      _totalReturnedPcs = retSum;
      _loading = false;
    });
  }

  static String _prettyChannelName(String raw) {
    final l = raw.trim().toLowerCase();
    if (l.contains('amazon')) return 'Amazon';
    if (l.contains('flipkart')) return 'Flipkart';
    if (l.contains('meesho')) return 'Meesho';
    if (l.contains('myntra')) return 'Myntra';
    if (l.contains('ajio')) return 'Ajio';
    if (l.contains('coco')) return 'Coco Blue';
    if (l.contains('ommavtar')) return 'Ommavtar.com';
    if (l.contains('aumira')) return 'Aumira.in';
    if (l.contains('offline')) return 'Offline';
    if (l.contains('extra')) return 'Extra';
    return raw.isEmpty ? 'Offline' : raw;
  }

  static ({IconData icon, Color color}) _channelStyle(String name) {
    final l = name.toLowerCase();
    if (l.contains('amazon')) return (icon: Icons.shopping_cart_outlined, color: const Color(0xFFF59E0B));
    if (l.contains('flipkart')) return (icon: Icons.local_mall_outlined, color: const Color(0xFF3B82F6));
    if (l.contains('meesho')) return (icon: Icons.storefront_outlined, color: const Color(0xFFEC4899));
    if (l.contains('myntra')) return (icon: Icons.checkroom_outlined, color: const Color(0xFFF43F5E));
    if (l.contains('ajio')) return (icon: Icons.style_outlined, color: const Color(0xFF14B8A6));
    if (l.contains('coco')) return (icon: Icons.shopping_bag_outlined, color: const Color(0xFF06B6D4));
    if (l.contains('ommavtar') || l.contains('aumira')) {
      return (icon: Icons.language_outlined, color: const Color(0xFF8B5CF6));
    }
    if (l.contains('offline')) return (icon: Icons.store_outlined, color: AppColors.profit);
    return (icon: Icons.sell_outlined, color: AppColors.info);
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
                        context: context,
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
                AppDatePeriodFilterBar(
                  selection: _period,
                  onChanged: (next) {
                    setState(() {
                      _period = next;
                      _loading = true;
                    });
                    _load();
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                ResponsiveGrid(
                  minItemWidth: 200,
                  maxColumns: 4,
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
                      title: 'Product Returns',
                      value: '$_totalReturnedPcs pcs',
                      subtitle: totalSold > 0
                          ? 'Return Rate: ${((_totalReturnedPcs / totalSold) * 100).toStringAsFixed(1)}%'
                          : '${_topReturnedSkus.length} SKUs returned',
                      accentColor: _totalReturnedPcs > 0 ? AppColors.warning : AppColors.profit,
                      icon: Icons.assignment_return_outlined,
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
                      title: 'Channel-Wise Portal Sales',
                      icon: Icons.storefront_outlined,
                      child: _channelSales.isEmpty
                          ? const Text('No portal sales recorded yet.')
                          : Column(
                              children: _channelSales.map((e) {
                                final style = _channelStyle(e.key);
                                final ratio = totalSold > 0 ? (e.value / totalSold).clamp(0.0, 1.0) : 0.0;
                                final pct = (ratio * 100).toStringAsFixed(1);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          ChannelBadgeIcon(channel: e.key, size: 30),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              e.key,
                                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                            ),
                                          ),
                                          Text(
                                            '${e.value} pcs ($pct%)',
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: ratio,
                                          minHeight: 7,
                                          backgroundColor: style.color.withValues(alpha: 0.12),
                                          valueColor: AlwaysStoppedAnimation<Color>(style.color),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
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
                                final ratio = totalSold > 0 ? (e.value / totalSold).clamp(0.0, 1.0) : 0.0;
                                final pct = (ratio * 100).toStringAsFixed(1);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppColors.info.withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              e.key,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.info,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(4),
                                              child: LinearProgressIndicator(
                                                value: ratio,
                                                minHeight: 7,
                                                backgroundColor: AppColors.info.withValues(alpha: 0.12),
                                                valueColor: const AlwaysStoppedAnimation<Color>(AppColors.info),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '${e.value} ($pct%)',
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    AppSectionCard(
                      title: 'Top 10 Selling Designs',
                      icon: Icons.emoji_events_outlined,
                      child: _topDesigns.isEmpty
                          ? const Text('No sales data yet.')
                          : Column(
                              children: _topDesigns.asMap().entries.map((entry) {
                                final rank = entry.key + 1;
                                final e = entry.value;
                                final badgeColor = rank == 1
                                    ? const Color(0xFFF59E0B)
                                    : rank == 2
                                        ? const Color(0xFF94A3B8)
                                        : rank == 3
                                            ? const Color(0xFFD97706)
                                            : AppColors.info;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 11,
                                        backgroundColor: badgeColor.withValues(alpha: 0.18),
                                        child: Text(
                                          '$rank',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: badgeColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          e.key,
                                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                                        ),
                                      ),
                                      AppStatusBadge(
                                        label: '${e.value} pcs',
                                        tone: rank <= 3 ? AppStatusTone.success : AppStatusTone.info,
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AppSectionCard(
                  title: 'Top Selling Products — Figure Wise ($_last30TotalSold pcs)',
                  subtitle: 'Period: $_last30WindowLabel • Top ${_last30TopSkus.length} SKUs by quantity & revenue',
                  icon: Icons.trending_up_outlined,
                  child: _last30TopSkus.isEmpty
                      ? const Text('No sales found in the last 30 days.')
                      : AppDataTable(
                          columns: const [
                            'Rank',
                            'SKU Code',
                            'Design',
                            'Last 30d Qty',
                            'Share %',
                            'Rate (₹)',
                            'Est. Revenue (₹)',
                          ],
                          rows: _last30TopSkus.asMap().entries.map((entry) {
                            final rank = entry.key + 1;
                            final item = entry.value;
                            final share = _last30TotalSold > 0
                                ? '${((item.qty / _last30TotalSold) * 100).toStringAsFixed(1)}%'
                                : '0%';
                            return [
                              AppStatusBadge(
                                label: '#$rank',
                                tone: rank <= 3 ? AppStatusTone.success : AppStatusTone.info,
                              ),
                              Text(item.sku, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(item.design),
                              Text('${item.qty} pcs', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(share),
                              Text(item.rateRs > 0 ? '₹${item.rateRs.toStringAsFixed(0)}' : '—'),
                              Text(
                                item.revenueRs > 0 ? '₹${item.revenueRs.toStringAsFixed(0)}' : '—',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ];
                          }).toList(),
                        ),
                ),
                const SizedBox(height: AppSpacing.lg),
                ResponsiveGrid(
                  minItemWidth: 340,
                  maxColumns: 2,
                  children: [
                    AppSectionCard(
                      title: 'Return Reasons Breakdown ($_totalReturnedPcs pcs)',
                      subtitle: 'Kyun return aa rahe hain (${_period.label})',
                      icon: Icons.help_outline,
                      child: _returnReasons.isEmpty
                          ? const Text('No product returns recorded in this period.')
                          : Column(
                              children: _returnReasons.take(10).map((e) {
                                final ratio = _totalReturnedPcs > 0
                                    ? (e.value / _totalReturnedPcs).clamp(0.0, 1.0)
                                    : 0.0;
                                final pct = (ratio * 100).toStringAsFixed(1);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              e.key,
                                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Text(
                                            '${e.value} pcs ($pct%)',
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: ratio,
                                          minHeight: 7,
                                          backgroundColor: AppColors.warning.withValues(alpha: 0.14),
                                          valueColor: const AlwaysStoppedAnimation<Color>(AppColors.warning),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    AppSectionCard(
                      title: 'Top Returned Products — Figure Wise',
                      subtitle: 'Kaunse SKUs sabse zyada return ho rahe hain',
                      icon: Icons.assignment_return_outlined,
                      child: _topReturnedSkus.isEmpty
                          ? const Text('No returned products in this period.')
                          : AppDataTable(
                              columns: const ['Rank', 'SKU Code', 'Design', 'Returned Qty', 'Share %', 'Reason / Notes'],
                              rows: _topReturnedSkus.asMap().entries.map((entry) {
                                final rank = entry.key + 1;
                                final item = entry.value;
                                final share = _totalReturnedPcs > 0
                                    ? '${((item.qty / _totalReturnedPcs) * 100).toStringAsFixed(1)}%'
                                    : '0%';
                                return [
                                  AppStatusBadge(
                                    label: '#$rank',
                                    tone: rank <= 3 ? AppStatusTone.warning : AppStatusTone.neutral,
                                  ),
                                  Text(item.sku, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(item.design),
                                  Text('${item.qty} pcs', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(share),
                                  Text(item.topReason),
                                ];
                              }).toList(),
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
