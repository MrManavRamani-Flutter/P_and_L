import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/branding/app_theme_service.dart';
import '../../services/security/app_lock_service.dart';
import '../widgets/widgets.dart';

/// Tabbed Settings screen cleanly separating:
/// 1. General  (Software / App Name)
/// 2. Theme    (Light/Dark Mode + 5 Global Color Presets)
/// 3. Security (App Lock ON/OFF, PIN, Reset & Forgot Recovery)
class SettingsScreen extends StatefulWidget {
  final VoidCallback onLockNow;

  const SettingsScreen({super.key, required this.onLockNow});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _appNameCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _questionCtrl = TextEditingController(text: 'What is your factory city name?');
  final _answerCtrl = TextEditingController();
  final _currentPinCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  bool _lockEnabled = false;
  bool _hasPin = false;

  @override
  void initState() {
    super.initState();
    _appNameCtrl.text = AppBrandingService.instance.currentAppName;
    _load();
  }

  @override
  void dispose() {
    _appNameCtrl.dispose();
    _pinCtrl.dispose();
    _questionCtrl.dispose();
    _answerCtrl.dispose();
    _currentPinCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final enabled = await AppLockService.instance.isLockEnabled();
    final hasPin = await AppLockService.instance.hasPinConfigured();
    if (!mounted) return;
    setState(() {
      _lockEnabled = enabled;
      _hasPin = hasPin;
    });
  }

  Future<void> _saveAppName() async {
    final name = _appNameCtrl.text.trim();
    if (name.isEmpty) {
      AppSnackbar.warning(context, 'App name cannot be empty.');
      return;
    }
    await AppBrandingService.instance.setAppName(name);
    if (!mounted) return;
    AppSnackbar.success(context, 'Software name updated to "$name"!');
  }

  Future<void> _resetAppName() async {
    await AppBrandingService.instance.resetToDefault();
    _appNameCtrl.text = AppBrandingService.instance.currentAppName;
    if (!mounted) return;
    AppSnackbar.info(context, 'Software name reset to default.');
  }

  Future<void> _setupLock() async {
    final pin = _pinCtrl.text.trim();
    final question = _questionCtrl.text.trim();
    final answer = _answerCtrl.text.trim();
    if (pin.length < 4 || question.isEmpty || answer.isEmpty) {
      AppSnackbar.warning(context, 'Enter PIN (4+ chars), security question, and answer.');
      return;
    }
    try {
      await AppLockService.instance.setupLock(
        pin: pin,
        securityQuestion: question,
        securityAnswer: answer,
      );
      _pinCtrl.clear();
      _answerCtrl.clear();
      await _load();
      if (!mounted) return;
      AppSnackbar.success(context, 'App Lock enabled! Next launch will ask for PIN.');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not save lock: $e');
    }
  }

  Future<void> _toggleLock(bool enable) async {
    if (enable && !_hasPin) {
      AppSnackbar.warning(
        context,
        'Pehle niche PIN + Security Answer enter karke "Save PIN & Enable Lock" dabaein.',
      );
      return;
    }
    try {
      await AppLockService.instance.setLockEnabled(enable);
      await _load();
      if (!mounted) return;
      AppSnackbar.success(context, enable ? 'App Lock turned ON.' : 'App Lock turned OFF.');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Could not update lock state: $e');
    }
  }

  Future<void> _changePin() async {
    final cur = _currentPinCtrl.text.trim();
    final next = _newPinCtrl.text.trim();
    if (next.length < 4) {
      AppSnackbar.warning(context, 'New PIN must be at least 4 characters/digits.');
      return;
    }
    final ok = await AppLockService.instance.changePin(currentPin: cur, newPin: next);
    if (!mounted) return;
    if (ok) {
      _currentPinCtrl.clear();
      _newPinCtrl.clear();
      AppSnackbar.success(context, 'PIN updated successfully!');
    } else {
      AppSnackbar.error(context, 'Current PIN is incorrect.');
    }
  }

