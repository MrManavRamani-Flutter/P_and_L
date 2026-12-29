import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/device_info_utils.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/widgets.dart';

/// Clean normal "My Profile" screen opened from the sidebar left-bottom avatar.
/// Allows users to view and update their Name & Phone Number cleanly.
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

  String _initialOf(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? 'U' : trimmed[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AppPageContainer(
              title: 'My Profile',
              subtitle: 'Apna Name aur Phone Number kabhi bhi edit/update karein',
              maxWidth: 640,
              children: [
                AppSectionCard(
                  title: 'Account Details',
                  icon: Icons.person_outline,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: ValueListenableBuilder<String>(
                          valueListenable: AuditLogService.instance.operatorNameNotifier,
                          builder: (_, liveName, __) => Column(
                            children: [
                              CircleAvatar(
                                radius: 34,
                                backgroundColor:
                                    isDark ? const Color(0xFF1E3A8A) : AppColors.navyPrimary,
                                child: Text(
                                  _initialOf(liveName),
                                  style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                liveName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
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
                      const SizedBox(height: AppSpacing.lg),
                      AppPrimaryButton(
                        label: 'Save / Update Profile',
                        icon: Icons.save_outlined,
                        isLoading: _saving,
                        onPressed: _saving ? null : _save,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                AppSectionCard(
                  title: 'This Device',
                  icon: Icons.devices_outlined,
                  child: Column(
                    children: [
                      AppStatRow(label: 'Device ID', value: DeviceInfoUtils.deviceId),
                      const Divider(),
                      AppStatRow(label: 'Platform', value: Platform.operatingSystem.toUpperCase()),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
