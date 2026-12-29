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
  final bool selected;

  const SummaryCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    required this.accentColor,
    this.tintBackground,
    required this.icon,
    this.onTap,
    this.selected = false,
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

    final cardBody = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 124),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md + 2,
          vertical: AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  ),
                  child: Icon(icon, color: accentColor, size: 18),
                ),
                const SizedBox(width: AppSpacing.sm + 2),
                Expanded(
                  child: Text(
                    title,
                    softWrap: true,
                    style: textTheme.labelMedium?.copyWith(
                      color: secondary,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm + 4),
            Text(
              value,
              softWrap: true,
              style: textTheme.headlineMedium?.copyWith(
                color: accentColor,
                fontWeight: FontWeight.w700,
                fontSize: 22,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              (subtitle != null && subtitle!.isNotEmpty) ? subtitle! : ' ',
              softWrap: true,
              style: textTheme.bodySmall?.copyWith(
                color: muted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        side: BorderSide(
          color: selected ? accentColor : theme.dividerColor,
          width: selected ? 2.0 : 1.0,
        ),
      ),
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
