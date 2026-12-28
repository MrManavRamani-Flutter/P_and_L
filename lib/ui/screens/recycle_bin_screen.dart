import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../widgets/widgets.dart';

/// Recycle Bin screen — safely restore ANY soft-deleted Part 1 record:
/// SKUs, Fresh/Return Inward, Outward Portal Sales, Silai Programs & EMB Challans.
class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});

  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  final _repo = StockRepository();
  List<SkuItem> _skus = [];
  List<StockMovement> _movements = [];
  List<PortalSale> _sales = [];
  List<SilaiProgram> _silai = [];
  List<EmbProgram> _emb = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final skus = await _repo.getDeletedSkus();
      final movs = await _repo.getDeletedMovements();
      final sales = await _repo.getDeletedSales();
      final silai = await _repo.getDeletedSilaiPrograms();
      final emb = await _repo.getDeletedEmbPrograms();
      if (!mounted) return;
      setState(() {
        _skus = skus;
        _movements = movs;
        _sales = sales;
        _silai = silai;
        _emb = emb;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppSnackbar.error(context, 'Failed to load Recycle Bin: $e');
    }
  }

  Future<void> _restore({
    required String table,
    required String idColumn,
    required String idValue,
    required String label,
  }) async {
    await _repo.restoreRecord(table: table, idColumn: idColumn, idValue: idValue);
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'Restored "$label" successfully!');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final total = _skus.length + _movements.length + _sales.length + _silai.length + _emb.length;

    return AppPageContainer(
      title: 'Recycle Bin',
      subtitle: 'Restore deleted SKUs, Inward, Outward Sales, Silai & EMB anytime',
      maxWidth: 1600,
      onRefresh: _load,
      actions: [
        AppStatusBadge(
          label: '$total items',
          tone: total == 0 ? AppStatusTone.success : AppStatusTone.warning,
          icon: Icons.restore_from_trash_outlined,
        ),
        AppSecondaryButton(label: AppStrings.refresh, icon: Icons.refresh, onPressed: _load),
      ],
      children: [
        if (total == 0)
          const AppEmptyState(
            icon: Icons.delete_sweep_outlined,
            title: 'Recycle Bin Is Empty',
            message: 'Deleted SKUs, Inward/Outward entries, Silai & EMB programs appear here so you can restore them anytime.',
          )
        else ...[
          if (_skus.isNotEmpty) ...[
            AppSectionCard(
              title: 'Deleted SKUs (${_skus.length})',
              icon: Icons.inventory_2_outlined,
              child: AppDataTable(
                columns: const ['SKU', 'Style', 'Size', 'Opening\nStock', 'Action'],
                rows: _skus
                    .map((s) => [
                          Text(s.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(s.styleCode),
                          Text(s.size),
                          Text('${s.openingStock}'),
                          AppPrimaryButton(
                            label: 'Restore',
                            icon: Icons.restore,
                            onPressed: () => _restore(
                              table: SkuItem.tableName,
                              idColumn: SkuItem.colUuid,
                              idValue: s.skuUuid,
                              label: s.skuCode,
                            ),
                          ),
                        ])
                    .toList(),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (_movements.isNotEmpty) ...[
            AppSectionCard(
              title: 'Deleted Inward Entries (${_movements.length})',
              icon: Icons.move_to_inbox_outlined,
              child: AppDataTable(
                columns: const ['Date', 'Type', 'SKU', 'Quantity', 'Action'],
                rows: _movements
                    .map((m) => [
                          Text(m.movementDate),
                          AppStatusBadge(
                            label: m.movementType == 'fresh_inward' ? 'FRESH' : 'RETURN',
                            tone: AppStatusTone.info,
                          ),
                          Text(m.skuCode),
                          Text('${m.qty}'),
                          AppPrimaryButton(
                            label: 'Restore',
                            icon: Icons.restore,
                            onPressed: () => _restore(
                              table: StockMovement.tableName,
                              idColumn: 'movement_uuid',
                              idValue: m.movementUuid,
                              label: m.skuCode,
                            ),
                          ),
                        ])
                    .toList(),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (_sales.isNotEmpty) ...[
            AppSectionCard(
              title: 'Deleted Outward Portal Sales (${_sales.length})',
              icon: Icons.shopping_bag_outlined,
              child: AppDataTable(
                columns: const ['Date', 'SKU', 'Channel', 'Quantity', 'Action'],
                rows: _sales
                    .map((s) => [
                          Text(s.saleDate),
                          Text(s.skuCode),
                          AppStatusBadge(label: s.channel, tone: AppStatusTone.info),
                          Text('${s.qty}'),
                          AppPrimaryButton(
                            label: 'Restore',
                            icon: Icons.restore,
                            onPressed: () => _restore(
                              table: PortalSale.tableName,
                              idColumn: 'sale_uuid',
                              idValue: s.saleUuid,
                              label: '${s.skuCode} (${s.channel})',
                            ),
                          ),
                        ])
                    .toList(),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (_silai.isNotEmpty) ...[
            AppSectionCard(
              title: 'Deleted Silai Programs (${_silai.length})',
              icon: Icons.content_cut_outlined,
              child: AppDataTable(
                columns: const ['PRO\nDate', 'Party\nName', 'SKU', 'Qty', 'Action'],
                rows: _silai
                    .map((p) => [
                          Text(p.proDate),
                          Text(p.partyName),
                          Text(p.skuCode),
                          Text('${p.qty}'),
                          AppPrimaryButton(
                            label: 'Restore',
                            icon: Icons.restore,
                            onPressed: () => _restore(
                              table: SilaiProgram.tableName,
                              idColumn: 'silai_uuid',
                              idValue: p.silaiUuid,
                              label: '${p.skuCode} (${p.partyName})',
                            ),
                          ),
                        ])
                    .toList(),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (_emb.isNotEmpty)
            AppSectionCard(
              title: 'Deleted EMB Challans (${_emb.length})',
              icon: Icons.auto_awesome_outlined,
              child: AppDataTable(
                columns: const ['Issue\nDate', 'Challan', 'SKU', 'Issued', 'Action'],
                rows: _emb
                    .map((e) => [
                          Text(e.issueDate),
                          Text(e.issueChallanNo),
                          Text(e.skuCode),
                          Text('${e.issueQty}'),
                          AppPrimaryButton(
                            label: 'Restore',
                            icon: Icons.restore,
                            onPressed: () => _restore(
                              table: EmbProgram.tableName,
                              idColumn: 'emb_uuid',
                              idValue: e.embUuid,
                              label: '${e.skuCode} (${e.issueChallanNo})',
                            ),
                          ),
                        ])
                    .toList(),
              ),
            ),
        ],
      ],
    );
  }
}
