import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/inventory/sku_photo_service.dart';
import '../widgets/widgets.dart';
import 'sku_ledger_screen.dart';
import 'stock_analytics_screen.dart';

enum _StockFilter { all, outOfStock, lowStock, requirement, silaiPending, embPending }

/// Clean, compact Inventory Master screen matching the conditional highlighting
/// of `OM MAVTAR STOCK` Google Sheet — zero horizontal scroll on desktop!
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _repo = StockRepository();
  List<InventorySummaryRow> _rows = [];
  Set<String> _skusWithPhoto = {};
  bool _loading = true;
  _StockFilter _filter = _StockFilter.all;
  String _sizeFilter = 'All';
  String _designFilter = 'All';
  String _extraFilter = 'All'; // All | healthy | negative | zero_rate | with_photo | no_photo
  String _sortBy = 'sku_asc'; // sku_asc | stock_desc | stock_asc | sale30_desc | preq_desc | age_desc
  bool _onlyHighAge = false;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await _repo.getInventoryDashboard();
    final photoSkus = await SkuPhotoService.instance.listSkusWithPhotos();
    if (!mounted) return;
    setState(() {
      _rows = data;
      _skusWithPhoto = photoSkus;
      _loading = false;
    });
  }

  /// Compact colored pill mimicking Google Sheet conditional formatting.
  /// 100% crisp in BOTH Light Mode and Dark Mode.
  Widget _cellPill(String text, Color fg, Color lightBg, {bool bold = true}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveFg = isDark
        ? (fg == AppColors.loss
            ? const Color(0xFFFCA5A5)
            : fg == AppColors.warning
                ? const Color(0xFFFCD34D)
                : fg == AppColors.profit
                    ? const Color(0xFF6EE7B7)
                    : fg)
        : fg;
    final effectiveBg = isDark ? fg.withValues(alpha: 0.22) : lightBg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: effectiveFg.withValues(alpha: 0.32)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          color: effectiveFg,
        ),
      ),
    );
  }

  Widget _stockCell(int stock) {
    if (stock <= 0) {
      return _cellPill('$stock', AppColors.loss, AppColors.lossBg);
    }
    if (stock <= 3) {
      return _cellPill('$stock', AppColors.warning, AppColors.warningBg);
    }
    return _cellPill('$stock', AppColors.profit, AppColors.profitBg);
  }

  Widget _ageCell(int? ageDays, double avgSale) {
    if (ageDays == null) return const Text('—', style: TextStyle(color: AppColors.textMuted));
    if (avgSale > 0 && ageDays <= 15) {
      return _cellPill('${ageDays}d', AppColors.loss, AppColors.lossBg);
    }
    if (ageDays <= 45) {
      return _cellPill('${ageDays}d', AppColors.warning, AppColors.warningBg);
    }
    if (ageDays >= 90) {
      return _cellPill('${ageDays}d', AppColors.profit, AppColors.profitBg);
    }
    return Text('${ageDays}d');
  }

  Widget _pReqCell(double pReq) {
    if (pReq > 0) {
      // Never show "0" inside a red reorder pill (e.g. 0.4 -> 1).
      final label = '${pReq.ceil()}';
      return _cellPill(label, AppColors.loss, AppColors.lossBg);
    }
    if (pReq.round() == 0) {
      return _cellPill('0', AppColors.warning, AppColors.warningBg);
    }
    return _cellPill(pReq.toStringAsFixed(0), AppColors.profit, AppColors.profitBg);
  }

  Widget _pendingCell(int qty) {
    if (qty > 0) {
      return _cellPill('$qty', AppColors.warning, AppColors.warningBg);
    }
    return const Text('0', style: TextStyle(color: AppColors.textMuted));
  }

  Future<void> _openPhotoDialog(String skuCode) async {
    File? photo = await SkuPhotoService.instance.getPhoto(skuCode);
    var version = 0;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Design Photo — $skuCode'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (photo != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => AppPhotoPreviewScreen.show(
                      ctx,
                      imagePath: photo!.path,
                      title: 'Design Photo — $skuCode',
                    ),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            photo!,
                            key: ValueKey('${photo!.path}_$version'),
                            height: 250,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Padding(
                              padding: EdgeInsets.all(20),
                              child: Text('Unable to preview image. Try uploading PNG or JPG.'),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.zoom_in, size: 14, color: Colors.white),
                                SizedBox(width: 4),
                                Text('Tap to Zoom / Drag', style: TextStyle(fontSize: 10.5, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No design photo attached yet for this SKU.'),
                  ),
              ],
            ),
          ),
          actions: [
            if (photo != null)
              TextButton(
                onPressed: () async {
                  await SkuPhotoService.instance.deletePhoto(skuCode);
                  setD(() {
                    photo = null;
                    version++;
                  });
                  if (mounted) {
                    setState(() => _skusWithPhoto.remove(skuCode.trim().toUpperCase()));
                  }
                },
                child: const Text('Remove', style: TextStyle(color: AppColors.loss)),
              ),
            TextButton(
              onPressed: () async {
                try {
                  final picked = await openFile(
                    acceptedTypeGroups: const [
                      XTypeGroup(label: 'Images', extensions: ['png', 'jpg', 'jpeg', 'webp']),
                    ],
                  );
                  if (picked == null || !ctx.mounted) return;
                  final cropped = await AppPhotoCropRotateDialog.show(
                    ctx,
                    sourcePath: picked.path,
                    outputDir: Directory.systemTemp.path,
                  );
                  if (cropped == null) return;
                  final saved = await SkuPhotoService.instance.savePhotoFromXFile(
                    skuCode,
                    XFile(cropped),
                  );
                  setD(() {
                    photo = saved;
                    version++;
                  });
                  if (mounted) {
                    setState(() => _skusWithPhoto.add(skuCode.trim().toUpperCase()));
                    AppSnackbar.success(context, 'Design photo saved for $skuCode!');
                  }
                } catch (e) {
                  if (mounted) AppSnackbar.error(context, '$e');
                }
              },
              child: Text(photo == null ? 'Upload Photo' : 'Change Photo'),
            ),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  Future<void> _showFormulaBreakdown(InventorySummaryRow r) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reqQty = r.productionRequirement > 0 ? r.productionRequirement.ceil() : 0;
    final daysLeftText = r.avgSalePerDay <= 0
        ? 'No recent sales (Safe)'
        : '${r.stockAgeDays ?? 0} days left at ${r.avgSalePerDay.toStringAsFixed(2)} pcs/day';
    final runoutWarning = r.avgSalePerDay > 0 && (r.stockAgeDays ?? 999) < r.leadDays;
    final totalIncoming = r.silaiPending + r.embPending;
    final targetStock = (r.avgSalePerDay * r.leadDays);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.calculate_outlined, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('Calculation Breakdown — ${r.sku.skuCode}')),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _breakdownCard(
                  ctx,
                  title: '1. Office Inventory = ${r.officeInventory} pcs',
                  formula:
                      'Opening (${r.sku.openingStock}) + Fresh Inward (${r.freshInward}) + Return (${r.returnInward}) − Outward Sale (${r.currentMonthOutward}) = ${r.officeInventory} pcs',
                  accent: r.officeInventory <= 0
                      ? AppColors.loss
                      : r.officeInventory <= 3
                          ? AppColors.warning
                          : AppColors.profit,
                ),
                const SizedBox(height: 10),
                _breakdownCard(
                  ctx,
                  title: '2. Stock Runout / Days Left',
                  formula:
                      '$daysLeftText\nTotal Lead Time: ${r.leadDays}d (Fabric ${r.sku.fabricLeadDays}d + Work ${r.sku.workLeadDays}d + Silai ${r.sku.silaiLeadDays}d)',
                  accent: runoutWarning ? AppColors.loss : AppColors.profit,
                  hint: runoutWarning
                      ? '⚠ Stock lead time se pehle khatam ho sakta hai — abhi reorder / program start karein!'
                      : 'Stock filhal lead time cover kar raha hai.',
                ),
                const SizedBox(height: 10),
                _breakdownCard(
                  ctx,
                  title: '3. Production Requirement = ${reqQty > 0 ? "+$reqQty pcs" : "0 pcs"}',
                  formula:
                      'Target (${r.avgSalePerDay.toStringAsFixed(2)}/day × ${r.leadDays}d = ${targetStock.toStringAsFixed(1)}) − (Office ${r.officeInventory} + Silai ${r.silaiPending} + EMB ${r.embPending} = ${r.officeInventory + totalIncoming}) = ${r.productionRequirement.toStringAsFixed(1)}',
                  accent: reqQty > 0 ? AppColors.loss : AppColors.profit,
                  hint: reqQty > 0
                      ? 'Suggested Action: $reqQty pcs ka naya EMB / Silai program start karein.'
                      : 'Abhi naya production order dene ki zarurat nahi hai.',
                ),
                const SizedBox(height: 10),
                _breakdownCard(
                  ctx,
                  title: '4. Valuation (2026 Rate)',
                  formula:
                      'Office (${r.officeInventory}) × ₹${MoneyUtils.paiseToRupees(r.sku.price2026Paise).toStringAsFixed(2)} = ${MoneyUtils.formatPaise(r.valuation2026Paise)}',
                  accent: isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary,
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (reqQty > 0)
            TextButton.icon(
              icon: const Icon(Icons.copy_outlined, size: 16),
              label: const Text('Copy PO Summary'),
              onPressed: () {
                final msg =
                    'PO Requirement — ${r.sku.skuCode}\nSuggested Qty: $reqQty pcs\nCurrent Office Stock: ${r.officeInventory} pcs\nSilai Pending: ${r.silaiPending} | EMB Pending: ${r.embPending}\nLead Time: ${r.leadDays} days';
                Clipboard.setData(ClipboardData(text: msg));
                Navigator.of(ctx).pop();
                AppSnackbar.success(context, 'PO Summary copied for ${r.sku.skuCode}!');
              },
            ),
          TextButton.icon(
            icon: const Icon(Icons.menu_book_outlined, size: 16),
            label: const Text('Open Ledger'),
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => SkuLedgerScreen(summary: r)),
              );
            },
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _breakdownCard(
    BuildContext ctx, {
    required String title,
    required String formula,
    required Color accent,
    String? hint,
  }) {
    final isDark = Theme.of(ctx).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? accent.withValues(alpha: 0.14) : accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: accent)),
          const SizedBox(height: 4),
          Text(formula, style: const TextStyle(fontSize: 12.5, height: 1.4)),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(hint, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: accent)),
          ],
        ],
      ),
    );
  }

  Widget _actionChip(String label, IconData icon, Color color, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark
        ? (color == AppColors.loss
            ? const Color(0xFFFCA5A5)
            : color == AppColors.warning
                ? const Color(0xFFFCD34D)
                : const Color(0xFF93C5FD))
        : color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: fg.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
          ],
        ),
      ),
    );
  }

  Future<void> _openSkuDialog([InventorySummaryRow? existing]) async {
    final skuCtrl = TextEditingController(text: existing?.sku.skuCode ?? '');
    final styleCtrl = TextEditingController(text: existing?.sku.styleCode ?? '');
    final sizeCtrl = TextEditingController(text: existing?.sku.size ?? '');
    final openCtrl = TextEditingController(text: (existing?.sku.openingStock ?? 0).toString());
    final fabCtrl = TextEditingController(text: (existing?.sku.fabricLeadDays ?? 10).toString());
    final workCtrl = TextEditingController(text: (existing?.sku.workLeadDays ?? 10).toString());
    final silaiCtrl = TextEditingController(text: (existing?.sku.silaiLeadDays ?? 10).toString());
    final p25Ctrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(existing?.sku.price2025Paise ?? 0).toStringAsFixed(2),
    );
    final p26Ctrl = TextEditingController(
      text: MoneyUtils.paiseToRupees(existing?.sku.price2026Paise ?? 0).toStringAsFixed(2),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add New SKU' : 'Edit SKU — ${existing.sku.skuCode}'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(controller: skuCtrl, label: 'SKU Code', hint: 'e.g. OM-102-M'),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: styleCtrl, label: 'Style Code')),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: AppTextField(controller: sizeCtrl, label: 'Size', hint: 'M / L / XL')),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: openCtrl, label: 'Opening Stock', keyboardType: TextInputType.number),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: fabCtrl, label: 'Fabric Lead Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: workCtrl, label: 'Work Lead Days', keyboardType: TextInputType.number)),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: AppTextField(controller: silaiCtrl, label: 'Silai Lead Days', keyboardType: TextInputType.number)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: AppTextField(controller: p25Ctrl, label: 'Price 2025 (₹)', keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: AppTextField(controller: p26Ctrl, label: 'Price 2026 (₹)', keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
          AppPrimaryButton(label: 'Save SKU', onPressed: () => Navigator.of(ctx).pop(true)),
        ],
      ),
    );

    if (ok == true && skuCtrl.text.trim().isNotEmpty) {
      final code = skuCtrl.text.trim().toUpperCase();
      final exists = await _repo.skuCodeExists(code, excludeUuid: existing?.sku.skuUuid);
      if (exists) {
        if (mounted) {
          AppSnackbar.warning(context, 'SKU "$code" already exists! Edit the existing row instead.');
        }
      } else {
        await _repo.upsertSku(
          skuUuid: existing?.sku.skuUuid,
          skuCode: code,
          styleCode: styleCtrl.text.trim(),
          size: sizeCtrl.text.trim(),
          openingStock: (int.tryParse(openCtrl.text.trim()) ?? 0).clamp(0, 1000000),
          fabricLeadDays: (int.tryParse(fabCtrl.text.trim()) ?? 10).clamp(0, 365),
          workLeadDays: (int.tryParse(workCtrl.text.trim()) ?? 10).clamp(0, 365),
          silaiLeadDays: (int.tryParse(silaiCtrl.text.trim()) ?? 10).clamp(0, 365),
          price2025Rupees: (double.tryParse(p25Ctrl.text.trim()) ?? 0).clamp(0, 10000000),
          price2026Rupees: (double.tryParse(p26Ctrl.text.trim()) ?? 0).clamp(0, 10000000),
        );
        await _load();
        if (mounted) AppSnackbar.success(context, 'SKU "$code" saved cleanly!');
      }
    }

    skuCtrl.dispose();
    styleCtrl.dispose();
    sizeCtrl.dispose();
    openCtrl.dispose();
    fabCtrl.dispose();
    workCtrl.dispose();
    silaiCtrl.dispose();
    p25Ctrl.dispose();
    p26Ctrl.dispose();
  }

  String _compactInr(int paise) {
    final rupees = paise / 100.0;
    if (rupees >= 100000) return '₹${(rupees / 100000).toStringAsFixed(2)}L';
    if (rupees >= 1000) return '₹${rupees.toStringAsFixed(0)}';
    return '₹${rupees.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totalOffice = _rows.fold<int>(0, (s, r) => s + r.officeInventory);
    final totalValuation26 = _rows.fold<int>(0, (s, r) => s + r.valuation2026Paise);
    final totalSilaiPend = _rows.fold<int>(0, (s, r) => s + r.silaiPending);
    final totalSilaiGiven = _rows.fold<int>(0, (s, r) => s + r.totalSilaiProgram);
    final totalEmbPend = _rows.fold<int>(0, (s, r) => s + r.embPending);
    final totalEmbIssued = _rows.fold<int>(0, (s, r) => s + r.totalEmbProgram);
    final emptyCount = _rows.where((r) => r.officeInventory <= 0).length;
    final lowCount = _rows.where((r) => r.officeInventory > 0 && r.officeInventory <= 3).length;
    final reorderRows = _rows.where((r) => r.productionRequirement > 0);
    final reorderCount = reorderRows.length;
    final reorderTotalPcs = reorderRows.fold<double>(0, (s, r) => s + r.productionRequirement).ceil();
    final emptyPct = _rows.isEmpty ? 0.0 : (emptyCount / _rows.length) * 100;
    final lowPct = _rows.isEmpty ? 0.0 : (lowCount / _rows.length) * 100;

    final silaiPendCount = _rows.where((r) => r.silaiPending > 0).length;
    final embPendCount = _rows.where((r) => r.embPending > 0).length;

    final sizes = <String>{
      'All',
      ..._rows.map((r) => r.sku.size.trim().toUpperCase()).where((s) => s.isNotEmpty),
    }.toList()
      ..sort();
    final safeSize = sizes.contains(_sizeFilter) ? _sizeFilter : 'All';

    final designs = <String>{
      'All',
      ..._rows.map((r) {
        final code = r.sku.skuCode.trim().toUpperCase();
        final parts = code.split('-');
        return parts.length > 1 ? parts.sublist(0, parts.length - 1).join('-') : code;
      }).where((d) => d.isNotEmpty),
    }.toList()
      ..sort();
    final safeDesign = designs.contains(_designFilter) ? _designFilter : 'All';

    final q = _searchCtrl.text.trim().toUpperCase();
    final visible = _rows.where((r) {
      if (q.isNotEmpty && !r.sku.skuCode.toUpperCase().contains(q)) return false;
      final matchesCard = switch (_filter) {
        _StockFilter.all => true,
        _StockFilter.outOfStock => r.officeInventory <= 0,
        _StockFilter.lowStock => r.officeInventory > 0 && r.officeInventory <= 3,
        _StockFilter.requirement => r.productionRequirement > 0,
        _StockFilter.silaiPending => r.silaiPending > 0,
        _StockFilter.embPending => r.embPending > 0,
      };
      if (!matchesCard) return false;
      if (safeSize != 'All' && r.sku.size.trim().toUpperCase() != safeSize) return false;
      if (safeDesign != 'All') {
        final code = r.sku.skuCode.trim().toUpperCase();
        final parts = code.split('-');
        final d = parts.length > 1 ? parts.sublist(0, parts.length - 1).join('-') : code;
        if (d != safeDesign) return false;
      }
      if (_onlyHighAge && (r.stockAgeDays == null || r.stockAgeDays! < 90)) return false;
      final hasPhoto = _skusWithPhoto.contains(r.sku.skuCode.toUpperCase());
      final matchesExtra = switch (_extraFilter) {
        'healthy' => r.officeInventory > 3,
        'negative' => r.officeInventory < 0,
        'zero_rate' => r.sku.price2026Paise <= 0,
        'with_photo' => hasPhoto,
        'no_photo' => !hasPhoto,
        _ => true,
      };
      return matchesExtra;
    }).toList();

    visible.sort((a, b) => switch (_sortBy) {
          'stock_desc' => b.officeInventory.compareTo(a.officeInventory),
          'stock_asc' => a.officeInventory.compareTo(b.officeInventory),
          'sale30_desc' => b.last30DaysSale.compareTo(a.last30DaysSale),
          'preq_desc' => b.productionRequirement.compareTo(a.productionRequirement),
          'age_desc' => (b.stockAgeDays ?? -1).compareTo(a.stockAgeDays ?? -1),
          _ => a.sku.skuCode.compareTo(b.sku.skuCode),
        });

    return AppPageContainer(
      title: 'Stock Master',
      subtitle: '${_rows.length} SKUs  •  Tap any card below to filter  •  Red = Out / Requirement  •  Amber = Low / Pending  •  Green = Healthy',
      maxWidth: 1600,
      onRefresh: _load,
      actions: [
        AppSecondaryButton(
          label: 'Analytics & Reorder',
          icon: Icons.insights_outlined,
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StockAnalyticsScreen(rows: _rows),
              ),
            );
          },
        ),
        AppPrimaryButton(
          label: 'Add SKU',
          icon: Icons.add,
          onPressed: () => _openSkuDialog(),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 185,
          maxColumns: 6,
          children: [
            SummaryCard(
              title: 'Office Stock',
              value: '$totalOffice pcs',
              subtitle: '${_rows.length} SKUs • Val ${_compactInr(totalValuation26)}',
              accentColor: AppColors.profit,
              tintBackground: AppColors.profitBg,
              icon: Icons.inventory_2_outlined,
              selected: _filter == _StockFilter.all,
              onTap: () => setState(() => _filter = _StockFilter.all),
            ),
            SummaryCard(
              title: 'Out of Stock',
              value: '$emptyCount SKUs',
              subtitle: 'Stock = 0 pcs (${emptyPct.toStringAsFixed(1)}%)',
              accentColor: emptyCount > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: emptyCount > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.error_outline,
              selected: _filter == _StockFilter.outOfStock,
              onTap: () => setState(() => _filter = _StockFilter.outOfStock),
            ),
            SummaryCard(
              title: 'Low Stock',
              value: '$lowCount SKUs',
              subtitle: 'Stock 1–3 pcs (${lowPct.toStringAsFixed(1)}%)',
              accentColor: lowCount > 0 ? AppColors.warning : AppColors.profit,
              tintBackground: lowCount > 0 ? AppColors.warningBg : AppColors.profitBg,
              icon: Icons.inventory_outlined,
              selected: _filter == _StockFilter.lowStock,
              onTap: () => setState(() => _filter = _StockFilter.lowStock),
            ),
            SummaryCard(
              title: 'Requirement',
              value: '$reorderCount SKUs',
              subtitle: 'Total Req: +$reorderTotalPcs pcs',
              accentColor: reorderCount > 0 ? AppColors.loss : AppColors.profit,
              tintBackground: reorderCount > 0 ? AppColors.lossBg : AppColors.profitBg,
              icon: Icons.warning_amber_rounded,
              selected: _filter == _StockFilter.requirement,
              onTap: () => setState(() => _filter = _StockFilter.requirement),
            ),
            SummaryCard(
              title: 'Silai Pending',
              value: '$totalSilaiPend pcs',
              subtitle: '$silaiPendCount SKUs • Given: $totalSilaiGiven',
              accentColor: AppColors.warning,
              tintBackground: AppColors.warningBg,
              icon: Icons.content_cut_outlined,
              selected: _filter == _StockFilter.silaiPending,
              onTap: () => setState(() => _filter = _StockFilter.silaiPending),
            ),
            SummaryCard(
              title: 'EMB Pending',
              value: '$totalEmbPend pcs',
              subtitle: '$embPendCount SKUs • Issued: $totalEmbIssued',
              accentColor: AppColors.info,
              tintBackground: AppColors.infoBg,
              icon: Icons.auto_awesome_outlined,
              selected: _filter == _StockFilter.embPending,
              onTap: () => setState(() => _filter = _StockFilter.embPending),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_rows.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bolt_rounded, size: 16),
                    SizedBox(width: 4),
                    Text("Today's Action Center:", style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  ],
                ),
                if (emptyCount > 0)
                  _actionChip(
                    '$emptyCount Out of Stock → View',
                    Icons.error_outline,
                    AppColors.loss,
                    () => setState(() => _filter = _StockFilter.outOfStock),
                  ),
                if (reorderCount > 0)
                  _actionChip(
                    '$reorderCount SKUs Need Req. (+$reorderTotalPcs pcs)',
                    Icons.warning_amber_rounded,
                    AppColors.loss,
                    () => setState(() => _filter = _StockFilter.requirement),
                  ),
                if (silaiPendCount > 0)
                  _actionChip(
                    '$silaiPendCount Silai Pending ($totalSilaiPend pcs)',
                    Icons.content_cut_outlined,
                    AppColors.warning,
                    () => setState(() => _filter = _StockFilter.silaiPending),
                  ),
                if (embPendCount > 0)
                  _actionChip(
                    '$embPendCount EMB Pending ($totalEmbPend pcs)',
                    Icons.auto_awesome_outlined,
                    AppColors.info,
                    () => setState(() => _filter = _StockFilter.embPending),
                  ),
                if (emptyCount == 0 && reorderCount == 0 && silaiPendCount == 0 && embPendCount == 0)
                  const Text('All clear! No urgent stock actions pending.', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: 190,
              child: AppTextField(
                controller: _searchCtrl,
                label: 'Quick Search SKU',
                hint: 'e.g. 1018, GWN...',
                prefixIcon: Icons.search,
                onChanged: (_) => setState(() {}),
              ),
            ),
            SizedBox(
              width: 190,
              child: AppDropdownField<String>(
                label: 'Design / Style',
                value: safeDesign,
                items: designs.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                onChanged: (v) => setState(() => _designFilter = v ?? 'All'),
              ),
            ),
            SizedBox(
              width: 130,
              child: AppDropdownField<String>(
                label: 'Size',
                value: safeSize,
                items: sizes.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) => setState(() => _sizeFilter = v ?? 'All'),
              ),
            ),
            SizedBox(
              width: 185,
              child: AppDropdownField<String>(
                label: 'Stock / Rate / Photo',
                value: _extraFilter,
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Items')),
                  DropdownMenuItem(value: 'healthy', child: Text('Healthy Stock (>3)')),
                  DropdownMenuItem(value: 'negative', child: Text('Negative Stock (<0)')),
                  DropdownMenuItem(value: 'zero_rate', child: Text('Missing Rate (₹0)')),
                  DropdownMenuItem(value: 'with_photo', child: Text('With Design Photo')),
                  DropdownMenuItem(value: 'no_photo', child: Text('Without Photo')),
                ],
                onChanged: (v) => setState(() => _extraFilter = v ?? 'All'),
              ),
            ),
            SizedBox(
              width: 190,
              child: AppDropdownField<String>(
                label: 'Sort By',
                value: _sortBy,
                items: const [
                  DropdownMenuItem(value: 'sku_asc', child: Text('SKU (A → Z)')),
                  DropdownMenuItem(value: 'stock_desc', child: Text('Office Stock (High → Low)')),
                  DropdownMenuItem(value: 'stock_asc', child: Text('Office Stock (Low → High)')),
                  DropdownMenuItem(value: 'sale30_desc', child: Text('30d Sale (High → Low)')),
                  DropdownMenuItem(value: 'preq_desc', child: Text('P Req (High → Low)')),
                  DropdownMenuItem(value: 'age_desc', child: Text('Stock Age (Oldest First)')),
                ],
                onChanged: (v) => setState(() => _sortBy = v ?? 'sku_asc'),
              ),
            ),
            FilterChip(
              label: const Text('Slow / High Age (≥ 90d)'),
              selected: _onlyHighAge,
              onSelected: (val) => setState(() => _onlyHighAge = val),
            ),
            AppStatusBadge(
              label: 'Showing ${visible.length} / ${_rows.length}',
              tone: AppStatusTone.info,
            ),
            if (safeSize != 'All' ||
                safeDesign != 'All' ||
                _extraFilter != 'All' ||
                _sortBy != 'sku_asc' ||
                _filter != _StockFilter.all ||
                _onlyHighAge ||
                _searchCtrl.text.isNotEmpty)
              AppSecondaryButton(
                label: 'Reset Filters',
                icon: Icons.filter_alt_off_outlined,
                onPressed: () => setState(() {
                  _filter = _StockFilter.all;
                  _sizeFilter = 'All';
                  _designFilter = 'All';
                  _extraFilter = 'All';
                  _sortBy = 'sku_asc';
                  _onlyHighAge = false;
                  _searchCtrl.clear();
                }),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          _rows.isEmpty
              ? AppSectionCard(
                  title: 'Quick Start Guide',
                  subtitle: 'App abhi clean hai (0 records). 3 simple steps mein kaam start karein:',
                  icon: Icons.rocket_launch_outlined,
                  child: ResponsiveGrid(
                    minItemWidth: 240,
                    maxColumns: 3,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppStatusBadge(label: 'Step 1', tone: AppStatusTone.info),
                            const SizedBox(height: 8),
                            const Text('Add Your First SKU', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text(
                              'SKU code, opening stock, lead days aur rate add karein.',
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 12),
                            AppPrimaryButton(
                              label: 'Add First SKU',
                              icon: Icons.add,
                              onPressed: () => _openSkuDialog(),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppStatusBadge(label: 'Step 2', tone: AppStatusTone.warning),
                            const SizedBox(height: 8),
                            const Text('Import Existing Excel', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text(
                              'Settings → Restore se reference .xlsx file live progress bar ke saath import karein.',
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppStatusBadge(label: 'Step 3', tone: AppStatusTone.success),
                            const SizedBox(height: 8),
                            const Text('Auto-Backup & Sync', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text(
                              'Settings → Backup se Google Drive connect karke Daily/Weekly/Monthly safe backup paayein.',
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : const AppEmptyState(
                  icon: Icons.check_circle_outline,
                  title: 'All Clear!',
                  message: 'No SKUs match this alert filter right now.',
                )
        else
          AppDataTable(
            minWidth: 980,
            columnSpacing: 14,
            horizontalMargin: 12,
            columns: const [
              'SKU',
              'Opening\nStock',
              'Fresh\nInward',
              'Return\nInward',
              'Outward\nSale',
              'Office\nInventory',
              'Last 30\nDays Sale',
              'Avg Sale\n/ Day',
              'Stock\nAge',
              'Lead\nDays',
              'Silai\nPending',
              'EMB\nPending',
              'Production\nReq.',
              'Valuation\n2026',
              'Actions',
            ],
            rows: visible.map((r) {
              return [
                Text(
                  r.sku.skuCode,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5),
                ),
                Text('${r.sku.openingStock}'),
                Text('${r.freshInward}'),
                Text('${r.returnInward}'),
                Text('${r.currentMonthOutward}'),
                InkWell(
                  onTap: () => _showFormulaBreakdown(r),
                  child: _stockCell(r.officeInventory),
                ),
                Text('${r.last30DaysSale}'),
                Text(r.avgSalePerDay.toStringAsFixed(1)),
                InkWell(
                  onTap: () => _showFormulaBreakdown(r),
                  child: _ageCell(r.stockAgeDays, r.avgSalePerDay),
                ),
                Text('${r.leadDays}d'),
                _pendingCell(r.silaiPending),
                _pendingCell(r.embPending),
                InkWell(
                  onTap: () => _showFormulaBreakdown(r),
                  child: _pReqCell(r.productionRequirement),
                ),
                Text(_compactInr(r.valuation2026Paise)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'How was this calculated?',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        Icons.calculate_outlined,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF6EE7B7)
                            : AppColors.profit,
                      ),
                      onPressed: () => _showFormulaBreakdown(r),
                    ),
                    IconButton(
                      tooltip: _skusWithPhoto.contains(r.sku.skuCode.trim().toUpperCase())
                          ? 'View / Change Design Photo'
                          : 'Attach Design Photo',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        _skusWithPhoto.contains(r.sku.skuCode.trim().toUpperCase())
                            ? Icons.photo
                            : Icons.photo_camera_outlined,
                        size: 16,
                        color: _skusWithPhoto.contains(r.sku.skuCode.trim().toUpperCase())
                            ? AppColors.info
                            : null,
                      ),
                      onPressed: () => _openPhotoDialog(r.sku.skuCode),
                    ),
                    IconButton(
                      tooltip: 'SKU Ledger',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        Icons.menu_book_outlined,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF93C5FD)
                            : AppColors.slateSecondary,
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => SkuLedgerScreen(summary: r)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit SKU',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Theme.of(context).colorScheme.primary,
                      ),
                      onPressed: () => _openSkuDialog(r),
                    ),
                    IconButton(
                      tooltip: 'Delete SKU (Move to Trash)',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.loss),
                      onPressed: () async {
                        final ok = await AppConfirmDialog.show(
                          context,
                          title: 'Delete SKU "${r.sku.skuCode}"?',
                          message: 'This moves the SKU to Recycle Bin. You can restore it anytime.',
                          confirmLabel: 'Move to Trash',
                          destructive: true,
                        );
                        if (!ok) return;
                        await _repo.softDeleteRecord(
                          table: SkuItem.tableName,
                          idColumn: SkuItem.colUuid,
                          idValue: r.sku.skuUuid,
                        );
                        await _load();
                        if (mounted) {
                          AppSnackbar.warning(context, 'SKU "${r.sku.skuCode}" moved to Trash.');
                        }
                      },
                    ),
                  ],
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}
