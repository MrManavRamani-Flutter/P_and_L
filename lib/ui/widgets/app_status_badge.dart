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
    final (Color fg, Color bg) = switch (tone) {
      AppStatusTone.success => (AppColors.profit, AppColors.profitBg),
      AppStatusTone.danger => (AppColors.loss, AppColors.lossBg),
      AppStatusTone.warning => (AppColors.warning, AppColors.warningBg),
      AppStatusTone.info => (AppColors.info, AppColors.infoBg),
      AppStatusTone.neutral => (AppColors.textSecondary, AppColors.surfaceMuted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                color: fg,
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

