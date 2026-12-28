import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';

/// Responsive label–value row — 100% Light & Dark theme aware.
class AppStatRow extends StatelessWidget {
  final String label;
  final String value;
  final String? helper;
  final bool emphasize;
  final Color? valueColor;
  final Color? backgroundColor;

  const AppStatRow({
    super.key,
    required this.label,
    required this.value,
    this.helper,
    this.emphasize = false,
    this.valueColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final secondary = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);

    final labelStyle = (emphasize ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium)?.copyWith(
      color: emphasize ? onSurface : secondary,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
    );
    final valueStyle = (emphasize ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)?.copyWith(
      color: valueColor ?? onSurface,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
    );

    final effectiveBg = backgroundColor == null
        ? null
        : (isDark ? theme.colorScheme.primary.withValues(alpha: 0.20) : backgroundColor);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      decoration: effectiveBg == null
          ? null
          : BoxDecoration(
              color: effectiveBg,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 300) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, softWrap: true, style: labelStyle),
                if (helper != null) ...[
                  const SizedBox(height: 2),
                  Text(helper!, softWrap: true, style: theme.textTheme.bodySmall?.copyWith(color: secondary)),
                ],
                const SizedBox(height: AppSpacing.xs),
                Text(value, softWrap: true, style: valueStyle),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, softWrap: true, style: labelStyle),
                    if (helper != null) ...[
                      const SizedBox(height: 2),
                      Text(helper!, softWrap: true, style: theme.textTheme.bodySmall?.copyWith(color: secondary)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Flexible(
                child: Text(value, softWrap: true, textAlign: TextAlign.end, style: valueStyle),
              ),
            ],
          );
        },
      ),
    );
  }
}
