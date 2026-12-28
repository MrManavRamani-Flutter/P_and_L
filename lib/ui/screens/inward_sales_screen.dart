import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/qr_download_service.dart';
import '../widgets/widgets.dart';

/// Unified Inward & Daily Sales screen with:
/// - Live **QR Code Display** for every SKU (works cleanly in Light & Dark Mode)
/// - **Scan-to-Inward** (USB/Bluetooth QR scanner or Enter key instantly adds
///   the scanned piece to Fresh Inward, Return Inward, or Portal Sale!)
/// - Full 12-Channel Portal Sales support & printable large QR dialog.
class InwardSalesScreen extends StatefulWidget {
  const InwardSalesScreen({super.key});

  @override
  State<InwardSalesScreen> createState() => _InwardSalesScreenState();
}

class _InwardSalesScreenState extends State<InwardSalesScreen> {
  final _repo = StockRepository();
  final _skuCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _notesCtrl = TextEditingController();
  final _skuFocusNode = FocusNode();

  String _mode = 'fresh_inward'; // 'fresh_inward' | 'return_inward' | 'portal_sale'
  String _channel = InventoryFormulas.salesChannels.first;
  bool _autoInwardOnScan = true;
  String _activeQrSku = '';
  int _sessionScanCount = 0;

  List<StockMovement> _movements = [];
  List<PortalSale> _sales = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _skuCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    _skuFocusNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final movs = await _repo.getRecentMovements(limit: 500);
    final sales = await _repo.getRecentSales(limit: 500);
    if (!mounted) return;
    setState(() {
      _movements = movs;
      _sales = sales;
      if (_activeQrSku.isEmpty) {
        if (movs.isNotEmpty) {
          _activeQrSku = movs.first.skuCode;
        } else if (sales.isNotEmpty) {
          _activeQrSku = sales.first.skuCode;
        }
      }
      _loading = false;
    });
  }

  /// Normalizes scanned QR payload (supports plain `10021-A-L` or `SKU:10021-A-L`).
  String _normalizeQrPayload(String raw) {
    var cleaned = raw.trim().toUpperCase();
    if (cleaned.startsWith('SKU:')) {
      cleaned = cleaned.substring(4).trim();
    }
    return cleaned;
  }

  Future<void> _save({String? scannedOverride}) async {
    final sku = _normalizeQrPayload(scannedOverride ?? _skuCtrl.text);
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
    if (sku.isEmpty || qty <= 0) {
      AppSnackbar.warning(context, 'Enter valid SKU code (or scan QR) and quantity (> 0).');
      return;
    }

    if (_mode == 'portal_sale') {
      await _repo.addPortalSale(
        date: DateTime.now(),
        skuCode: sku,
        channel: _channel,
        qty: qty,
      );
    } else {
      await _repo.addStockMovement(
        date: DateTime.now(),
        skuCode: sku,
        movementType: _mode,
        qty: qty,
        notes: _notesCtrl.text.trim().isEmpty
            ? (scannedOverride != null ? 'QR Scan Inward' : null)
            : _notesCtrl.text.trim(),
      );
    }

    _activeQrSku = sku;
    _sessionScanCount += qty;
    _skuCtrl.clear();
    _notesCtrl.clear();
    await _load();
    if (!mounted) return;

    final modeLabel = switch (_mode) {
      'fresh_inward' => 'Fresh Inward',
      'return_inward' => 'Return Inward',
      _ => 'Outward Sale ($_channel)',
    };
    AppSnackbar.success(context, '✓ +$qty $modeLabel saved for $sku! Stock auto-updated.');
    _skuFocusNode.requestFocus();
  }

  Future<void> _downloadQrPng(String skuCode) async {
    try {
      final file = await QrDownloadService.instance.downloadQrPng(skuCode);
      if (!mounted) return;
      AppSnackbar.success(context, 'QR PNG saved: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not save QR PNG: $e');
    }
  }

  Future<void> _downloadQrPdf(String skuCode) async {
    try {
      final file = await QrDownloadService.instance.downloadQrPdf(skuCode);
      if (!mounted) return;
      AppSnackbar.success(context, 'QR PDF label saved: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not save QR PDF: $e');
    }
  }

  void _showLargeQrDialog(String skuCode) {
    final code = _normalizeQrPayload(skuCode);
    if (code.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('QR Code — $code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(color: AppColors.border),
              ),
              child: QrImageView(
                data: code,
                version: QrVersions.auto,
                size: 220,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              code,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Scan this QR on any piece to auto-add Inward or Outward Sale.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          AppSecondaryButton(
            label: 'PNG',
            icon: Icons.image_outlined,
            onPressed: () => _downloadQrPng(code),
          ),
          AppSecondaryButton(
            label: 'PDF',
            icon: Icons.picture_as_pdf_outlined,
            onPressed: () => _downloadQrPdf(code),
          ),
          AppSecondaryButton(
            label: 'Use For Scan',
            icon: Icons.qr_code_scanner,
            onPressed: () {
              setState(() {
                _skuCtrl.text = code;
                _activeQrSku = code;
              });
              Navigator.of(ctx).pop();
              _skuFocusNode.requestFocus();
            },
          ),
          AppPrimaryButton(
            label: 'Close',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildQrPreviewCard() {
    final previewCode = _normalizeQrPayload(
      _skuCtrl.text.trim().isNotEmpty ? _skuCtrl.text : _activeQrSku,
    );

    return AppSectionCard(
      title: 'Piece QR Code Preview',
      subtitle: 'Inward & Outward dono mein scan + download available',
      icon: Icons.qr_code_2_outlined,
      child: Column(
        children: [
          if (previewCode.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'SKU enter karein ya table se koi SKU select karein QR dekhne / download karne ke liye.',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            GestureDetector(
              onTap: () => _showLargeQrDialog(previewCode),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(color: AppColors.border),
                ),
                child: QrImageView(
                  data: previewCode,
                  version: QrVersions.auto,
                  size: 136,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              previewCode,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.center,
              children: [
                AppSecondaryButton(
                  label: 'PNG',
                  icon: Icons.image_outlined,
                  onPressed: () => _downloadQrPng(previewCode),
                ),
                AppSecondaryButton(
                  label: 'PDF',
                  icon: Icons.picture_as_pdf_outlined,
                  onPressed: () => _downloadQrPdf(previewCode),
                ),
                AppSecondaryButton(
                  label: 'Zoom',
                  icon: Icons.fullscreen,
                  onPressed: () => _showLargeQrDialog(previewCode),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final isWide = MediaQuery.sizeOf(context).width >= 960;

    final entryCard = AppSectionCard(
      title: 'Quick Entry & QR Scan-to-Inward',
      subtitle: 'QR scanner se piece scan karein — Enter dabte hi automatic entry save hogi',
      icon: Icons.qr_code_scanner,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveGrid(
            minItemWidth: 200,
            maxColumns: 3,
            children: [
              AppDropdownField<String>(
                label: 'Entry Type',
                value: _mode,
                items: const [
                  DropdownMenuItem(value: 'fresh_inward', child: Text('Fresh Inward (QR Scan)')),
                  DropdownMenuItem(value: 'return_inward', child: Text('Return Inward (QR Scan)')),
                  DropdownMenuItem(value: 'portal_sale', child: Text('Outward — Portal Sale (QR Scan)')),
                ],
                onChanged: (v) => setState(() => _mode = v ?? 'fresh_inward'),
              ),
              AppTextField(
                controller: _skuCtrl,
                focusNode: _skuFocusNode,
                autofocus: true,
                label: 'Scan QR / SKU Code',
                hint: 'Scan piece QR or type SKU...',
                prefixIcon: Icons.qr_code_scanner,
                textInputAction: TextInputAction.done,
                onChanged: (val) => setState(() {
                  final normalized = _normalizeQrPayload(val);
                  if (normalized.isNotEmpty) _activeQrSku = normalized;
                }),
                onSubmitted: (val) {
                  if (_autoInwardOnScan && val.trim().isNotEmpty) {
                    _save(scannedOverride: val);
                  }
                },
              ),
              AppTextField(
                controller: _qtyCtrl,
                label: 'Quantity (Pieces / Scan)',
                hint: '1',
                prefixIcon: Icons.numbers,
                keyboardType: TextInputType.number,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_mode == 'portal_sale')
            AppDropdownField<String>(
              label: 'Sales Channel (12 Portals)',
              value: _channel,
              items: InventoryFormulas.salesChannels
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _channel = v ?? _channel),
            )
          else
            AppTextField(
              controller: _notesCtrl,
              label: 'Notes (Optional)',
              hint: 'Party / challan reference',
            ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppPrimaryButton(
                label: 'Save Entry',
                icon: Icons.save_outlined,
                onPressed: () => _save(),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: _autoInwardOnScan,
                    onChanged: (v) => setState(() => _autoInwardOnScan = v),
                  ),
                  const Text('Auto-Save on QR Scan', style: TextStyle(fontWeight: FontWeight.w500)),
                ],
              ),
              if (_sessionScanCount > 0)
                AppStatusBadge(
                  label: 'Session Scans: $_sessionScanCount pcs',
                  tone: AppStatusTone.success,
                  icon: Icons.check_circle_outline,
                ),
            ],
          ),
        ],
      ),
    );

    return AppPageContainer(
      title: 'Inward & Daily Sales (QR Enabled)',
      subtitle: 'Piece QR scan se instant Fresh Inward, Return Inward ya 12-Channel Sale',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: entryCard),
              const SizedBox(width: AppSpacing.lg),
              Expanded(flex: 1, child: _buildQrPreviewCard()),
            ],
          )
        else ...[
          entryCard,
          const SizedBox(height: AppSpacing.lg),
          _buildQrPreviewCard(),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (_mode == 'portal_sale')
          AppSectionCard(
            title: 'Recent Portal Sales (${_sales.length})',
            icon: Icons.shopping_bag_outlined,
            child: _sales.isEmpty
                ? const AppEmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'No Sales Recorded',
                    message: 'Scan a piece QR or add daily portal sales above.',
                  )
                : AppDataTable(
                    columnSpacing: 16,
                    horizontalMargin: 14,
                    columns: const ['Sale\nDate', 'SKU', 'Sales\nChannel', 'Quantity', 'QR\nCode'],
                    rows: _sales
                        .map((s) => [
                              Text(s.saleDate),
                              Text(s.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                              AppStatusBadge(label: s.channel, tone: AppStatusTone.info),
                              Text('${s.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              IconButton(
                                tooltip: 'Show QR Code',
                                icon: const Icon(Icons.qr_code_2, size: 20),
                                onPressed: () => _showLargeQrDialog(s.skuCode),
                              ),
                            ])
                        .toList(),
                  ),
          )
        else
          AppSectionCard(
            title: 'Recent Inward Entries (${_movements.length})',
            icon: Icons.move_to_inbox_outlined,
            child: _movements.isEmpty
                ? const AppEmptyState(
                    icon: Icons.move_to_inbox_outlined,
                    title: 'No Inward Entries',
                    message: 'Scan a piece QR or add Fresh / Return Inward entries above.',
                  )
                : AppDataTable(
                    columnSpacing: 16,
                    horizontalMargin: 14,
                    columns: const ['Movement\nDate', 'Movement\nType', 'SKU', 'Quantity', 'Notes', 'QR\nCode'],
                    rows: _movements
                        .map((m) => [
                              Text(m.movementDate),
                              AppStatusBadge(
                                label: m.movementType == 'fresh_inward' ? 'FRESH' : 'RETURN',
                                tone: m.movementType == 'fresh_inward'
                                    ? AppStatusTone.success
                                    : AppStatusTone.warning,
                              ),
                              Text(m.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${m.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text((m.notes?.isNotEmpty ?? false) ? m.notes! : '—'),
                              IconButton(
                                tooltip: 'Show QR Code',
                                icon: const Icon(Icons.qr_code_2, size: 20),
                                onPressed: () => _showLargeQrDialog(m.skuCode),
                              ),
                            ])
                        .toList(),
                  ),
          ),
      ],
    );
  }
}
