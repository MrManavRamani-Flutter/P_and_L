import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/theme/theme.dart';
import '../widgets/widgets.dart';

/// Live Camera QR Scanner screen (Android, iOS & macOS).
///
/// Features:
/// - **Continuous Auto-Add:** Keep scanning piece after piece — each valid QR
///   triggers [onCodeScanned] immediately with a 2-second duplicate cooldown so
///   one piece never gets accidentally double-counted!
/// - **Safe on Windows:** Shows a clean fallback message instead of crashing.
/// - **Torch & Front/Back Camera switch** built in.
class QrCameraScannerScreen extends StatefulWidget {
  final String modeLabel;
  final Future<bool> Function(String rawCode) onCodeScanned;

  const QrCameraScannerScreen({
    super.key,
    required this.modeLabel,
    required this.onCodeScanned,
  });

  @override
  State<QrCameraScannerScreen> createState() => _QrCameraScannerScreenState();
}

class _QrCameraScannerScreenState extends State<QrCameraScannerScreen> {
  MobileScannerController? _controller;
  bool _processing = false;
  String? _lastCode;
  DateTime? _lastScanAt;
  int _scanCount = 0;

  bool get _cameraSupported => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    if (_cameraSupported) {
      _controller = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        returnImage: false,
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _handleDetect(BarcodeCapture capture) async {
    if (_processing) return;
    final raw = capture.barcodes.firstOrNull?.rawValue?.trim();
    if (raw == null || raw.isEmpty) return;

    final now = DateTime.now();
    // 2-second cooldown prevents accidental double-counting of the same piece.
    if (_lastCode == raw &&
        _lastScanAt != null &&
        now.difference(_lastScanAt!).inMilliseconds < 2000) {
      return;
    }

    _processing = true;
    _lastCode = raw;
    _lastScanAt = now;

    try {
      final saved = await widget.onCodeScanned(raw);
      if (saved && mounted) {
        setState(() => _scanCount++);
      }
    } finally {
      if (mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        _processing = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Scan QR — ${widget.modeLabel}'),
        actions: [
          if (_controller != null) ...[
            IconButton(
              tooltip: 'Toggle Flash',
              icon: const Icon(Icons.flash_on_outlined),
              onPressed: () => _controller?.toggleTorch(),
            ),
            IconButton(
              tooltip: 'Switch Camera',
              icon: const Icon(Icons.cameraswitch_outlined),
              onPressed: () => _controller?.switchCamera(),
            ),
          ],
        ],
      ),
      body: !_cameraSupported
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.qr_code_scanner, size: 56),
                    const SizedBox(height: AppSpacing.md),
                    const Text(
                      'Live camera scan is available on Android, iOS, and macOS.\nOn Windows, plug in any USB / Bluetooth QR scanner and scan directly into the box!',
                      textAlign: TextAlign.center,
                      softWrap: true,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AppPrimaryButton(
                      label: 'Go Back',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              children: [
                MobileScanner(
                  controller: _controller!,
                  onDetect: _handleDetect,
                  errorBuilder: (context, error, child) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Text(
                          'Camera error: ${error.errorDetails?.message ?? error.errorCode.name}\n\nPlease allow Camera permission in System Settings.',
                          textAlign: TextAlign.center,
                          softWrap: true,
                        ),
                      ),
                    );
                  },
                ),
                // Clean targeting frame overlay
                Center(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 2.5),
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
                // Bottom live status bar
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 24,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.sm,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Auto-Save ON  •  $_scanCount scanned',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                _lastCode == null
                                    ? 'Point camera at a piece QR code'
                                    : 'Last: $_lastCode',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                          AppPrimaryButton(
                            label: 'Done',
                            icon: Icons.check,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

