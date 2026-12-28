import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import 'app_status_badge.dart';

/// Soft callout banner — 100% Light & Dark theme aware with strong contrast.
class AppInfoBanner extends StatelessWidget {
  final String title;
  final String message;
  final AppStatusTone tone;
  final IconData icon;
  final Widget? trailing;

  const AppInfoBanner({
    super.key,
    required this.title,
    required this.message,
    this.tone = AppStatusTone.info,
    this.icon = Icons.info_outline,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final (Color accent, Color lightBg) = switch (tone) {
      AppStatusTone.success => (AppColors.profit, AppColors.profitBg),
      AppStatusTone.danger => (AppColors.loss, AppColors.lossBg),
      AppStatusTone.warning => (AppColors.warning, AppColors.warningBg),
      AppStatusTone.info => (theme.colorScheme.primary, AppColors.accentSoft),
      AppStatusTone.neutral => (AppColors.textSecondary, AppColors.surfaceMuted),
    };

    final titleColor = isDark ? Colors.white : accent;
    final bg = isDark ? accent.withValues(alpha: 0.22) : lightBg;
    final bodyColor = isDark ? const Color(0xFFE2E8F0) : AppColors.textPrimary;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: titleColor, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  softWrap: true,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: titleColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  softWrap: true,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: bodyColor,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
