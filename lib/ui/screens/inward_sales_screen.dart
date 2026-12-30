import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/inventory_formulas.dart';
import '../../data/models/models.dart';
import '../../data/repositories/stock_repository.dart';
import '../../services/export/qr_download_service.dart';
import '../widgets/channel_badge_icon.dart';
import '../widgets/widgets.dart';
import 'qr_camera_scanner_screen.dart';

/// Unified Inward & Outward (Daily Portal Sales) screen with:
/// - Live **QR Code Display + PNG / PDF Download + Open Folder**
/// - **Scan-to-Inward / Outward** (USB/Bluetooth scanner or Enter key)
/// - **Date Picker** (supports backdating)
/// - **SKU existence check** (warns on typo/unknown SKU)
/// - **Full Edit & Soft Delete** (moves to Recycle Bin)
/// - **In-screen filters** (Channel filter for Outward, Fresh/Return filter for Inward)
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
  final _dateCtrl = TextEditingController();
  final _searchFilterCtrl = TextEditingController();
  final _skuFocusNode = FocusNode();

  String _mode = 'fresh_inward'; // 'fresh_inward' | 'return_inward' | 'portal_sale'
  String _listTab = 'outward'; // 'inward' | 'outward' | 'date_wise'
  DatePeriodSelection _period = DatePeriodSelection.fromPreset(DatePeriodPreset.allTime);
  String _channel = InventoryFormulas.salesChannels.first;
  String _channelFilter = 'All';
  String _movementFilter = 'All'; // 'All' | 'fresh_inward' | 'return_inward'
  DateTime _selectedDate = DateTime.now();
  bool _autoInwardOnScan = true;
  String _activeQrSku = '';
  int _sessionScanCount = 0;

  Set<String> _knownSkus = {};
  List<StockMovement> _movements = [];
  List<PortalSale> _sales = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _dateCtrl.text = AppDateUtils.toIsoDate(_selectedDate);
    _load();
  }

  @override
  void dispose() {
    _skuCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    _dateCtrl.dispose();
    _searchFilterCtrl.dispose();
    _skuFocusNode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final movs = await _repo.getRecentMovements(limit: 5000);
    final sales = await _repo.getRecentSales(limit: null);
    final skus = await _repo.getAllActiveSkuCodes();
    if (!mounted) return;
    setState(() {
      _movements = movs;
      _sales = sales;
      _knownSkus = skus.toSet();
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

  String _normalizeQrPayload(String raw) {
    var cleaned = raw.trim().toUpperCase();
    if (cleaned.startsWith('SKU:')) {
      cleaned = cleaned.substring(4).trim();
    }
    return cleaned;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
        _dateCtrl.text = AppDateUtils.toIsoDate(picked);
      });
    }
  }

  Future<void> _openCameraScanner() async {
    final modeLabel = switch (_mode) {
      'fresh_inward' => 'Fresh Inward',
      'return_inward' => 'Return Inward',
      _ => 'Outward ($_channel)',
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QrCameraScannerScreen(
          modeLabel: modeLabel,
          onCodeScanned: (rawCode) async {
            final sku = _normalizeQrPayload(rawCode);
            final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
            if (sku.isEmpty || qty <= 0) return false;
            await _save(scannedOverride: sku);
            return true;
          },
        ),
      ),
    );
  }

  Future<void> _save({String? scannedOverride}) async {
    final sku = _normalizeQrPayload(scannedOverride ?? _skuCtrl.text);
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
    if (sku.isEmpty || qty <= 0) {
      AppSnackbar.warning(context, 'Enter valid SKU code (or scan QR) and quantity (> 0).');
      return;
    }

    // Friendly warning if SKU doesn't exist in Stock Master (prevents typo orphans).
    if (_knownSkus.isNotEmpty && !_knownSkus.contains(sku)) {
      final proceed = await AppConfirmDialog.show(
        context,
        title: 'SKU Not Found in Stock Master',
        message: '"$sku" is not in Stock Master yet. Save anyway?',
        confirmLabel: 'Save Anyway',
      );
      if (!proceed) return;
    }

    if (_mode == 'portal_sale') {
      await _repo.addPortalSale(
        date: _selectedDate,
        skuCode: sku,
        channel: _channel,
        qty: qty,
      );
    } else {
      await _repo.addStockMovement(
        date: _selectedDate,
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
    AppSnackbar.success(context, '✓ +$qty $modeLabel saved for $sku!');
    _skuFocusNode.requestFocus();
  }

  Future<void> _openQrFolder() async {
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(base.path, 'EmbroideryPro_Exports', 'QR_Codes'));
      if (!await dir.exists()) await dir.create(recursive: true);
      if (Platform.isMacOS) {
        await Process.run('open', [dir.path]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [dir.path]);
      }
      if (!mounted) return;
      AppSnackbar.info(context, 'QR Folder: ${dir.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not open folder: $e');
    }
  }

  Future<void> _downloadQrPng(String skuCode) async {
    try {
      final file = await QrDownloadService.instance.downloadQrPng(skuCode);
      if (!mounted) return;
      if (file == null) return; // User cancelled Save As dialog.
      AppSnackbar.success(context, 'QR PNG saved at: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not save QR PNG: $e');
    }
  }

  Future<void> _downloadQrPdf(String skuCode) async {
    try {
      final file = await QrDownloadService.instance.downloadQrPdf(skuCode);
      if (!mounted) return;
      if (file == null) return; // User cancelled Save As dialog.
      AppSnackbar.success(context, 'QR PDF label saved at: ${file.path}');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not save QR PDF: $e');
    }
  }

  Future<void> _editMovement(StockMovement m) async {
    final qtyCtrl = TextEditingController(text: m.qty.toString());
    final notesCtrl = TextEditingController(text: m.notes ?? '');
    String type = m.movementType;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Edit Inward — ${m.skuCode}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDropdownField<String>(
                label: 'Movement Type',
                value: type,
                items: const [
                  DropdownMenuItem(value: 'fresh_inward', child: Text('Fresh Inward')),
                  DropdownMenuItem(value: 'return_inward', child: Text('Return Inward')),
                ],
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: qtyCtrl, label: 'Quantity', keyboardType: TextInputType.number),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: notesCtrl, label: 'Notes'),
            ],
          ),
          actions: [
            AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
            AppPrimaryButton(label: 'Save', onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      ),
    );
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? m.qty;
    final notes = notesCtrl.text.trim();
    qtyCtrl.dispose();
    notesCtrl.dispose();
    if (ok == true && qty > 0) {
      await _repo.updateStockMovement(
        movementUuid: m.movementUuid,
        date: DateTime.tryParse(m.movementDate) ?? DateTime.now(),
        skuCode: m.skuCode,
        movementType: type,
        qty: qty,
        notes: notes,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'Inward updated!');
    }
  }

  Future<void> _deleteMovement(StockMovement m) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete Inward Entry?',
      message: 'Move ${m.skuCode} (${m.qty} pcs) to Recycle Bin?',
      confirmLabel: 'Move to Trash',
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDeleteRecord(
      table: StockMovement.tableName,
      idColumn: 'movement_uuid',
      idValue: m.movementUuid,
    );
    await _load();
    if (mounted) AppSnackbar.warning(context, 'Inward entry moved to Trash.');
  }

  Future<void> _editSale(PortalSale s) async {
    final qtyCtrl = TextEditingController(text: s.qty.toString());
    String ch = InventoryFormulas.salesChannels.contains(s.channel)
        ? s.channel
        : InventoryFormulas.salesChannels.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Edit Outward Sale — ${s.skuCode}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDropdownField<String>(
                label: 'Sales Channel',
                value: ch,
                items: InventoryFormulas.salesChannels
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setLocal(() => ch = v ?? ch),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppTextField(controller: qtyCtrl, label: 'Quantity', keyboardType: TextInputType.number),
            ],
          ),
          actions: [
            AppSecondaryButton(label: 'Cancel', onPressed: () => Navigator.of(ctx).pop(false)),
            AppPrimaryButton(label: 'Save', onPressed: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      ),
    );
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? s.qty;
    qtyCtrl.dispose();
    if (ok == true && qty > 0) {
      await _repo.updatePortalSale(
        saleUuid: s.saleUuid,
        date: DateTime.tryParse(s.saleDate) ?? DateTime.now(),
        skuCode: s.skuCode,
        channel: ch,
        qty: qty,
      );
      await _load();
      if (mounted) AppSnackbar.success(context, 'Outward sale updated!');
    }
  }

  Future<void> _deleteSale(PortalSale s) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete Outward Sale?',
      message: 'Move ${s.skuCode} (${s.qty} pcs • ${s.channel}) to Recycle Bin?',
      confirmLabel: 'Move to Trash',
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDeleteRecord(
      table: PortalSale.tableName,
      idColumn: 'sale_uuid',
      idValue: s.saleUuid,
    );
    await _load();
    if (mounted) AppSnackbar.warning(context, 'Outward sale moved to Trash.');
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
            Text(code, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Scan this QR on any piece to auto-add Inward or Outward Sale.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          AppSecondaryButton(label: 'PNG', icon: Icons.image_outlined, onPressed: () => _downloadQrPng(code)),
          AppSecondaryButton(label: 'PDF', icon: Icons.picture_as_pdf_outlined, onPressed: () => _downloadQrPdf(code)),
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
          AppPrimaryButton(label: 'Close', onPressed: () => Navigator.of(ctx).pop()),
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
            Text(previewCode, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.center,
              children: [
                AppSecondaryButton(label: 'PNG', icon: Icons.image_outlined, onPressed: () => _downloadQrPng(previewCode)),
                AppSecondaryButton(label: 'PDF', icon: Icons.picture_as_pdf_outlined, onPressed: () => _downloadQrPdf(previewCode)),
                AppSecondaryButton(label: 'Folder', icon: Icons.folder_open_outlined, onPressed: _openQrFolder),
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

    final q = _searchFilterCtrl.text.trim().toUpperCase();
    final visibleMovements = _movements.where((m) {
      if (_movementFilter != 'All' && m.movementType != _movementFilter) return false;
      if (!_period.matchesIso(m.movementDate)) return false;
      if (q.isNotEmpty && !m.skuCode.toUpperCase().contains(q)) return false;
      return true;
    }).toList();
    final visibleSales = _sales.where((s) {
      if (_channelFilter != 'All' &&
          s.channel.trim().toLowerCase() != _channelFilter.trim().toLowerCase()) {
        return false;
      }
      if (!_period.matchesIso(s.saleDate)) return false;
      if (q.isNotEmpty && !s.skuCode.toUpperCase().contains(q)) return false;
      return true;
    }).toList();

    // Date-wise Outward Sales totals (newest date first)
    final dateMap = <String, ({int totalQty, int entries, Map<String, int> channels})>{};
    for (final s in visibleSales) {
      final cur = dateMap[s.saleDate];
      if (cur == null) {
        dateMap[s.saleDate] = (
          totalQty: s.qty,
          entries: 1,
          channels: <String, int>{s.channel: s.qty},
        );
      } else {
        cur.channels[s.channel] = (cur.channels[s.channel] ?? 0) + s.qty;
        dateMap[s.saleDate] = (
          totalQty: cur.totalQty + s.qty,
          entries: cur.entries + 1,
          channels: cur.channels,
        );
      }
    }
    final dateWiseRows = dateMap.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
    final totalOutwardPcs = visibleSales.fold<int>(0, (sum, s) => sum + s.qty);

    final entryCard = AppSectionCard(
      title: 'Quick Entry & QR Scan-to-Inward / Outward',
      subtitle: 'Piece QR scan karein ya manual entry karein (backdate supported)',
      icon: Icons.qr_code_scanner,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveGrid(
            minItemWidth: 190,
            maxColumns: 4,
            children: [
              AppDropdownField<String>(
                label: 'Entry Type',
                value: _mode,
                items: const [
                  DropdownMenuItem(value: 'fresh_inward', child: Text('Fresh Inward (QR Scan)')),
                  DropdownMenuItem(value: 'return_inward', child: Text('Return Inward (QR Scan)')),
                  DropdownMenuItem(value: 'portal_sale', child: Text('Outward — Portal Sale (QR Scan)')),
                ],
                onChanged: (v) => setState(() {
                  _mode = v ?? 'fresh_inward';
                  _listTab = _mode == 'portal_sale' ? 'outward' : 'inward';
                }),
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
              AppTextField(
                label: 'Entry Date',
                readOnly: true,
                controller: _dateCtrl,
                prefixIcon: Icons.calendar_today_outlined,
                onTap: _pickDate,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_mode == 'portal_sale')
            AppDropdownField<String>(
              label: 'Sales Channel (12 Portals)',
              value: _channel,
              items: InventoryFormulas.salesChannels
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ChannelBadgeIcon(channel: c, size: 20),
                            const SizedBox(width: 8),
                            Text(c),
                          ],
                        ),
                      ))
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
              AppPrimaryButton(label: 'Save Entry', icon: Icons.save_outlined, onPressed: () => _save()),
              AppSecondaryButton(
                label: 'Scan with Camera',
                icon: Icons.camera_alt_outlined,
                onPressed: _openCameraScanner,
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

    final periodFresh = visibleMovements
        .where((m) => m.movementType == 'fresh_inward')
        .fold<int>(0, (s, m) => s + m.qty);
    final periodReturn = visibleMovements
        .where((m) => m.movementType == 'return_inward')
        .fold<int>(0, (s, m) => s + m.qty);
    final periodSale = visibleSales.fold<int>(0, (sum, s) => sum + s.qty);
    final periodNet = periodFresh + periodReturn - periodSale;

    return AppPageContainer(
      title: 'Inward & Outward Sales (QR Enabled)',
      subtitle: 'Piece QR scan se instant Fresh Inward, Return Inward ya 12-Channel Outward Sale',
      maxWidth: 1600,
      onRefresh: _load,
      children: [
        AppDatePeriodFilterBar(
          selection: _period,
          onChanged: (next) => setState(() => _period = next),
          trailingWidgets: [
            SizedBox(
              width: 190,
              child: TextField(
                controller: _searchFilterCtrl,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Filter SKU...',
                  prefixIcon: Icon(Icons.search, size: 17),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${_period.label}:', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              AppStatusBadge(label: 'Orders (Outward): $periodSale pcs', tone: AppStatusTone.danger),
              AppStatusBadge(label: 'Pcs Tayar (Fresh): +$periodFresh pcs', tone: AppStatusTone.success),
              AppStatusBadge(label: 'Return: +$periodReturn pcs', tone: AppStatusTone.info),
              AppStatusBadge(
                label: 'Net ${periodNet >= 0 ? "+$periodNet" : "$periodNet"} pcs',
                tone: periodNet >= 0 ? AppStatusTone.success : AppStatusTone.warning,
              ),
              AppSecondaryButton(
                label: 'Copy 1-Line Report',
                icon: Icons.copy_outlined,
                onPressed: () async {
                  final line =
                      'OM MAVTAR (${_period.label}) — Orders: $periodSale pcs | Pcs Tayar (Fresh): $periodFresh pcs | Return: $periodReturn pcs | Net: ${periodNet >= 0 ? "+$periodNet" : "$periodNet"} pcs';
                  await Clipboard.setData(ClipboardData(text: line));
                  if (mounted) AppSnackbar.success(context, '1-Line Report copied!');
                },
              ),
            ],
          ),
        ),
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
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'outward',
                  icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                  label: Text('Outward Sales (${visibleSales.length})'),
                ),
                ButtonSegment(
                  value: 'date_wise',
                  icon: const Icon(Icons.calendar_view_day_outlined, size: 16),
                  label: Text('Date-Wise Totals (${dateWiseRows.length})'),
                ),
                ButtonSegment(
                  value: 'inward',
                  icon: const Icon(Icons.move_to_inbox_outlined, size: 16),
                  label: Text('Inward (${visibleMovements.length})'),
                ),
              ],
              selected: {_listTab},
              onSelectionChanged: (sel) => setState(() => _listTab = sel.first),
            ),
            AppStatusBadge(
              label: 'Outward Total: $totalOutwardPcs pcs',
              tone: AppStatusTone.info,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_listTab == 'outward')
          AppSectionCard(
            title: 'Outward Portal Sales (${visibleSales.length} entries • $totalOutwardPcs pcs)',
            icon: Icons.shopping_bag_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 240,
                  child: AppDropdownField<String>(
                    label: 'Filter by Sales Channel',
                    value: _channelFilter,
                    items: [
                      const DropdownMenuItem(value: 'All', child: Text('All 12 Channels')),
                      ...InventoryFormulas.salesChannels.map(
                        (c) => DropdownMenuItem(value: c, child: Text(c)),
                      ),
                    ],
                    onChanged: (v) => setState(() => _channelFilter = v ?? 'All'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (visibleSales.isEmpty)
                  const AppEmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'No Sales Found',
                    message: 'Scan a piece QR or adjust the channel filter.',
                  )
                else
                  AppDataTable(
                    columnSpacing: 14,
                    horizontalMargin: 12,
                    columns: const ['Sale\nDate', 'SKU', 'Sales\nChannel', 'Quantity', 'QR', 'Actions'],
                    rows: visibleSales
                        .map((s) => [
                              Text(s.saleDate),
                              Text(s.skuCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ChannelBadgeIcon(channel: s.channel, size: 22),
                                  const SizedBox(width: 6),
                                  Text(s.channel, style: const TextStyle(fontWeight: FontWeight.w600)),
                                ],
                              ),
                              Text('${s.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              IconButton(
                                tooltip: 'Show / Download QR',
                                icon: const Icon(Icons.qr_code_2, size: 20),
                                onPressed: () => _showLargeQrDialog(s.skuCode),
                              ),
                              AppRowActions(
                                onEdit: () => _editSale(s),
                                onDelete: () => _deleteSale(s),
                              ),
                            ])
                        .toList(),
                  ),
              ],
            ),
          )
        else if (_listTab == 'date_wise')
          AppSectionCard(
            title: 'Date-Wise Outward Sales Totals (${dateWiseRows.length} days • $totalOutwardPcs pcs)',
            icon: Icons.calendar_view_day_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 240,
                  child: AppDropdownField<String>(
                    label: 'Filter by Sales Channel',
                    value: _channelFilter,
                    items: [
                      const DropdownMenuItem(value: 'All', child: Text('All 12 Channels')),
                      ...InventoryFormulas.salesChannels.map(
                        (c) => DropdownMenuItem(value: c, child: Text(c)),
                      ),
                    ],
                    onChanged: (v) => setState(() => _channelFilter = v ?? 'All'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (dateWiseRows.isEmpty)
                  const AppEmptyState(
                    icon: Icons.calendar_today_outlined,
                    title: 'No Date-Wise Sales Data',
                    message: 'Import Excel or record outward portal sales to see date-wise totals.',
                  )
                else
                  AppDataTable(
                    columnSpacing: 16,
                    horizontalMargin: 12,
                    columns: const ['Date', 'Total Qty (pcs)', 'Entries', 'Top Channel', 'Channel Breakdown'],
                    rows: dateWiseRows.map((e) {
                      final sortedCh = e.value.channels.entries.toList()
                        ..sort((a, b) => b.value.compareTo(a.value));
                      final topCh = sortedCh.isNotEmpty ? '${sortedCh.first.key} (${sortedCh.first.value})' : '—';
                      final breakdown = sortedCh.take(4).map((c) => '${c.key}: ${c.value}').join('  •  ');
                      return [
                        Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                        AppStatusBadge(label: '${e.value.totalQty} pcs', tone: AppStatusTone.info),
                        Text('${e.value.entries}'),
                        Text(topCh, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(breakdown, style: const TextStyle(fontSize: 12)),
                      ];
                    }).toList(),
                  ),
              ],
            ),
          )
        else
          AppSectionCard(
            title: 'Inward Entries (${visibleMovements.length})',
            icon: Icons.move_to_inbox_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 220,
                  child: AppDropdownField<String>(
                    label: 'Filter Inward Type',
                    value: _movementFilter,
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All (Fresh + Return)')),
                      DropdownMenuItem(value: 'fresh_inward', child: Text('Fresh Inward Only')),
                      DropdownMenuItem(value: 'return_inward', child: Text('Return Inward Only')),
                    ],
                    onChanged: (v) => setState(() => _movementFilter = v ?? 'All'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (visibleMovements.isEmpty)
                  const AppEmptyState(
                    icon: Icons.move_to_inbox_outlined,
                    title: 'No Inward Entries Found',
                    message: 'Scan a piece QR or adjust the inward type filter.',
                  )
                else
                  AppDataTable(
                    columnSpacing: 14,
                    horizontalMargin: 12,
                    columns: const ['Movement\nDate', 'Movement\nType', 'SKU', 'Quantity', 'Notes', 'QR', 'Actions'],
                    rows: visibleMovements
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
                                tooltip: 'Show / Download QR',
                                icon: const Icon(Icons.qr_code_2, size: 20),
                                onPressed: () => _showLargeQrDialog(m.skuCode),
                              ),
                              AppRowActions(
                                onEdit: () => _editMovement(m),
                                onDelete: () => _deleteMovement(m),
                              ),
                            ])
                        .toList(),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
