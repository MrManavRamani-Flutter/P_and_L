import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'services/branding/app_branding_service.dart';
import 'services/branding/app_theme_service.dart';
import 'services/security/app_lock_service.dart';
import 'services/security/audit_log_service.dart';
import 'ui/screens/app_loading_screen.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/lock_screen.dart';
import 'ui/screens/profile_setup_screen.dart';

/// Root app widget with startup Lock Gate.
///
/// Session unlock is strictly in-memory, so every time the app is closed and
/// reopened with Lock enabled, [LockScreen] ALWAYS appears first.
class EmbroideryProApp extends StatefulWidget {
  const EmbroideryProApp({super.key});

  @override
  State<EmbroideryProApp> createState() => _EmbroideryProAppState();
}

class _EmbroideryProAppState extends State<EmbroideryProApp> {
  bool _checkingLock = true;
  bool _needsProfile = false;
  bool _needsUnlock = false;

  @override
  void initState() {
    super.initState();
    _checkLock();
  }

  Future<void> _checkLock() async {
    final hasProfile = await AuditLogService.instance.hasCompletedProfile();
    final enabled = await AppLockService.instance.isLockEnabled();
    final hasPin = await AppLockService.instance.hasPinConfigured();
    if (!mounted) return;
    setState(() {
      _needsProfile = !hasProfile;
      _needsUnlock = enabled && hasPin && !AppLockService.instance.isUnlockedThisSession;
      _checkingLock = false;
    });
  }

  void _lockNow() {
    AppLockService.instance.lockNow();
    setState(() => _needsUnlock = true);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppBrandingService.instance.appNameNotifier,
      builder: (context, appName, _) {
        return ValueListenableBuilder<Color>(
          valueListenable: AppBrandingService.instance.brandColorNotifier,
          builder: (context, brandColor, _) => ValueListenableBuilder<bool>(
            valueListenable: AppThemeService.instance.isDarkNotifier,
            builder: (context, isDark, _) {
              return MaterialApp(
                title: appName,
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(
                  primary: brandColor,
                  isDark: isDark,
                ),
                home: _checkingLock
                    ? const AppLoadingScreen(message: 'Checking security lock settings...')
                    : _needsProfile
                        ? ProfileSetupScreen(
                            onCompleted: () => setState(() {
                              _needsProfile = false;
                              _needsUnlock = false;
                            }),
                          )
                        : _needsUnlock
                            ? LockScreen(onUnlocked: () => setState(() => _needsUnlock = false))
                            : HomeShell(onLockNow: _lockNow),
              );
            },
          ),
        );
      },
    );
  }
}
