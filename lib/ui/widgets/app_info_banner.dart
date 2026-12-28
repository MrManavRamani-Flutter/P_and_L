import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import 'app_status_badge.dart';

/// Soft callout banner for calculation explanations, backup warnings, and tips.
/// All text wraps cleanly with zero clipping.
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
    final (Color accent, Color bg) = switch (tone) {
      AppStatusTone.success => (AppColors.profit, AppColors.profitBg),
      AppStatusTone.danger => (AppColors.loss, AppColors.lossBg),
      AppStatusTone.warning => (AppColors.warning, AppColors.warningBg),
      AppStatusTone.info => (AppColors.navyPrimary, AppColors.accentSoft),
      AppStatusTone.neutral => (AppColors.textSecondary, AppColors.surfaceMuted),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  softWrap: true,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  softWrap: true,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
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

