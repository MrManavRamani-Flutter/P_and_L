import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../widgets/widgets.dart';

/// Dedicated responsive "No Data Found" screen reusable anywhere in the app.
class NoDataScreen extends StatelessWidget {
  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  const NoDataScreen({
    super.key,
    this.title = 'No Data Found',
    this.message =
        'There are no records matching this view right now. Add a new entry or adjust your filter to see data.',
    this.icon = Icons.search_off_outlined,
    this.actionLabel,
    this.actionIcon = Icons.refresh,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppEmptyState(
              icon: icon,
              title: title,
              message: message,
              action: (actionLabel != null && onAction != null)
                  ? AppPrimaryButton(
                      label: actionLabel!,
                      icon: actionIcon,
                      onPressed: onAction,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

