import 'package:flutter/material.dart';

import '../../core/strings/strings.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/pnl_summary.dart';
import '../../data/repositories/pnl_repository.dart';
import '../widgets/widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _pnlRepo = PnlRepository();
  PnlSummary _monthSummary = PnlSummary.empty('This Month');
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final range = AppDateUtils.monthRange(DateTime.now());
    final summary = await _pnlRepo.computePnl(
      label: range.key,
      startIso: range.startIso,
      endIso: range.endIso,
    );
    if (!mounted) return;
    setState(() {
      _monthSummary = summary;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return AppPageContainer(
      title: AppStrings.dashboardTitle,
      subtitle: 'Period: ${_monthSummary.periodLabel}  •  Device: ${DeviceInfoUtils.deviceId}',
      onRefresh: _load,
      actions: [
        const AppStatusBadge(
          label: AppStrings.offlineSqliteActive,
          tone: AppStatusTone.success,
          icon: Icons.verified_user_outlined,
        ),
        AppSecondaryButton(
          label: AppStrings.refresh,
          icon: Icons.refresh,
          onPressed: _load,
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 230,
          maxColumns: 4,
          children: [
            SummaryCard(
              title: 'Gross Revenue',
              value: MoneyUtils.formatPaise(_monthSummary.grossRevenuePaise),
              subtitle: '${_monthSummary.entryCount} production entries',
              accentColor: AppColors.navyPrimary,
              icon: Icons.trending_up,
            ),
            SummaryCard(
              title: 'Total Expenses',
              value: MoneyUtils.formatPaise(_monthSummary.totalExpensesPaise),
              subtitle: 'Direct + Fixed + Misc',
              accentColor: AppColors.warning,
              icon: Icons.receipt_long,
            ),
            SummaryCard(
              title: _monthSummary.isProfitable ? 'Net Profit' : 'Net Loss',
              value: MoneyUtils.formatPaise(_monthSummary.netProfitPaise),
              subtitle: '${_monthSummary.netMarginPercent.toStringAsFixed(1)}% margin',
              accentColor: _monthSummary.isProfitable ? AppColors.profit : AppColors.loss,
              icon: _monthSummary.isProfitable
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_rounded,
            ),
            SummaryCard(
              title: 'Pending Receivables',
              value: MoneyUtils.formatPaise(_monthSummary.pendingReceivablesPaise),
              subtitle: 'Collected: ${MoneyUtils.formatPaise(_monthSummary.cashCollectedPaise)}',
              accentColor: AppColors.slateSecondary,
              icon: Icons.account_balance_wallet_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Monthly Production Snapshot',
          subtitle: 'Exact summary calculated with integer-paise precision',
          icon: Icons.insights_outlined,
          child: _monthSummary.entryCount == 0
              ? const AppEmptyState(
                  icon: Icons.inbox_outlined,
                  title: AppStrings.noEntriesTitle,
                  message: AppStrings.noEntriesMessage,
                )
              : Column(
                  children: [
                    AppStatRow(
                      label: 'Total Stitches',
                      value: _monthSummary.totalStitches.toString(),
                    ),
                    const Divider(),
                    AppStatRow(
                      label: 'Cash Collected',
                      value: MoneyUtils.formatPaise(_monthSummary.cashCollectedPaise),
                      valueColor: AppColors.profit,
                    ),
                    const Divider(),
                    AppStatRow(
                      label: 'Expenses Paid',
                      value: MoneyUtils.formatPaise(_monthSummary.expensesPaidPaise),
                      valueColor: AppColors.warning,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppProgressBar(
                      label: 'Monthly Collection Progress',
                      valueText: _monthSummary.grossRevenuePaise <= 0
                          ? '0%'
                          : '${((_monthSummary.cashCollectedPaise / _monthSummary.grossRevenuePaise) * 100).clamp(0, 100).toStringAsFixed(1)}%',
                      progress: _monthSummary.grossRevenuePaise <= 0
                          ? 0
                          : (_monthSummary.cashCollectedPaise / _monthSummary.grossRevenuePaise).clamp(0.0, 1.0),
                      color: AppColors.profit,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
