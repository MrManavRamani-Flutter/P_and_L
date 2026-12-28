import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

/// Responsive KPI / Summary Card.
///
/// Design rule: NEVER clips or ellipsizes text (`softWrap: true` everywhere).
/// Long titles, large currency numbers, and subtitles wrap cleanly.
class SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final Color accentColor;
  final Color? tintBackground;
  final IconData icon;
  final VoidCallback? onTap;

  const SummaryCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.accentColor,
    this.tintBackground,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textTheme = theme.textTheme;
    final secondary = isDark ? const Color(0xFFCBD5E1) : AppColors.textSecondary;
    final muted = isDark ? const Color(0xFF94A3B8) : AppColors.textMuted;
    final badgeBg = isDark
        ? accentColor.withValues(alpha: 0.22)
        : (tintBackground ?? accentColor.withValues(alpha: 0.10));

    final cardBody = Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: Icon(icon, color: accentColor, size: 18),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    title,
                    softWrap: true,
                    style: textTheme.labelMedium?.copyWith(
                      color: secondary,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            value,
            softWrap: true,
            style: textTheme.headlineMedium?.copyWith(
              color: accentColor,
              fontWeight: FontWeight.w700,
              fontSize: 21,
              height: 1.25,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle!,
              softWrap: true,
              style: textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );

    return Card(
      child: onTap == null
          ? cardBody
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              child: cardBody,
            ),
    );
  }
}
