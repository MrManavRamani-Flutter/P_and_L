import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../services/security/audit_log_service.dart';
import '../widgets/widgets.dart';
import 'developer_audit_screen.dart';

/// Clean, easy-to-read Help & Excel Guide screen.
/// Explains step-by-step how all 10 Excel sheets, formulas, colors & tabs work.
/// (Contains an invisible owner-only 7-tap door with salted SHA-256 PIN gate.)
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  int _secretTapCount = 0;
  DateTime? _lastSecretTap;

  void _handleSecretTap() {
    // Hidden Owner Console is strictly enabled on macOS & Android only.
    if (!Platform.isMacOS && !Platform.isAndroid) return;
    final now = DateTime.now();
    if (_lastSecretTap == null || now.difference(_lastSecretTap!).inSeconds > 3) {
      _secretTapCount = 1;
    } else {
      _secretTapCount++;
    }
    _lastSecretTap = now;
    if (_secretTapCount >= 7) {
      _secretTapCount = 0;
      _openOwnerGateDialog();
    }
  }

  Future<void> _openOwnerGateDialog() async {
    final hasPin = await AuditLogService.instance.hasOwnerPin();
    if (!mounted) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(hasPin ? 'Owner Access' : 'Setup Secret Owner PIN'),
        content: SizedBox(
          width: 340,
          child: AppTextField(
            label: hasPin ? 'Enter Owner PIN' : 'Create 4–8 digit Owner PIN',
            controller: ctrl,
            obscureText: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final pin = ctrl.text.trim();
              if (!hasPin) {
                if (pin.length < 4) return;
                await AuditLogService.instance.setOwnerPin(pin);
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } else {
                final valid = await AuditLogService.instance.verifyOwnerPin(pin);
                if (valid && ctx.mounted) {
                  Navigator.of(ctx).pop(true);
                } else if (ctx.mounted) {
                  AppSnackbar.error(ctx, 'Invalid PIN.');
                }
              }
            },
            child: Text(hasPin ? 'Unlock' : 'Save & Open'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (ok == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DeveloperAuditScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPageContainer(
      title: 'Help & Excel Guide',
      subtitle: 'Kaunsa Excel sheet is app mein kaha aur kaise use hota hai — simple guide',
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleSecretTap,
          child: const AppInfoBanner(
            title: 'Daily Kaam Ka Simple Rule (User Sirf Entry Karein!)',
            message:
                'Aapko koi formula lagane ki zaroorat nahi hai. Sirf Inward, Sales, Silai Lot, ya EMB Received enter karein — Stock Master, Reorder (P req.), Age, aur Valuation apne aap calculate ho jaayenge.',
            tone: AppStatusTone.info,
            icon: Icons.lightbulb_outline,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppSectionCard(
          title: '1. Excel Sheets → App Tabs Mapping (All 10 Sheets)',
          subtitle: 'OM MAVTAR STOCK-NOVEMBER-2026.xlsx ka complete mapping',
          icon: Icons.table_chart_outlined,
          child: AppDataTable(
            enableSearch: false,
            enablePagination: false,
            enableSort: false,
            columns: ['Excel Sheet', 'App Tab', 'Ismein Kya Hota Hai'],
            rows: [
              [
                Text('INVENTORY DATA', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'Stock', tone: AppStatusTone.success),
                Text('Master dashboard: Opening, Inward, Sales, Office Stock, Age, Lead, Silai/EMB Pending & P req.', softWrap: true),
              ],
              [
                Text('sku name', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'Stock (Val 26)', tone: AppStatusTone.success),
                Text('Price 2025 & Price 2026 Diwali valuation har SKU ke Stock Ledger mein.', softWrap: true),
              ],
              [
                Text('Fresh Inward', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'In / Sale', tone: AppStatusTone.info),
                Text('Naya stock factory se aaye to "Fresh Inward" select karke qty daalein.', softWrap: true),
              ],
              [
                Text('Return Inward', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'In / Sale', tone: AppStatusTone.info),
                Text('Customer return stock aaye to "Return Inward" select karke qty daalein.', softWrap: true),
              ],
              [
                Text('DAILY PORTAL SALES', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'In / Sale', tone: AppStatusTone.info),
                Text('12 portals (Amazon, Flipkart, Meesho, Ajio, Myntra, Offline etc.) ki daily entry.', softWrap: true),
              ],
              [
                Text('DAILY SALES / last30days / Last month sale', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'Auto (SQL)', tone: AppStatusTone.neutral),
                Text('47,560+ duplicate VLOOKUP formulas hatakar SQL se automatic rolling 30-day calculation.', softWrap: true),
              ],
              [
                Text('silai program', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'Silai', tone: AppStatusTone.warning),
                Text('Party, Priority, Given Qty & unlimited "+ Lot" receipts (Excel mein sirf 22 lot limit thi!).', softWrap: true),
              ],
              [
                Text('emb', style: TextStyle(fontWeight: FontWeight.w600)),
                AppStatusBadge(label: 'EMB', tone: AppStatusTone.warning),
                Text('Challan, PO, Colour, Part, Issue vs Receive, Pending & exact Calendar Days.', softWrap: true),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: '2. Formulas Kaise Kaam Karte Hain (Auto-Calculated)',
          icon: Icons.calculate_outlined,
          child: Column(
            children: [
              const AppStatRow(
                label: 'Office Stock (F)',
                value: 'Opening + Fresh Inward + Return Inward − Sales',
                emphasize: true,
              ),
              const Divider(),
              const AppStatRow(
                label: 'Avg Sale / Day (J)',
                value: 'Last 30 Days Sale ÷ 30',
              ),
              const Divider(),
              const AppStatRow(
                label: 'Stock Age (K)',
                value: 'Office Stock ÷ Avg Sale/Day (kitne din chalega)',
              ),
              const Divider(),
              const AppStatRow(
                label: 'Total Lead Time (L)',
                value: 'Fabric Days + Work Days + Silai Days',
              ),
              const Divider(),
              AppStatRow(
                label: 'P req. / Reorder Qty (M)',
                value: '(Lead × Avg/Day) − Office Stock − Silai Pending − EMB Pending',
                emphasize: true,
                valueColor: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF93C5FD)
                    : AppColors.navyPrimary,
                backgroundColor: AppColors.accentSoft,
              ),
              const Divider(),
              const AppStatRow(
                label: 'Silai Pending (N)',
                value: 'Given Qty − SUM(All Received Lots)',
              ),
              const Divider(),
              const AppStatRow(
                label: 'EMB Pending & Days',
                value: 'Issued − Received  •  Exact Calendar Days (DAYS360 bug fixed)',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppSectionCard(
          title: '3. Colors Ka Matlab (Stock Master Screen)',
          icon: Icons.palette_outlined,
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              AppStatusBadge(
                label: 'RED: Stock = 0  /  P req > 0 (Order Lagao!)',
                tone: AppStatusTone.danger,
                icon: Icons.error_outline,
              ),
              AppStatusBadge(
                label: 'AMBER: Low Stock (1–3)  /  P req = 0  /  Silai & EMB Pending',
                tone: AppStatusTone.warning,
                icon: Icons.warning_amber_rounded,
              ),
              AppStatusBadge(
                label: 'GREEN: Healthy Stock (>3)  /  P req < 0  /  Age >= 90d',
                tone: AppStatusTone.success,
                icon: Icons.check_circle_outline,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const AppSectionCard(
          title: '4. Step-by-Step Daily Usage',
          icon: Icons.checklist_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppStatRow(
                label: 'Step 1 — Check Alerts',
                value: 'Stock tab mein "Empty (0)" ya "Reorder" card par click karein.',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 2 — Add Daily Data',
                value: '"In / Sale" tab mein Fresh Inward, Return, ya Portal Sales enter karein.',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 3 — Track Factory Work',
                value: '"Silai" mein "+ Lot" aur "EMB" mein "Receive" update karein.',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 4 — Check Full History',
                value: 'Kisi bhi SKU ke 📖 (Ledger) icon par click karke complete history dekhein.',
              ),
              Divider(),
              AppStatRow(
                label: 'Step 5 — Export & Safe Backup',
                value: '"Viewer" se PDF/Excel/CSV nikaalein aur "Backup" se Google Drive par safe rakhein.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

