import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

enum AppStatusTone { neutral, info, success, warning, danger }

/// Readable semantic status pill (e.g. Paid, Pending, Synced, Profit, Loss).
/// Uses full wrapping text — NEVER truncates with ellipsis.
class AppStatusBadge extends StatelessWidget {
  final String label;
  final AppStatusTone tone;
  final IconData? icon;

  const AppStatusBadge({
    super.key,
    required this.label,
    this.tone = AppStatusTone.neutral,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (Color fg, Color lightBg) = switch (tone) {
      AppStatusTone.success => (AppColors.profit, AppColors.profitBg),
      AppStatusTone.danger => (AppColors.loss, AppColors.lossBg),
      AppStatusTone.warning => (AppColors.warning, AppColors.warningBg),
      AppStatusTone.info => (AppColors.info, AppColors.infoBg),
      AppStatusTone.neutral => (AppColors.textSecondary, AppColors.surfaceMuted),
    };
    final effectiveFg = isDark
        ? switch (tone) {
            AppStatusTone.success => const Color(0xFF6EE7B7),
            AppStatusTone.danger => const Color(0xFFFCA5A5),
            AppStatusTone.warning => const Color(0xFFFCD34D),
            AppStatusTone.info => const Color(0xFF93C5FD),
            AppStatusTone.neutral => const Color(0xFFE2E8F0),
          }
        : fg;
    final effectiveBg = isDark ? fg.withValues(alpha: 0.22) : lightBg;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: Border.all(color: effectiveFg.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: effectiveFg),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                color: effectiveFg,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

