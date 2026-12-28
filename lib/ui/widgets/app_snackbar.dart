import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import 'app_status_badge.dart';

/// Unified application snackbar helper with automatic dismiss delay.
/// Use this EVERYWHERE instead of raw `ScaffoldMessenger.of(context).showSnackBar`.
class AppSnackbar {
  AppSnackbar._();

  static const Duration defaultDuration = Duration(milliseconds: 2500);

  static void success(
    BuildContext context,
    String message, {
    Duration duration = defaultDuration,
  }) =>
      _show(context, message, AppStatusTone.success, Icons.check_circle_outline, duration);

  static void error(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 4),
  }) =>
      _show(context, message, AppStatusTone.danger, Icons.error_outline, duration);

  static void warning(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) =>
      _show(context, message, AppStatusTone.warning, Icons.warning_amber_rounded, duration);

  static void info(
    BuildContext context,
    String message, {
    Duration duration = defaultDuration,
  }) =>
      _show(context, message, AppStatusTone.info, Icons.info_outline, duration);

  static void _show(
    BuildContext context,
    String message,
    AppStatusTone tone,
    IconData icon,
    Duration duration,
  ) {
    final Color bg = switch (tone) {
      AppStatusTone.success => AppColors.profit,
      AppStatusTone.danger => AppColors.loss,
      AppStatusTone.warning => AppColors.warning,
      AppStatusTone.info => AppColors.navyPrimary,
      AppStatusTone.neutral => AppColors.textPrimary,
    };

    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: bg,
          duration: duration,
          dismissDirection: DismissDirection.horizontal,
          margin: const EdgeInsets.all(AppSpacing.md),
          content: Row(
            children: [
              Icon(icon, color: AppColors.textOnPrimary, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  softWrap: true,
                  style: const TextStyle(
                    color: AppColors.textOnPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }
}
