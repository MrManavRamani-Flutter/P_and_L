import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

/// Complete SKU Ledger viewer — shows every transaction affecting one SKU:
/// Opening Stock, Fresh Inward, Return Inward, Portal Sales, Silai & EMB.
class SkuLedgerScreen extends StatefulWidget {
  final InventorySummaryRow summary;

  const SkuLedgerScreen({super.key, required this.summary});

  @override
  State<SkuLedgerScreen> createState() => _SkuLedgerScreenState();
}

class _SkuLedgerScreenState extends State<SkuLedgerScreen> {
  List<List<String>> _allLedgerRows = [];
  int _computedFinalBalance = 0;
  String _dateFilter = 'All';
  List<SilaiProgram> _silai = [];
  List<EmbProgram> _emb = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await AppDatabase.instance.database;
    final code = widget.summary.sku.skuCode;

    final movs = await db.query(
      StockMovement.tableName,
      where: 'is_deleted = 0 AND sku_code = ?',
      whereArgs: [code],
    );
    final sales = await db.query(
      PortalSale.tableName,
      where: 'is_deleted = 0 AND sku_code = ?',
      whereArgs: [code],
    );
    final silaiRows = await db.query(
      SilaiProgram.tableName,
      where: 'is_deleted = 0 AND sku_code = ?',
      whereArgs: [code],
      orderBy: 'pro_date DESC',
    );
    final embRows = await db.query(
      EmbProgram.tableName,
      where: 'is_deleted = 0 AND sku_code = ?',
      whereArgs: [code],
      orderBy: 'issue_date DESC',
    );

