import 'dart:io';

import 'package:flutter/material.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:intl/intl.dart';

import '../../core/config/google_drive_config.dart';
import '../../core/theme/theme.dart';
import '../../data/database/app_database.dart';
import '../../services/backup/backup_service.dart';
import '../../services/backup/restore_service.dart';
import '../../services/branding/app_branding_service.dart';
import '../../services/branding/app_preferences_service.dart';
import '../../services/branding/app_theme_service.dart';
import '../../services/drive/google_drive_auth_service.dart';
import '../../services/drive/google_drive_service.dart';
import '../../services/import/excel_workbook_import_service.dart';
import '../../services/security/app_lock_service.dart';
import '../widgets/widgets.dart';
import 'backup_sync_screen.dart';
import 'help_screen.dart';
import 'recycle_bin_screen.dart';

/// Unified Settings Hub cleanly organizing:
/// 1. General  (Software Name, Default Table Rows / Page, Light / Dark Mode)
/// 2. Security (Device-local App Lock — never syncs/overwrites other devices)
/// 3. Backup   (Google Drive 4-Tier Backup + uninstall-safe local backup folder)
/// 4. Restore  (Upload Reference Excel `.xlsx` to restore/import + Reset Data)
/// 5. Trash    (Recycle Bin — restore deleted Stock, Inward, Outward, Silai, EMB)
/// 6. Help     (Complete Excel → App Guide)
class SettingsScreen extends StatefulWidget {
  final VoidCallback onLockNow;
  final int initialTabIndex;

