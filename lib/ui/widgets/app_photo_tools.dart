import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/theme/app_colors.dart';

/// Full-screen interactive Photo Preview with Zoom In/Out, Drag/Pan & 90° Rotate.
class AppPhotoPreviewScreen extends StatefulWidget {
  final String imagePath;
  final String title;

  const AppPhotoPreviewScreen({
    super.key,
    required this.imagePath,
    this.title = 'Photo Preview',
  });

  static Future<void> show(
    BuildContext context, {
    required String imagePath,
    String title = 'Photo Preview',
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppPhotoPreviewScreen(imagePath: imagePath, title: title),
      ),
    );
  }

  @override
  State<AppPhotoPreviewScreen> createState() => _AppPhotoPreviewScreenState();
}

class _AppPhotoPreviewScreenState extends State<AppPhotoPreviewScreen> {
  final _transformCtrl = TransformationController();
  int _quarterTurns = 0;
  double _scale = 1.0;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _setZoom(double nextScale, Size viewport) {
    final clamped = nextScale.clamp(0.5, 8.0);
    final cx = viewport.width / 2;
    final cy = viewport.height / 2;
    setState(() {
      _scale = clamped;
      _transformCtrl.value = Matrix4.translationValues(
        cx * (1 - clamped),
        cy * (1 - clamped),
        0,
      )..scaleByDouble(clamped, clamped, clamped, 1.0);
    });
  }

