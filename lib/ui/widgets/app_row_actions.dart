import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';

/// Consistent Edit & Delete action buttons for Excel-format data table rows.
class AppRowActions extends StatelessWidget {
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const AppRowActions({
    super.key,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final editColor = isDark ? const Color(0xFF93C5FD) : AppColors.navyPrimary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onEdit != null)
          IconButton(
            tooltip: 'Edit',
            visualDensity: VisualDensity.compact,
            onPressed: onEdit,
            icon: Icon(Icons.edit_outlined, size: 19, color: editColor),
          ),
        if (onEdit != null && onDelete != null) const SizedBox(width: AppSpacing.xs),
        if (onDelete != null)
          IconButton(
            tooltip: 'Delete (Soft Delete)',
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.loss),
          ),
      ],
    );
  }
}