  Future<void> _resetLockCompletely() async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Reset App Lock?',
      message: 'This will remove the saved PIN and security question.',
      confirmLabel: 'Reset Lock',
      destructive: true,
    );
    if (!confirmed) return;
    await AppLockService.instance.clearLockCompletely();
    await _load();
    if (!mounted) return;
    AppSnackbar.warning(context, 'App Lock has been reset.');
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.tune_outlined), text: 'General'),
                Tab(icon: Icon(Icons.palette_outlined), text: 'Theme'),
                Tab(icon: Icon(Icons.security_outlined), text: 'Security'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildGeneralTab(),
                _buildThemeTab(),
                _buildSecurityTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeneralTab() {
    return AppPageContainer(
      title: 'General Settings',
      subtitle: 'Customize software branding & display name',
      children: [
        AppSectionCard(
          title: 'App / Software Name',
          subtitle: 'Updates LIVE everywhere without restarting',
          icon: Icons.badge_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppTextField(
                controller: _appNameCtrl,
                label: 'Display Name',
                hint: 'e.g. OM MAVTAR Stock & P&L',
                prefixIcon: Icons.storefront_outlined,
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  AppPrimaryButton(
                    label: 'Save Name',
                    icon: Icons.save_outlined,
                    onPressed: _saveAppName,
                  ),
                  AppSecondaryButton(
                    label: 'Reset Default',
                    icon: Icons.restart_alt,
                    onPressed: _resetAppName,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildThemeTab() {
    return ValueListenableBuilder<AppThemeState>(
      valueListenable: AppThemeService.instance.stateNotifier,
      builder: (context, themeState, _) {
        return AppPageContainer(
          title: 'Global App Theme',
          subtitle: 'Changes the ENTIRE app UI (AppBar, Sidebar, Cards, Tables & Buttons)',
          children: [
            AppSectionCard(
              title: 'Appearance Mode',
              icon: themeState.isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text('Enable Dark Mode (Entire App)', softWrap: true),
                  ),
                  Switch(
                    value: themeState.isDark,
                    onChanged: (val) async {
                      await AppThemeService.instance.setDarkMode(val);
                      if (!mounted) return;
                      AppSnackbar.success(
                        context,
                        val ? 'Dark Mode applied to entire app!' : 'Light Mode applied!',
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppSectionCard(
              title: 'Brand Color Presets',
              subtitle: 'Tap any color to apply across all screens immediately',
              icon: Icons.color_lens_outlined,
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.md,
                children: AppColorPreset.values.map((preset) {
                  final temp = AppThemeState(preset: preset, isDark: themeState.isDark);
                  final selected = preset == themeState.preset;
                  return InkWell(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    onTap: () async {
                      await AppThemeService.instance.setPreset(preset);
                      if (!mounted) return;
                      AppSnackbar.success(context, 'Theme set to ${temp.label}!');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: temp.primaryColor.withValues(alpha: selected ? 0.16 : 0.06),
                        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(
                          color: selected ? temp.primaryColor : AppColors.border,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(radius: 10, backgroundColor: temp.primaryColor),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            temp.label,
                            style: TextStyle(
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.check_circle, size: 17, color: temp.primaryColor),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSecurityTab() {
    return AppPageContainer(
      title: 'Security & App Lock',
      subtitle: 'Manage startup PIN lock, reset PIN, and offline recovery',
      actions: [
        AppStatusBadge(
          label: _lockEnabled ? 'Lock ON' : 'Lock OFF',
          tone: _lockEnabled ? AppStatusTone.success : AppStatusTone.warning,
          icon: _lockEnabled ? Icons.lock_outline : Icons.lock_open_outlined,
        ),
        if (_lockEnabled)
          AppSecondaryButton(
            label: 'Lock Now',
            icon: Icons.lock_outline,
            onPressed: widget.onLockNow,
          ),
      ],
      children: [
        AppSectionCard(
          title: 'App Lock Control',
          subtitle: 'When ON, login screen appears every time the app is reopened',
          icon: Icons.security_outlined,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(child: Text('Enable Startup PIN Lock', softWrap: true)),
              Switch(value: _lockEnabled, onChanged: _toggleLock),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (!_hasPin)
          AppSectionCard(
            title: 'Set Up PIN & Offline Forgot Recovery',
            subtitle: 'Stored securely as salted SHA-256 hash — works 100% offline',
            icon: Icons.password_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: _pinCtrl,
                  label: 'New PIN / Passcode',
                  hint: 'Minimum 4 digits/chars',
                  prefixIcon: Icons.lock_outline,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _questionCtrl,
                  label: 'Security Question (For Forgot PIN)',
                  prefixIcon: Icons.help_outline,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _answerCtrl,
                  label: 'Security Answer',
                  hint: 'Remember this answer for offline recovery',
                  prefixIcon: Icons.question_answer_outlined,
                ),
                const SizedBox(height: AppSpacing.md),
                AppPrimaryButton(
                  label: 'Save PIN & Enable Lock',
                  icon: Icons.save_outlined,
                  onPressed: _setupLock,
                ),
              ],
            ),
          )
        else
          AppSectionCard(
            title: 'Change or Reset PIN',
            icon: Icons.lock_reset_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ResponsiveGrid(
                  minItemWidth: 220,
                  maxColumns: 2,
                  children: [
                    AppTextField(
                      controller: _currentPinCtrl,
                      label: 'Current PIN',
                      prefixIcon: Icons.lock_outline,
                    ),
                    AppTextField(
                      controller: _newPinCtrl,
                      label: 'New PIN',
                      prefixIcon: Icons.fiber_pin_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    AppPrimaryButton(
                      label: 'Change PIN',
                      icon: Icons.save_outlined,
                      onPressed: _changePin,
                    ),
                    AppDangerButton(
                      label: 'Reset Lock',
                      icon: Icons.restart_alt,
                      onPressed: _resetLockCompletely,
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
