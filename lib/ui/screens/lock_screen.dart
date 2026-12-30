import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/security/app_lock_service.dart';
import '../widgets/widgets.dart';

/// Shown EVERY time the app starts while Lock is enabled.
/// Supports Unlock via PIN and offline Forgot PIN via Security Question.
class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;

  const LockScreen({super.key, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pinCtrl = TextEditingController();
  final _answerCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  bool _forgotMode = false;
  bool _answerVerified = false;
  bool _busy = false;
  bool _showHint = false;
  String? _securityQuestion;
  String? _pinHint;

  @override
  void initState() {
    super.initState();
    _loadQuestion();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _answerCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadQuestion() async {
    final q = await AppLockService.instance.getSecurityQuestion();
    final h = await AppLockService.instance.getPinHint();
    if (mounted) {
      setState(() {
        _securityQuestion = q;
        _pinHint = h;
      });
    }
  }

  Future<void> _unlock() async {
    final pin = _pinCtrl.text.trim();
    if (pin.isEmpty) {
      AppSnackbar.warning(context, 'Please enter your PIN.');
      return;
    }
    setState(() => _busy = true);
    final ok = await AppLockService.instance.verifyPin(pin);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onUnlocked();
    } else {
      AppSnackbar.error(context, 'Incorrect PIN. Please try again.');
      _pinCtrl.clear();
    }
  }

  Future<void> _verifyAnswer() async {
    final answer = _answerCtrl.text.trim();
    if (answer.isEmpty) {
      AppSnackbar.warning(context, 'Enter your security answer.');
      return;
    }
    final ok = await AppLockService.instance.verifyRecoveryAnswer(answer);
    if (!mounted) return;
    if (ok) {
      setState(() => _answerVerified = true);
      AppSnackbar.success(context, 'Verified! Now enter your new PIN.');
    } else {
      AppSnackbar.error(context, 'Security answer did not match.');
    }
  }

  Future<void> _resetPin() async {
    final newPin = _newPinCtrl.text.trim();
    if (newPin.length < 4) {
      AppSnackbar.warning(context, 'New PIN must be at least 4 characters/digits.');
      return;
    }
    await AppLockService.instance.resetPinAfterRecovery(newPin);
    if (!mounted) return;
    AppSnackbar.success(context, 'PIN reset successfully!');
    widget.onUnlocked();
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
              constraints: const BoxConstraints(maxWidth: 440),
              child: AppSectionCard(
                title: _forgotMode ? 'Forgot PIN / Recovery' : 'App Lock — Login',
                subtitle: AppBrandingService.instance.currentAppName,
                icon: _forgotMode ? Icons.help_outline : Icons.lock_outline,
                child: _forgotMode ? _buildForgotBody() : _buildLoginBody(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppInfoBanner(
          title: 'Security Protection Active',
          message: 'Enter your PIN to unlock your production & P&L data.',
          tone: AppStatusTone.info,
          icon: Icons.verified_user_outlined,
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: _pinCtrl,
          label: 'Enter PIN / Passcode',
          hint: 'Minimum 4 digits',
          prefixIcon: Icons.password_outlined,
          obscureText: true,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _unlock(),
        ),
        const SizedBox(height: AppSpacing.md),
        AppPrimaryButton(
          label: 'Unlock Software',
          icon: Icons.lock_open_outlined,
          fullWidth: true,
          isLoading: _busy,
          onPressed: _unlock,
        ),
        if (_pinHint != null && _pinHint!.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          if (_showHint)
            AppInfoBanner(
              title: 'Password Hint',
              message: _pinHint!,
              tone: AppStatusTone.warning,
              icon: Icons.lightbulb_outline,
            )
          else
            AppSecondaryButton(
              label: 'Show Password Hint',
              icon: Icons.lightbulb_outline,
              fullWidth: true,
              onPressed: () => setState(() => _showHint = true),
            ),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppSecondaryButton(
          label: 'Forgot PIN?',
          icon: Icons.help_outline,
          fullWidth: true,
          onPressed: () => setState(() {
            _forgotMode = true;
            _answerVerified = false;
          }),
        ),
      ],
    );
  }

  Widget _buildForgotBody() {
    if (_securityQuestion == null || _securityQuestion!.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppInfoBanner(
            title: 'No Security Question Found',
            message: 'Contact the PC owner or restore settings carefully.',
            tone: AppStatusTone.warning,
            icon: Icons.warning_amber_rounded,
          ),
          const SizedBox(height: AppSpacing.md),
          AppSecondaryButton(
            label: 'Back to Login',
            icon: Icons.arrow_back,
            fullWidth: true,
            onPressed: () => setState(() => _forgotMode = false),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInfoBanner(
          title: 'Security Question',
          message: _securityQuestion!,
          tone: AppStatusTone.info,
        ),
        const SizedBox(height: AppSpacing.md),
        if (!_answerVerified) ...[
          AppTextField(
            controller: _answerCtrl,
            label: 'Your Answer',
            hint: 'Type exact answer saved in Settings',
            prefixIcon: Icons.question_answer_outlined,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _verifyAnswer(),
          ),
          const SizedBox(height: AppSpacing.md),
          AppPrimaryButton(
            label: 'Verify Answer',
            icon: Icons.check_circle_outline,
            fullWidth: true,
            onPressed: _verifyAnswer,
          ),
        ] else ...[
          AppTextField(
            controller: _newPinCtrl,
            label: 'New PIN / Passcode',
            hint: 'Minimum 4 digits',
            prefixIcon: Icons.lock_reset_outlined,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _resetPin(),
          ),
          const SizedBox(height: AppSpacing.md),
          AppPrimaryButton(
            label: 'Save New PIN & Unlock',
            icon: Icons.save_outlined,
            fullWidth: true,
            onPressed: _resetPin,
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        AppSecondaryButton(
          label: 'Back to Login',
          icon: Icons.arrow_back,
          fullWidth: true,
          onPressed: () => setState(() => _forgotMode = false),
        ),
      ],
    );
  }
}