    final events = <Map<String, dynamic>>[];
    for (final r in movs) {
      final m = StockMovement.fromMap(r);
      events.add({
        'date': m.movementDate,
        'type': m.movementType == 'fresh_inward' ? 'FRESH INWARD' : 'RETURN INWARD',
        'detail': m.notes ?? 'Stock received',
        'in': m.qty,
        'out': 0,
      });
    }
    for (final r in sales) {
      final s = PortalSale.fromMap(r);
      events.add({
        'date': s.saleDate,
        'type': 'PORTAL SALE',
        'detail': s.channel,
        'in': 0,
        'out': s.qty,
      });
    }
    events.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));

    int running = widget.summary.sku.openingStock;
    final ledger = <List<String>>[
      ['Opening', 'OPENING STOCK', 'Initial balance', '${widget.summary.sku.openingStock}', '0', '$running'],
    ];
    for (final ev in events) {
      final inQ = ev['in'] as int;
      final outQ = ev['out'] as int;
      running += inQ - outQ;
      ledger.add([
        ev['date'] as String,
        ev['type'] as String,
        ev['detail'] as String,
        inQ > 0 ? '+$inQ' : '—',
        outQ > 0 ? '-$outQ' : '—',
        '$running',
      ]);
    }

    if (!mounted) return;
    setState(() {
      _allLedgerRows = ledger;
      _computedFinalBalance = running;
      _silai = silaiRows.map(SilaiProgram.fromMap).toList();
      _emb = embRows.map(EmbProgram.fromMap).toList();
      _loading = false;
    });
  }

  List<List<String>> get _filteredLedgerRows {
    if (_dateFilter == 'All') return _allLedgerRows;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _allLedgerRows.where((row) {
      final dateStr = row[0];
      if (dateStr == 'Opening') return _dateFilter == 'All';
      final dt = DateTime.tryParse(dateStr);
      if (dt == null) return true;
      final d = DateTime(dt.year, dt.month, dt.day);
      return switch (_dateFilter) {
        'Today' => d == today,
        '7D' => !d.isBefore(today.subtract(const Duration(days: 6))),
        'This Month' => d.year == now.year && d.month == now.month,
        _ => true,
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.summary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: Text('SKU Ledger — ${r.sku.skuCode}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AppPageContainer(
              title: r.sku.skuCode,
              subtitle: 'Complete Stock, Inward, Sales, Silai & EMB Ledger',
              children: [
                ResponsiveGrid(
                  minItemWidth: 190,
                  maxColumns: 4,
                  children: [
                    SummaryCard(
                      title: 'Office Stock',
                      value: '${r.officeInventory}',
                      accentColor: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
                      icon: Icons.inventory_2_outlined,
                    ),
                    SummaryCard(
                      title: 'Last 30 Days Sale',
                      value: '${r.last30DaysSale}',
                      subtitle: 'Avg ${r.avgSalePerDay.toStringAsFixed(2)}/day',
                      accentColor: isDark ? const Color(0xFFCBD5E1) : AppColors.slateSecondary,
                      icon: Icons.trending_up,
                    ),
                    SummaryCard(
                      title: 'P req. (Reorder)',
                      value: r.productionRequirement.toStringAsFixed(0),
                      subtitle: 'Lead ${r.leadDays} days',
                      accentColor: r.productionRequirement > 0 ? AppColors.loss : AppColors.profit,
                      icon: Icons.warning_amber_rounded,
                    ),
                    SummaryCard(
                      title: 'Valuation 2026',
                      value: MoneyUtils.formatPaise(r.valuation2026Paise),
                      subtitle: '2025: ${MoneyUtils.formatPaise(r.valuation2025Paise)}',
                      accentColor: AppColors.profit,
                      icon: Icons.currency_rupee,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Builder(
                  builder: (ctx) {
                    final filtered = _filteredLedgerRows;
                    final matched = _computedFinalBalance == r.officeInventory;
                    return AppSectionCard(
                      title: 'Chronological Stock Ledger (${filtered.length} rows)',
                      icon: Icons.receipt_long_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ...['All', 'Today', '7D', 'This Month'].map((f) {
                                return ChoiceChip(
                                  label: Text(f),
                                  selected: _dateFilter == f,
                                  onSelected: (_) => setState(() => _dateFilter = f),
                                );
                              }),
                              AppStatusBadge(
                                label: matched
                                    ? 'Ledger Match: $_computedFinalBalance = ${r.officeInventory}'
                                    : 'Check: Ledger $_computedFinalBalance vs Office ${r.officeInventory}',
                                tone: matched ? AppStatusTone.success : AppStatusTone.warning,
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          AppDataTable(
                            columnSpacing: 16,
                            horizontalMargin: 14,
                            columns: const ['Date', 'Type', 'Channel /\nNote', 'Inward\n(+)', 'Outward\n(−)', 'Balance\nAfter'],
                            rows: filtered
                                .map((row) => row.map((c) => Text(c, softWrap: true)).toList())
                                .toList(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (_silai.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  AppSectionCard(
                    title: 'Silai Programs (${_silai.length})',
                    icon: Icons.content_cut_outlined,
                    child: AppDataTable(
                      columns: const ['PRO Date', 'PRO No.', 'Party', 'Priority', 'Qty'],
                      rows: _silai
                          .map((p) => [
                                Text(p.proDate),
                                Text(p.proNo),
                                Text(p.partyName),
                                AppStatusBadge(label: p.priority, tone: AppStatusTone.info),
                                Text('${p.qty}'),
                              ])
                          .toList(),
                    ),
                  ),
                ],
                if (_emb.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  AppSectionCard(
                    title: 'EMB Programs (${_emb.length})',
                    icon: Icons.auto_awesome_outlined,
                    child: AppDataTable(
                      columnSpacing: 16,
                      horizontalMargin: 14,
                      columns: const ['Issue\nDate', 'Challan\nNo.', 'Part', 'Issue\nPiece', 'Received\nPiece', 'Pending\nPiece', 'Days', 'Status'],
                      rows: _emb.map((e) {
                        final dt = DateTime.tryParse(e.issueDate) ?? DateTime.now();
                        return [
                          Text(e.issueDate),
                          Text(e.issueChallanNo),
                          Text(e.part),
                          Text('${e.issueQty}'),
                          Text('${e.receivedQty}'),
                          Text('${e.pendingQty}'),
                          Text('${InventoryFormulas.exactDaysElapsed(dt)}d'),
                          AppStatusBadge(
                            label: e.status,
                            tone: e.status == 'DONE' ? AppStatusTone.success : AppStatusTone.warning,
                          ),
                        ];
                      }).toList(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