  void _reset() {
    setState(() {
      _quarterTurns = 0;
      _scale = 1.0;
      _transformCtrl.value = Matrix4.identity();
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Zoom Out',
            icon: const Icon(Icons.zoom_out),
            onPressed: () => _setZoom(_scale - 0.5, viewport),
          ),
          Center(
            child: Text(
              '${(_scale * 100).round()}%',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Zoom In',
            icon: const Icon(Icons.zoom_in),
            onPressed: () => _setZoom(_scale + 0.5, viewport),
          ),
          IconButton(
            tooltip: 'Rotate Left 90°',
            icon: const Icon(Icons.rotate_left),
            onPressed: () => setState(() => _quarterTurns = (_quarterTurns - 1) % 4),
          ),
          IconButton(
            tooltip: 'Rotate Right 90°',
            icon: const Icon(Icons.rotate_right),
            onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
          ),
          IconButton(
            tooltip: 'Reset',
            icon: const Icon(Icons.refresh),
            onPressed: _reset,
          ),
        ],
      ),
      body: SizedBox.expand(
        child: InteractiveViewer(
          transformationController: _transformCtrl,
          minScale: 0.5,
          maxScale: 8.0,
          boundaryMargin: const EdgeInsets.all(double.infinity),
          onInteractionEnd: (_) {
            setState(() {
              _scale = _transformCtrl.value.getMaxScaleOnAxis();
            });
          },
          child: SizedBox.expand(
            child: Center(
              child: RotatedBox(
                quarterTurns: _quarterTurns,
                child: Image.file(
                  File(widget.imagePath),
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive Crop & Rotate Dialog before saving a picked design photo.
/// Uses Flutter's built-in `dart:ui` canvas so it works natively on all 4 platforms.
class AppPhotoCropRotateDialog extends StatefulWidget {
  final String sourcePath;
  final String outputDir;

  const AppPhotoCropRotateDialog({
    super.key,
    required this.sourcePath,
    required this.outputDir,
  });

  static Future<String?> show(
    BuildContext context, {
    required String sourcePath,
    required String outputDir,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AppPhotoCropRotateDialog(
        sourcePath: sourcePath,
        outputDir: outputDir,
      ),
    );
  }

  @override
  State<AppPhotoCropRotateDialog> createState() => _AppPhotoCropRotateDialogState();
}

class _AppPhotoCropRotateDialogState extends State<AppPhotoCropRotateDialog> {
  ui.Image? _decoded;
  int _quarterTurns = 0;
  // Normalized crop rect [0..1]
  double _left = 0.0;
  double _top = 0.0;
  double _right = 1.0;
  double _bottom = 1.0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    final bytes = await File(widget.sourcePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    if (mounted) setState(() => _decoded = frame.image);
  }

  void _applyAspect(double? aspectRatio) {
    if (_decoded == null) return;
    if (aspectRatio == null) {
      setState(() {
        _left = 0;
        _top = 0;
        _right = 1;
        _bottom = 1;
      });
      return;
    }
    final rotOdd = _quarterTurns.abs() % 2 == 1;
    final imgW = (rotOdd ? _decoded!.height : _decoded!.width).toDouble();
    final imgH = (rotOdd ? _decoded!.width : _decoded!.height).toDouble();
    final imgRatio = imgW / imgH;

    double wFrac = 1.0;
    double hFrac = 1.0;
    if (imgRatio > aspectRatio) {
      wFrac = aspectRatio / imgRatio;
    } else {
      hFrac = imgRatio / aspectRatio;
    }
    setState(() {
      _left = (1 - wFrac) / 2;
      _right = 1 - _left;
      _top = (1 - hFrac) / 2;
      _bottom = 1 - _top;
    });
  }

  Future<void> _saveCropped() async {
    final img = _decoded;
    if (img == null) return;
    setState(() => _saving = true);
    try {
      final rotOdd = _quarterTurns.abs() % 2 == 1;
      final rotW = (rotOdd ? img.height : img.width).toDouble();
      final rotH = (rotOdd ? img.width : img.height).toDouble();

      // First render rotated image into an intermediate picture
      final rotRec = ui.PictureRecorder();
      final rotCanvas = Canvas(rotRec);
      rotCanvas.translate(rotW / 2, rotH / 2);
      rotCanvas.rotate(_quarterTurns * math.pi / 2);
      rotCanvas.drawImage(
        img,
        Offset(-img.width / 2, -img.height / 2),
        Paint()..filterQuality = FilterQuality.high,
      );
      final rotatedImg = await rotRec.endRecording().toImage(rotW.round(), rotH.round());

      // Now crop normalized rect
      final cropX = (_left * rotW).clamp(0.0, rotW - 1);
      final cropY = (_top * rotH).clamp(0.0, rotH - 1);
      final cropW = ((_right - _left) * rotW).clamp(16.0, rotW - cropX);
      final cropH = ((_bottom - _top) * rotH).clamp(16.0, rotH - cropY);

      final cropRec = ui.PictureRecorder();
      final cropCanvas = Canvas(cropRec);
      cropCanvas.drawImageRect(
        rotatedImg,
        Rect.fromLTWH(cropX, cropY, cropW, cropH),
        Rect.fromLTWH(0, 0, cropW, cropH),
        Paint()..filterQuality = FilterQuality.high,
      );
      final finalImg = await cropRec.endRecording().toImage(cropW.round(), cropH.round());
      final byteData = await finalImg.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw StateError('Could not encode cropped image');

      final dir = Directory(widget.outputDir);
      if (!await dir.exists()) await dir.create(recursive: true);
      final outPath = p.join(
        dir.path,
        '${DateTime.now().millisecondsSinceEpoch}_${p.basenameWithoutExtension(widget.sourcePath)}.png',
      );
      await File(outPath).writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      if (mounted) Navigator.of(context).pop(outPath);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Crop & Rotate Photo'),
      content: SizedBox(
        width: 540,
        child: _decoded == null
            ? const SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.rotate_left, size: 17),
                          label: const Text('Rotate -90°'),
                          onPressed: () => setState(() => _quarterTurns = (_quarterTurns - 1) % 4),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.rotate_right, size: 17),
                          label: const Text('Rotate +90°'),
                          onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
                        ),
                        ActionChip(label: const Text('Full'), onPressed: () => _applyAspect(null)),
                        ActionChip(label: const Text('3:4 Suit'), onPressed: () => _applyAspect(3 / 4)),
                        ActionChip(label: const Text('1:1 Square'), onPressed: () => _applyAspect(1.0)),
                        ActionChip(label: const Text('4:3 Wide'), onPressed: () => _applyAspect(4 / 3)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 300,
                      width: double.infinity,
                      child: LayoutBuilder(
                        builder: (_, constraints) {
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                color: Colors.black12,
                                child: RotatedBox(
                                  quarterTurns: _quarterTurns,
                                  child: Image.file(
                                    File(widget.sourcePath),
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _CropOverlayPainter(
                                    left: _left,
                                    top: _top,
                                    right: _right,
                                    bottom: _bottom,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const SizedBox(width: 55, child: Text('Left/Right', style: TextStyle(fontSize: 11.5))),
                        Expanded(
                          child: RangeSlider(
                            values: RangeValues(_left, _right),
                            min: 0,
                            max: 1,
                            onChanged: (v) {
                              if (v.end - v.start >= 0.1) {
                                setState(() {
                                  _left = v.start;
                                  _right = v.end;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 55, child: Text('Top/Bot', style: TextStyle(fontSize: 11.5))),
                        Expanded(
                          child: RangeSlider(
                            values: RangeValues(_top, _bottom),
                            min: 0,
                            max: 1,
                            onChanged: (v) {
                              if (v.end - v.start >= 0.1) {
                                setState(() {
                                  _top = v.start;
                                  _bottom = v.end;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.check),
          label: Text(_saving ? 'Saving...' : 'Apply & Save'),
          onPressed: _saving || _decoded == null ? null : _saveCropped,
        ),
      ],
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const _CropOverlayPainter({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      left * size.width,
      top * size.height,
      right * size.width,
      bottom * size.height,
    );
    final darkPaint = Paint()..color = Colors.black.withValues(alpha: 0.45);
    final full = Offset.zero & size;
    final path = Path.combine(
      PathOperation.difference,
      Path()..addRect(full),
      Path()..addRect(rect),
    );
    canvas.drawPath(path, darkPaint);
    final border = Paint()
      ..color = AppColors.info
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(rect, border);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter old) =>
      old.left != left || old.top != top || old.right != right || old.bottom != bottom;
}

