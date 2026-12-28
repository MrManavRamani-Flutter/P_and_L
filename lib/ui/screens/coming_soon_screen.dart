import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../widgets/widgets.dart';

/// Dedicated responsive "Coming Soon" screen for upcoming modules/features.
class ComingSoonScreen extends StatelessWidget {
  final String featureTitle;
  final String description;
  final String plannedVersion;
  final VoidCallback? onBack;

  const ComingSoonScreen({
    super.key,
    required this.featureTitle,
    this.description =
        'This module is planned and will be added cleanly in an upcoming update with full offline & Google Drive sync support.',
    this.plannedVersion = 'Upcoming Version',
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: AppSectionCard(
              title: featureTitle,
              subtitle: 'Status: In Roadmap',
              icon: Icons.rocket_launch_outlined,
              actions: [
                AppStatusBadge(
                  label: plannedVersion,
                  tone: AppStatusTone.info,
                  icon: Icons.schedule_outlined,
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppInfoBanner(
                    title: 'Coming Soon',
                    message: description,
                    tone: AppStatusTone.info,
                    icon: Icons.auto_awesome_outlined,
                  ),
                  if (onBack != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    AppSecondaryButton(
                      label: 'Go Back',
                      icon: Icons.arrow_back,
                      fullWidth: true,
                      onPressed: onBack,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

