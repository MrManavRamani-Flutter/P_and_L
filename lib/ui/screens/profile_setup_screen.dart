import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/security/app_lock_service.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/widgets.dart';

/// First-Time User Profile & Optional App Lock Setup Screen.
/// Collects Name & Phone Number (+ optional Confirm PIN, Hint & Recovery Answer)
/// so the Owner can identify which user/device makes changes in the Hidden Door.
class ProfileSetupScreen extends StatefulWidget {
  final VoidCallback onCompleted;

  const ProfileSetupScreen({super.key, required this.onCompleted});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();
  final _questionCtrl = TextEditingController(text: 'What is your factory city name?');
  final _answerCtrl = TextEditingController();

  bool _enableLock = false;
  bool _busy = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _confirmPinCtrl.dispose();
    _hintCtrl.dispose();
    _questionCtrl.dispose();
    _answerCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndContinue() async {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    if (name.isEmpty) {
      AppSnackbar.warning(context, 'Please enter your Name.');
      return;
    }
    if (phone.length < 7) {
      AppSnackbar.warning(context, 'Please enter a valid Phone Number.');
      return;
    }

    if (_enableLock) {
      final pin = _pinCtrl.text.trim();
      final confirmPin = _confirmPinCtrl.text.trim();
      final q = _questionCtrl.text.trim();
      final a = _answerCtrl.text.trim();
      if (pin.length < 4) {
        AppSnackbar.warning(context, 'Lock PIN must be at least 4 characters/digits.');
        return;
      }
      if (pin != confirmPin) {
        AppSnackbar.error(context, 'Lock PIN and Confirm PIN do not match!');
        return;
      }
      if (q.isEmpty || a.isEmpty) {
        AppSnackbar.warning(context, 'Please enter a Security Question and Recovery Answer.');
        return;
      }
    }

    setState(() => _busy = true);
    try {
      await AuditLogService.instance.saveDeviceProfile(
        userName: name,
        phoneNumber: phone,
      );
      if (_enableLock) {
        await AppLockService.instance.setupLock(
          pin: _pinCtrl.text.trim(),
          securityQuestion: _questionCtrl.text.trim(),
          securityAnswer: _answerCtrl.text.trim(),
          pinHint: _hintCtrl.text.trim(),
        );
      }
      if (!mounted) return;
      AppSnackbar.success(context, 'Welcome, $name! Profile saved.');
      widget.onCompleted();
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Could not save profile: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF0B1120), Color(0xFF0F172A), Color(0xFF172554)]
                : const [Color(0xFFF1F5F9), Color(0xFFE2E8F0), Color(0xFFDBEAFE)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AppSectionCard(
              title: 'First-Time Profile Setup',
              subtitle: AppBrandingService.instance.currentAppName,
              icon: Icons.person_outline,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppInfoBanner(
                    title: 'Welcome!',
                    message:
                        'Apna Name aur Phone Number set karein. Optional App Lock bhi yahin configure kar sakte hain.',
                    tone: AppStatusTone.info,
                    icon: Icons.info_outline,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    label: 'Full Name *',
                    hint: 'e.g. Manav Ramani',
                    controller: _nameCtrl,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(
                    label: 'Phone Number *',
                    hint: 'e.g. 9876543210',
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Enable App Lock PIN (Optional)',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Har baar app open karne par PIN maangega'),
                    value: _enableLock,
                    onChanged: (v) => setState(() => _enableLock = v),
                  ),
                  if (_enableLock) ...[
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Create Lock PIN (min 4 digits) *',
                      controller: _pinCtrl,
                      obscureText: true,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Confirm / Retype Lock PIN *',
                      controller: _confirmPinCtrl,
                      obscureText: true,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Password Hint (Optional)',
                      hint: 'e.g. My birth year',
                      controller: _hintCtrl,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Security Question (For Forgot PIN) *',
                      controller: _questionCtrl,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppTextField(
                      label: 'Recovery Answer *',
                      controller: _answerCtrl,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppPrimaryButton(
                    label: 'Save & Continue',
                    icon: Icons.check_circle_outline,
                    isLoading: _busy,
                    onPressed: _busy ? null : _saveAndContinue,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
