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
/// Every card in the same row shares the EXACT same height (`IntrinsicHeight`)
/// and width, so KPI cards never look jagged or uneven.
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
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final rawCols = ((maxW + spacing) / (minItemWidth + spacing)).floor();
        final cols = rawCols.clamp(1, maxColumns);

        if (cols == 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: runSpacing),
                children[i],
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          if (i > 0) rows.add(SizedBox(height: runSpacing));
          final rowChildren = <Widget>[];
          for (var c = 0; c < cols; c++) {
            if (c > 0) rowChildren.add(SizedBox(width: spacing));
            final idx = i + c;
            rowChildren.add(
              Expanded(
                child: idx < children.length ? children[idx] : const SizedBox.shrink(),
              ),
            );
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rowChildren,
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