  const SettingsScreen({
    super.key,
    required this.onLockNow,
    this.initialTabIndex = 0,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _appNameCtrl = TextEditingController();
  final _defaultRowsCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();
  final _questionCtrl = TextEditingController(text: 'What is your factory city name?');
  final _answerCtrl = TextEditingController();
  final _currentPinCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  bool _lockEnabled = false;
  bool _hasPin = false;
  bool _importing = false;
  String _externalBackupPath = '';
  ExcelImportReport? _lastImport;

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
    _confirmPinCtrl.dispose();
    _hintCtrl.dispose();
    _questionCtrl.dispose();
    _answerCtrl.dispose();
    _currentPinCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final enabled = await AppLockService.instance.isLockEnabled();
    final hasPin = await AppLockService.instance.hasPinConfigured();
    final extDir = await AppDatabase.instance.getExternalBackupDir();
    if (!mounted) return;
    setState(() {
      _lockEnabled = enabled;
      _hasPin = hasPin;
      _externalBackupPath = extDir.path;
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
    final confirmPin = _confirmPinCtrl.text.trim();
    final hint = _hintCtrl.text.trim();
    final question = _questionCtrl.text.trim();
    final answer = _answerCtrl.text.trim();
    if (pin.length < 4 || question.isEmpty || answer.isEmpty) {
      AppSnackbar.warning(context, 'Enter PIN (4+ chars), security question, and answer.');
      return;
    }
    if (pin != confirmPin) {
      AppSnackbar.error(context, 'PIN and Confirm / Retype PIN do not match!');
      return;
    }
    try {
      await AppLockService.instance.setupLock(
        pin: pin,
        securityQuestion: question,
        securityAnswer: answer,
        pinHint: hint,
      );
      _pinCtrl.clear();
      _confirmPinCtrl.clear();
      _hintCtrl.clear();
      _answerCtrl.clear();
      await _load();
      if (!mounted) return;
      AppSnackbar.success(context, 'Device-local App Lock enabled! Other devices are unaffected.');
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
      message: 'Removes saved PIN & security question on THIS device only.',
      confirmLabel: 'Reset Lock',
      destructive: true,
    );
    if (!confirmed) return;
    await AppLockService.instance.clearLockCompletely();
    await _load();
    if (!mounted) return;
    AppSnackbar.warning(context, 'App Lock has been reset on this device.');
  }

  Future<void> _importExcelWorkbook() async {
    setState(() => _importing = true);
    try {
      final preview = await ExcelWorkbookImportService.instance.pickAndCompareExcel();
      if (!mounted) return;
      if (preview == null) {
        setState(() => _importing = false);
        return;
      }

      ImportConflictMode chosenMode = ImportConflictMode.skipDuplicates;
      if (preview.hasDuplicatesOrConflicts) {
        setState(() => _importing = false);
        final decision = await _showImportCompareDialog(preview);
        if (decision == null || !mounted) return; // User chose Cancel (Add Nothing).
        chosenMode = decision;
        setState(() => _importing = true);
      }

      final progressNotifier = ValueNotifier<({String stage, int done, int total})>(
        (stage: 'Starting import...', done: 0, total: 1),
      );
      var dialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text('Importing ${preview.fileName}'),
            content: SizedBox(
              width: 420,
              child: ValueListenableBuilder<({String stage, int done, int total})>(
                valueListenable: progressNotifier,
                builder: (_, p, __) {
                  final safeTotal = p.total > 0 ? p.total : 1;
                  final ratio = (p.done / safeTotal).clamp(0.0, 1.0);
                  final pct = (ratio * 100).round();
                  final remaining = (p.total - p.done).clamp(0, p.total);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.stage,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(value: p.total <= 1 && p.done == 0 ? null : ratio),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Done: ${p.done} / ${p.total}'),
                          Text(
                            '$pct%',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Remaining: $remaining rows',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ).whenComplete(() => dialogOpen = false);

      ExcelImportReport report;
      try {
        report = await ExcelWorkbookImportService.instance.executeImport(
          filePath: preview.filePath,
          fileName: preview.fileName,
          mode: chosenMode,
          onProgress: (stage, done, total) {
            progressNotifier.value = (stage: stage, done: done, total: total);
          },
        );
      } finally {
        if (dialogOpen && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        progressNotifier.dispose();
      }
      if (!mounted) return;
      setState(() {
        _lastImport = report;
        _importing = false;
      });
      AppSnackbar.success(
        context,
        'Imported ${report.total} new/updated rows (${report.skipped} duplicates skipped)!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      AppSnackbar.error(context, 'Excel import failed: $e');
    }
  }

  Future<ImportConflictMode?> _showImportCompareDialog(ExcelImportPreview preview) {
    final sample = preview.skuConflicts.take(12).toList();
    return showDialog<ImportConflictMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Duplicate / Same Data Check — ${preview.fileName}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppInfoBanner(
                  title: 'Comparison Result',
                  message:
                      'New Rows: ${preview.newCount}  •  Exact Same Duplicates: ${preview.identicalDuplicates}  •  Different Data Conflicts: ${preview.skuConflicts.length}',
                  tone: preview.skuConflicts.isNotEmpty
                      ? AppStatusTone.warning
                      : AppStatusTone.info,
                  icon: Icons.compare_arrows_outlined,
                ),
                if (sample.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  const Text(
                    'Existing (App) vs Incoming (Excel) Differences:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ...sample.map((c) => Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          border: Border.all(color: Theme.of(ctx).dividerColor),
                          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text(c.skuCode, style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text('App: Open ${c.existingOpening} • ₹${c.existingPrice26.toStringAsFixed(0)}'),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                'Excel: Open ${c.incomingOpening} • ₹${c.incomingPrice26.toStringAsFixed(0)}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      )),
                  if (preview.skuConflicts.length > sample.length)
                    Text('...and ${preview.skuConflicts.length - sample.length} more conflicts.'),
                ],
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'Choose how to handle existing data:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        actions: [
          AppSecondaryButton(
            label: 'Cancel (Add Nothing)',
            onPressed: () => Navigator.of(ctx).pop(null),
          ),
          AppPrimaryButton(
            label: 'Keep Existing (Add New Only)',
            onPressed: () => Navigator.of(ctx).pop(ImportConflictMode.skipDuplicates),
          ),
          if (preview.skuConflicts.isNotEmpty)
            AppDangerButton(
              label: 'Replace Existing',
              onPressed: () => Navigator.of(ctx).pop(ImportConflictMode.replaceExisting),
            ),
        ],
      ),
    );
  }

  Future<void> _restoreDbBackup() async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: 'Restore SQLite Backup (.db)?',
      message:
          'A safety pre-restore backup will be created automatically before restoring. The selected .db file will be integrity-checked first.',
      confirmLabel: 'Choose .db & Restore',
    );
    if (!confirm) return;
    setState(() => _importing = true);
    try {
      final restoredName = await BackupService.instance.pickAndRestoreDbBackup();
      if (!mounted) return;
      setState(() => _importing = false);
      if (restoredName == null) return;
      AppSnackbar.success(context, '✓ Backup "$restoredName" restored & verified!');
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      AppSnackbar.error(context, 'Restore failed: $e');
    }
  }

  Future<void> _clearAllData() async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Clear All Data (Fresh Start)?',
      message:
          'This removes all SKUs, Inward, Outward Sales, Silai & EMB entries from THIS device. External backups in OM_MAVTAR_Backups remain safe.',
      confirmLabel: 'Clear All Data',
      destructive: true,
    );
    if (!ok) return;
    await AppDatabase.instance.clearAllStockData();
    if (!mounted) return;
    AppSnackbar.warning(context, 'All stock data cleared! Ready for a clean fresh setup.');
  }

  Future<void> _openExternalBackupFolder() async {
    if (_externalBackupPath.isEmpty) return;
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [_externalBackupPath]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [_externalBackupPath]);
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, 'Could not open folder: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      initialIndex: widget.initialTabIndex.clamp(0, 5),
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
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(icon: Icon(Icons.tune_outlined), text: 'General'),
                Tab(icon: Icon(Icons.security_outlined), text: 'Security'),
                Tab(icon: Icon(Icons.cloud_sync_outlined), text: 'Backup'),
                Tab(icon: Icon(Icons.restore_page_outlined), text: 'Restore'),
                Tab(icon: Icon(Icons.restore_from_trash_outlined), text: 'Trash'),
                Tab(icon: Icon(Icons.help_outline), text: 'Help'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildGeneralTab(),
                _buildSecurityTab(),
                const BackupSyncScreen(),
                _buildRestoreTab(),
                const RecycleBinScreen(),
                const HelpScreen(),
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
      subtitle: 'Software name, default table row count, and Light / Dark mode',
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
                    child: Text(isDark ? 'Dark Mode (ON)' : 'Light Mode (ON)', softWrap: true),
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
      title: 'Security & App Lock (This Device Only)',
      subtitle: 'Stored locally outside the synced DB — NEVER affects or locks out other devices',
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
        const AppInfoBanner(
          title: 'Device-Isolated Security',
          message:
              'Aapka PIN & lock sirf isi device par saved hota hai. Google Drive sync/merge se doosre PC ya mobile ki security kabhi change nahi hogi.',
          tone: AppStatusTone.info,
          icon: Icons.verified_user_outlined,
        ),
        const SizedBox(height: AppSpacing.lg),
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
            subtitle: 'Stored as salted SHA-256 hash — works 100% offline',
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
                  controller: _confirmPinCtrl,
                  label: 'Confirm / Retype PIN',
                  hint: 'Re-enter exact same PIN',
                  prefixIcon: Icons.lock_outline,
                  obscureText: true,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _hintCtrl,
                  label: 'Password Hint (Optional)',
                  hint: 'Shown on Lock Screen if forgotten',
                  prefixIcon: Icons.lightbulb_outline,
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

  Widget _buildRestoreTab() {
    return AppPageContainer(
      title: 'Restore & Import Data',
      subtitle: 'Upload reference Excel (.xlsx) workbook • Uninstall-safe local backups',
      children: [
        const _GoogleDriveRestoreCard(),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Upload Excel Workbook (.xlsx)',
          subtitle: 'Imports INVENTORY DATA, Fresh/Return Inward, Outward Sales, Silai & EMB',
          icon: Icons.upload_file_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppPrimaryButton(
                label: 'Choose & Import Excel (.xlsx)',
                icon: Icons.file_upload_outlined,
                isLoading: _importing,
                onPressed: _importing ? null : _importExcelWorkbook,
              ),
              if (_lastImport != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppInfoBanner(
                  title: 'Last Import Complete: ${_lastImport!.fileName}',
                  message:
                      'SKUs: ${_lastImport!.skus}  •  Fresh Inward: ${_lastImport!.freshInward}  •  Return Inward: ${_lastImport!.returnInward}  •  Outward Sales: ${_lastImport!.outwardSales}  •  Silai: ${_lastImport!.silai} (${_lastImport!.silaiLots} lots)  •  EMB: ${_lastImport!.emb}  •  Skipped: ${_lastImport!.skipped}',
                  tone: AppStatusTone.success,
                  icon: Icons.check_circle_outline,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Uninstall-Safe Local Backup Folder',
          subtitle: 'Even if you uninstall the app, your `.db` backups stay safe here!',
          icon: Icons.folder_special_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                _externalBackupPath.isEmpty ? 'Documents/OM_MAVTAR_Backups' : _externalBackupPath,
                style: const TextStyle(fontFamily: 'Courier', fontSize: 13),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  AppPrimaryButton(
                    label: 'Restore Backup (.db)',
                    icon: Icons.restore,
                    isLoading: _importing,
                    onPressed: _importing ? null : _restoreDbBackup,
                  ),
                  AppSecondaryButton(
                    label: 'Open Backup Folder',
                    icon: Icons.folder_open_outlined,
                    onPressed: _openExternalBackupFolder,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Fresh Setup — Clear All Data',
          subtitle: 'Wipe all operational records to start cleanly from 0 (backups stay safe)',
          icon: Icons.cleaning_services_outlined,
          child: AppDangerButton(
            label: 'Clear All Stock Data',
            icon: Icons.delete_forever_outlined,
            onPressed: _clearAllData,
          ),
        ),
      ],
    );
  }
}

class _GoogleDriveRestoreCard extends StatefulWidget {
  const _GoogleDriveRestoreCard();

  @override
  State<_GoogleDriveRestoreCard> createState() => _GoogleDriveRestoreCardState();
}

class _GoogleDriveRestoreCardState extends State<_GoogleDriveRestoreCard> {
  String _tier = 'daily'; // daily | weekly | monthly | yearly
  bool _loading = false;
  bool _restoring = false;
  String? _message;
  List<drive.File> _files = [];

  List<String> _segmentsForTier(String tier) {
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    return switch (tier) {
      'daily' => [GoogleDriveConfig.dailyFolder, '${now.year}', mm],
      'weekly' => [GoogleDriveConfig.weeklyFolder, '${now.year}'],
      'monthly' => [GoogleDriveConfig.monthlyFolder, '${now.year}'],
      _ => [GoogleDriveConfig.yearlyFolder],
    };
  }

  Future<void> _loadDriveBackups() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final signedIn = await GoogleDriveAuthService.instance.isSignedIn();
      if (!signedIn) {
        if (mounted) {
          setState(() => _message = 'Pehle Settings → Backup se Google Drive connect karein.');
        }
        return;
      }
      final list = await GoogleDriveService.instance.listFilesInPath(_segmentsForTier(_tier));
      final dbFiles = list.where((f) => (f.name ?? '').endsWith('.db')).toList();
      if (mounted) {
        setState(() {
          _files = dbFiles;
          _message = dbFiles.isEmpty
              ? 'Is folder ($_tier) mein abhi koi backup file nahi mili.'
              : '${dbFiles.length} backup file(s) mili.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Error loading Drive backups: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _restoreFile(drive.File file) async {
    final id = file.id;
    final name = file.name ?? 'backup.db';
    if (id == null) return;

    final ok = await AppConfirmDialog.show(
      context,
      title: 'Restore from Google Drive?',
      message:
          'File: $name\n\nPehle automatic "pre_restore" safety backup local disk par banega, phir integrity check ke baad safe restore hoga.',
      confirmLabel: 'Restore Now',
      destructive: true,
    );
    if (!ok) return;

    setState(() => _restoring = true);
    try {
      await RestoreService.instance.restoreFromDriveFile(
        driveFileId: id,
        fileName: name,
      );
      if (!mounted) return;
      AppSnackbar.success(context, 'Restored "$name" safely from Google Drive!');
      setState(() => _message = '✓ Restored "$name" successfully!');
    } catch (e) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Restore failed (safely rolled back): $e');
      setState(() => _message = 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  String _fmtBytes(String? rawSize) {
    final bytes = int.tryParse(rawSize ?? '') ?? 0;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return AppSectionCard(
      title: 'Restore From Google Drive (Safe 8-Step Restore)',
      subtitle: 'Automatic pre_restore safety backup + integrity check + instant rollback',
      icon: Icons.cloud_download_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final t in const ['daily', 'weekly', 'monthly', 'yearly'])
                ChoiceChip(
                  label: Text(t[0].toUpperCase() + t.substring(1)),
                  selected: _tier == t,
                  onSelected: (_loading || _restoring)
                      ? null
                      : (_) => setState(() {
                            _tier = t;
                            _files = [];
                          }),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppPrimaryButton(
            label: 'Load Backups from Google Drive',
            icon: Icons.cloud_sync_outlined,
            isLoading: _loading,
            onPressed: (_loading || _restoring) ? null : _loadDriveBackups,
          ),
          if (_message != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _message!,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_files.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            ..._files.map((f) {
              final mod = f.modifiedTime?.toLocal();
              final modStr = mod == null ? '' : DateFormat('dd MMM yyyy, hh:mm a').format(mod);
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.storage_outlined, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name ?? 'backup.db',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          Text(
                            '${_fmtBytes(f.size)}${modStr.isEmpty ? "" : "  •  $modStr"}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AppSecondaryButton(
                      label: _restoring ? 'Restoring...' : 'Restore',
                      icon: Icons.restore,
                      onPressed: _restoring ? null : () => _restoreFile(f),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
