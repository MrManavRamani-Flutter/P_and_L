import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

/// Responsive label–value row for P&L statements and calculation breakdowns.
/// Automatically stacks vertically on very narrow screens so NO text is clipped.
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
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = (emphasize ? textTheme.titleSmall : textTheme.bodyMedium)?.copyWith(
      color: emphasize ? AppColors.textPrimary : AppColors.textSecondary,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
    );
    final valueStyle = (emphasize ? textTheme.titleMedium : textTheme.bodyMedium)?.copyWith(
      color: valueColor ?? AppColors.textPrimary,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      decoration: backgroundColor == null
          ? null
          : BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 300;
          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, softWrap: true, style: labelStyle),
                if (helper != null) ...[
                  const SizedBox(height: 2),
                  Text(helper!, softWrap: true, style: textTheme.bodySmall),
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
                      Text(helper!, softWrap: true, style: textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Flexible(
                child: Text(
                  value,
                  softWrap: true,
                  textAlign: TextAlign.end,
                  style: valueStyle,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

