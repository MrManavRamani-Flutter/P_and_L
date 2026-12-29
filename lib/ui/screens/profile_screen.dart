import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/widgets.dart';

/// Clean, modern "My Profile" screen opened from the sidebar left-bottom avatar.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final name = await AuditLogService.instance.getActiveOperator();
    final phone = await AuditLogService.instance.getActivePhone();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = name;
      _phoneCtrl.text = phone;
      _loading = false;
    });
  }

  Future<void> _save() async {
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
    setState(() => _saving = true);
    try {
      await AuditLogService.instance.saveDeviceProfile(
        userName: name,
        phoneNumber: phone,
      );
      if (!mounted) return;
      AppSnackbar.success(context, 'Profile updated successfully!');
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Could not update profile: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _initialsOf(String name) {
    final parts = name
        .replaceAll(RegExp(r'[^A-Za-z0-9\s]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 640;

    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Profile Hero Card
                      AppSectionCard(
                        title: 'Account Profile',
                        subtitle: 'Apna Name aur Phone Number kabhi bhi edit/update karein',
                        icon: Icons.person_outline,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ValueListenableBuilder<String>(
                              valueListenable: AuditLogService.instance.operatorNameNotifier,
                              builder: (_, liveName, __) => Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 30,
                                      backgroundColor:
                                          isDark ? const Color(0xFF1E3A8A) : AppColors.navyPrimary,
                                      child: Text(
                                        _initialsOf(liveName),
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            liveName,
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            children: [
                                              AppStatusBadge(
                                                label: DeviceInfoUtils.deviceId,
                                                tone: AppStatusTone.info,
                                              ),
                                              AppStatusBadge(
                                                label: Platform.operatingSystem.toUpperCase(),
                                                tone: AppStatusTone.neutral,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            if (isWide)
                              Row(
                                children: [
                                  Expanded(
                                    child: AppTextField(
                                      label: 'Full Name *',
                                      hint: 'e.g. Manav Ramani',
                                      controller: _nameCtrl,
                                      prefixIcon: Icons.person_outline,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(
                                    child: AppTextField(
                                      label: 'Phone Number *',
                                      hint: 'e.g. 9876543210',
                                      controller: _phoneCtrl,
                                      prefixIcon: Icons.phone_outlined,
                                      keyboardType: TextInputType.phone,
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              AppTextField(
                                label: 'Full Name *',
                                hint: 'e.g. Manav Ramani',
                                controller: _nameCtrl,
                                prefixIcon: Icons.person_outline,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              AppTextField(
                                label: 'Phone Number *',
                                hint: 'e.g. 9876543210',
                                controller: _phoneCtrl,
                                prefixIcon: Icons.phone_outlined,
                                keyboardType: TextInputType.phone,
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            Align(
                              alignment: Alignment.centerRight,
                              child: AppPrimaryButton(
                                label: 'Save Changes',
                                icon: Icons.save_outlined,
                                isLoading: _saving,
                                onPressed: _saving ? null : _save,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
