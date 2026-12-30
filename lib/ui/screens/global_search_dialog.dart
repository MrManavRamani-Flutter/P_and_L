import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/database/app_database.dart';
import '../../services/production/checking_press_service.dart';
import '../../services/production/party_khata_service.dart';

class GlobalSearchResult {
  final String category; // SKU | Silai | EMB | Checking/Press | Khata
  final String title;
  final String subtitle;
  final int targetTabIndex;

  const GlobalSearchResult({
    required this.category,
    required this.title,
    required this.subtitle,
    required this.targetTabIndex,
  });
}

/// Instant Global Quick Search across SKUs, Silai, EMB, Checking/Press & Khata.
class GlobalSearchDialog extends StatefulWidget {
  final ValueChanged<int> onNavigateToTab;

  const GlobalSearchDialog({super.key, required this.onNavigateToTab});

  @override
  State<GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<GlobalSearchDialog> {
  final _ctrl = TextEditingController();
  List<GlobalSearchResult> _results = [];
  bool _searching = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    final like = '%$q%';
    final db = await AppDatabase.instance.database;
    final out = <GlobalSearchResult>[];

    final skus = await db.query(
      'skus',
      where: 'is_deleted = 0 AND sku_code LIKE ?',
      whereArgs: [like],
      limit: 12,
    );
    for (final r in skus) {
      out.add(GlobalSearchResult(
        category: 'SKU',
        title: '${r['sku_code']}',
        subtitle: 'Opening: ${r['opening_stock']} • 2026 Rate: ₹${((r['price_2026_paise'] as num?)?.toInt() ?? 0) ~/ 100}',
        targetTabIndex: 0,
      ));
    }

    final silai = await db.query(
      'silai_programs',
      where: 'is_deleted = 0 AND (sku_code LIKE ? OR party_name LIKE ? OR pro_no LIKE ?)',
      whereArgs: [like, like, like],
      limit: 10,
    );
    for (final r in silai) {
      out.add(GlobalSearchResult(
        category: 'Silai',
        title: '${r['sku_code']} (PRO #${r['pro_no']})',
        subtitle: 'Party: ${r['party_name']} • Given: ${r['qty']} pcs',
        targetTabIndex: 2,
      ));
    }

    final emb = await db.query(
      'emb_programs',
      where: 'is_deleted = 0 AND (sku_code LIKE ? OR issue_challan_no LIKE ? OR colour LIKE ?)',
      whereArgs: [like, like, like],
      limit: 10,
    );
    for (final r in emb) {
      out.add(GlobalSearchResult(
        category: 'EMB',
        title: '${r['sku_code']} (Ch #${r['issue_challan_no']})',
        subtitle: 'Issued: ${r['issue_qty']} • Recd: ${r['received_qty']}',
        targetTabIndex: 3,
      ));
    }

    try {
      final cp = await db.query(
        CheckingPressService.tableName,
        where: 'is_deleted = 0 AND (sku_code LIKE ? OR party_name LIKE ? OR challan_no LIKE ?)',
        whereArgs: [like, like, like],
        limit: 8,
      );
      for (final r in cp) {
        out.add(GlobalSearchResult(
          category: '${r['stage']}',
          title: '${r['sku_code']} (Ch #${r['challan_no']})',
          subtitle: 'Party: ${r['party_name']} • Total: ${r['total_qty']} pcs',
          targetTabIndex: 4,
        ));
      }
    } catch (_) {}

    try {
      final kh = await db.query(
        PartyKhataService.tableName,
        where: 'is_deleted = 0 AND (party_name LIKE ? OR notes LIKE ?)',
        whereArgs: [like, like],
        limit: 8,
      );
      for (final r in kh) {
        out.add(GlobalSearchResult(
          category: 'Khata',
          title: '${r['party_name']} (${r['category']})',
          subtitle: 'Bill: ₹${((r['bill_paise'] as num?)?.toInt() ?? 0) ~/ 100} • Paid: ₹${((r['paid_paise'] as num?)?.toInt() ?? 0) ~/ 100}',
          targetTabIndex: 4,
        ));
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _results = out;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quick Search (SKU, Party, Challan, PRO)'),
      content: SizedBox(
        width: 560,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Type SKU (e.g. OM-1018), Party (HARDIK), or Challan #...',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: _search,
            ),
            const SizedBox(height: 12),
            if (_searching) const LinearProgressIndicator(minHeight: 3),
            Expanded(
              child: _results.isEmpty
                  ? Center(
                      child: Text(
                        _ctrl.text.trim().isEmpty
                            ? 'Search across Stock, Silai, EMB, Checking/Press & Khata.'
                            : 'No matching records found.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (ctx, i) {
                        final r = _results[i];
                        return ListTile(
                          dense: true,
                          leading: Chip(
                            label: Text(r.category, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            backgroundColor: AppColors.info.withValues(alpha: 0.14),
                          ),
                          title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(r.subtitle),
                          trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onNavigateToTab(r.targetTabIndex);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}
