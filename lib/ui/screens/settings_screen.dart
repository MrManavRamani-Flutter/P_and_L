import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/branding/app_preferences_service.dart';
import '../../services/branding/app_theme_service.dart';
import '../../services/security/app_lock_service.dart';
import '../widgets/widgets.dart';

/// Tabbed Settings screen with ONLY 2 clean tabs:
/// 1. General  (Software Name + Light / Dark Mode toggle)
/// 2. Security (App Lock ON/OFF, PIN, Reset & Forgot Recovery)
class SettingsScreen extends StatefulWidget {
  final VoidCallback onLockNow;

  const SettingsScreen({super.key, required this.onLockNow});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _appNameCtrl = TextEditingController();
  final _defaultRowsCtrl = TextEditingController();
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
    _defaultRowsCtrl.text = AppPreferencesService.instance.defaultRowsPerPage.toString();
    _load();
  }

  @override
  void dispose() {
    _appNameCtrl.dispose();
    _defaultRowsCtrl.dispose();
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

  Future<void> _saveDefaultRows([int? preset]) async {
    final parsed = preset ?? int.tryParse(_defaultRowsCtrl.text.trim());
    if (parsed == null || parsed < 1 || parsed > 500) {
      AppSnackbar.warning(context, 'Enter a valid row count between 1 and 500.');
      return;
    }
    _defaultRowsCtrl.text = parsed.toString();
    await AppPreferencesService.instance.setDefaultRowsPerPage(parsed);
    if (!mounted) return;
    AppSnackbar.success(context, 'Default table rows set to $parsed across all screens!');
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
      length: 2,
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
                Tab(icon: Icon(Icons.security_outlined), text: 'Security'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildGeneralTab(),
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
      subtitle: 'Software display name and Light / Dark mode',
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
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Default Table Rows / Page',
          subtitle: 'Applies globally to every table (Stock, In/Sale, Silai, EMB, Export)',
          icon: Icons.table_rows_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 180,
                    child: AppTextField(
                      controller: _defaultRowsCtrl,
                      label: 'Custom Row Count (1–500)',
                      hint: 'e.g. 20',
                      prefixIcon: Icons.format_list_numbered,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveDefaultRows(),
                    ),
                  ),
                  AppPrimaryButton(
                    label: 'Save Count',
                    icon: Icons.save_outlined,
                    onPressed: () => _saveDefaultRows(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [10, 25, 50, 100].map((n) {
                  return AppSecondaryButton(
                    label: '$n rows',
                    onPressed: () => _saveDefaultRows(n),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        ValueListenableBuilder<bool>(
          valueListenable: AppThemeService.instance.isDarkNotifier,
          builder: (context, isDark, _) {
            return AppSectionCard(
              title: 'Appearance',
              subtitle: 'Switch between Light Mode and Dark Mode',
              icon: isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      isDark ? 'Dark Mode (ON)' : 'Light Mode (ON)',
                      softWrap: true,
                    ),
                  ),
                  Switch(
                    value: isDark,
                    onChanged: (val) async {
                      await AppThemeService.instance.setDarkMode(val);
                      if (!mounted) return;
                      AppSnackbar.success(
                        context,
                        val ? 'Dark Mode applied!' : 'Light Mode applied!',
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ],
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
                  obscureText: true,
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
                      obscureText: true,
                    ),
                    AppTextField(
                      controller: _newPinCtrl,
                      label: 'New PIN',
                      prefixIcon: Icons.fiber_pin_outlined,
                      obscureText: true,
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
