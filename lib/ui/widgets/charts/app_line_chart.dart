import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import 'app_bar_chart.dart';

/// Pure-Flutter responsive Line / Area Trend Chart (for daily/monthly P&L trend).
/// Works identically on Windows, macOS, Android, and iOS.
class AppLineChart extends StatelessWidget {
  final List<ChartDatum> points;
  final Color lineColor;
  final double height;

  const AppLineChart({
    super.key,
    required this.points,
    this.lineColor = AppColors.navyPrimary,
    this.height = 170,
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: Text('Add at least 2 periods to display trend line.', softWrap: true),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          height: height,
          child: CustomPaint(
            painter: _LineChartPainter(points: points, lineColor: lineColor),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: points
              .map(
                (pt) => Flexible(
                  child: Text(
                    pt.label,
                    softWrap: true,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<ChartDatum> points;
  final Color lineColor;

  _LineChartPainter({required this.points, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 12.0;
    const padY = 16.0;
    final usableW = size.width - padX * 2;
    final usableH = size.height - padY * 2;

    double minV = points.first.value;
    double maxV = points.first.value;
    for (final pt in points) {
      minV = math.min(minV, pt.value);
      maxV = math.max(maxV, pt.value);
    }
    final span = (maxV - minV) == 0 ? 1.0 : (maxV - minV);

    final gridPaint = Paint()
      ..color = AppColors.divider
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final y = padY + (usableH / 3) * i;
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }

    final coords = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = padX + (usableW * i / (points.length - 1));
      final norm = (points[i].value - minV) / span;
      final y = padY + usableH - (norm * usableH);
      coords.add(Offset(x, y));
    }

    final areaPath = Path()..moveTo(coords.first.dx, size.height - padY);
    for (final c in coords) {
      areaPath.lineTo(c.dx, c.dy);
    }
    areaPath.lineTo(coords.last.dx, size.height - padY);
    areaPath.close();

    final areaPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    canvas.drawPath(areaPath, areaPaint);

    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 1; i < coords.length; i++) {
      linePath.lineTo(coords[i].dx, coords[i].dy);
    }
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, linePaint);

    final dotPaint = Paint()..color = lineColor;
    final dotBorder = Paint()
      ..color = AppColors.surface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final c in coords) {
      canvas.drawCircle(c, 4.5, dotPaint);
      canvas.drawCircle(c, 4.5, dotBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor;
}
