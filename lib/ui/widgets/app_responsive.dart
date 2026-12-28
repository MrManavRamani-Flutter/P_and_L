import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';

/// Helper utilities for responsive layout across Windows, macOS, Android & iOS.
class AppResponsive {
  AppResponsive._();

  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AppSpacing.mobileMax;

  static bool isTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= AppSpacing.mobileMax && w < AppSpacing.tabletMax;
  }

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= AppSpacing.tabletMax;
}

/// Auto-wrapping responsive grid that adjusts column count to available width.
/// Never clips or overflows children, and keeps all card content fully visible.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minItemWidth;
  final double spacing;
  final double runSpacing;
  final int maxColumns;

  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minItemWidth = 240,
    this.spacing = AppSpacing.md,
    this.runSpacing = AppSpacing.md,
    this.maxColumns = 4,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final rawCols = ((maxW + spacing) / (minItemWidth + spacing)).floor();
        final cols = rawCols.clamp(1, maxColumns);
        final itemWidth = (maxW - (spacing * (cols - 1))) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: children
              .map(
                (child) => SizedBox(
                  width: cols == 1 ? maxW : itemWidth,
                  child: child,
                ),
              )
              .toList(),
        );
      },
    );
  }
}

