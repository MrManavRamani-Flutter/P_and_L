import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// Data point for [AppBarChart] and [AppHorizontalBarChart].
class ChartDatum {
  final String label;
  final double value;
  final String? valueText;
  final Color color;

  const ChartDatum({
    required this.label,
    required this.value,
    this.valueText,
    this.color = AppColors.navyPrimary,
  });
}

/// Pure-Flutter responsive Vertical Bar Chart (works identically on
/// Windows, macOS, Android, and iOS with zero native plugin issues).
class AppBarChart extends StatelessWidget {
  final List<ChartDatum> data;
  final double barAreaHeight;
  final double minItemWidth;

  const AppBarChart({
    super.key,
    required this.data,
    this.barAreaHeight = 160,
    this.minItemWidth = 72,
  });

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: Text('No chart data available.', softWrap: true),
      );
    }

    final maxValue = data.fold<double>(0, (m, d) => math.max(m, d.value.abs()));
    final safeMax = maxValue <= 0 ? 1.0 : maxValue;

    return LayoutBuilder(
      builder: (context, constraints) {
        final neededW = data.length * minItemWidth;
        final chartW = constraints.maxWidth > neededW ? constraints.maxWidth : neededW;

        return Scrollbar(
          thumbVisibility: constraints.maxWidth < neededW,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: chartW,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: data.map((d) {
                  final ratio = (d.value.abs() / safeMax).clamp(0.0, 1.0);
                  final barH = math.max(6.0, ratio * (barAreaHeight - 28));
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            d.valueText ?? d.value.toStringAsFixed(0),
                            softWrap: true,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Container(
                            height: barH,
                            width: 28,
                            decoration: BoxDecoration(
                              color: d.color,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(AppSpacing.radiusSm),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs + 2),
                          Text(
                            d.label,
                            softWrap: true,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }
}
