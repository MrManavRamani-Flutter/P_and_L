import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../app_progress_bar.dart';
import 'app_bar_chart.dart';

/// Pure-Flutter Horizontal Comparison Bar Chart (Machine-wise ranking,
/// top designs, category expenses). Zero text clipping.
class AppHorizontalBarChart extends StatelessWidget {
  final List<ChartDatum> items;

  const AppHorizontalBarChart({
    super.key,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Text(
        'No comparison data available.',
        softWrap: true,
        style: TextStyle(color: AppColors.textSecondary),
      );
    }

    final maxVal = items.fold<double>(0, (m, i) => math.max(m, i.value.abs()));
    final safeMax = maxVal <= 0 ? 1.0 : maxVal;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: AppProgressBar(
                label: item.label,
                valueText: item.valueText ?? item.value.toStringAsFixed(0),
                progress: (item.value.abs() / safeMax).clamp(0.0, 1.0),
                color: item.color,
                height: 12,
              ),
            ),
          )
          .toList(),
    );
  }
}

