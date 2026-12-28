import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/pnl_summary.dart';
import '../../data/repositories/pnl_repository.dart';
import '../widgets/widgets.dart';

class PnlScreen extends StatefulWidget {
  const PnlScreen({super.key});

  @override
  State<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends State<PnlScreen> {
  final _pnlRepo = PnlRepository();
  bool _financialYear = AppConfig.useFinancialYearByDefault;
  PnlSummary _summary = PnlSummary.empty('Loading...');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final range = AppDateUtils.yearRange(DateTime.now(), financialYear: _financialYear);
    final res = await _pnlRepo.computePnl(
      label: range.key,
      startIso: range.startIso,
      endIso: range.endIso,
    );
    if (mounted) setState(() => _summary = res);
  }

  @override
  Widget build(BuildContext context) {
    return AppPageContainer(
      title: 'Profit & Loss Statement',
      subtitle: 'Period: ${_summary.periodLabel}',
      onRefresh: _load,
      actions: [
        AppSecondaryButton(
          label: _financialYear ? 'Financial Year (Apr–Mar)' : 'Calendar Year (Jan–Dec)',
          icon: Icons.calendar_today_outlined,
          onPressed: () {
            setState(() => _financialYear = !_financialYear);
            _load();
          },
        ),
        AppStatusBadge(
          label: _summary.isProfitable ? 'Profitable' : 'Loss',
          tone: _summary.isProfitable ? AppStatusTone.success : AppStatusTone.danger,
          icon: _summary.isProfitable ? Icons.trending_up : Icons.trending_down,
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 230,
          maxColumns: 3,
          children: [
            SummaryCard(
              title: 'Gross Revenue',
              value: MoneyUtils.formatPaise(_summary.grossRevenuePaise),
              subtitle: 'After discounts & rejections',
              accentColor: AppColors.navyPrimary,
              icon: Icons.account_balance_outlined,
            ),
            SummaryCard(
              title: 'Gross Profit',
              value: MoneyUtils.formatPaise(_summary.grossProfitPaise),
              subtitle: 'Revenue − Direct Expenses',
              accentColor: AppColors.slateSecondary,
              icon: Icons.bar_chart_outlined,
            ),
            SummaryCard(
              title: _summary.isProfitable ? 'Net Profit' : 'Net Loss',
              value: MoneyUtils.formatPaise(_summary.netProfitPaise),
              subtitle: '${_summary.netMarginPercent.toStringAsFixed(1)}% net margin',
              accentColor: _summary.isProfitable ? AppColors.profit : AppColors.loss,
              icon: _summary.isProfitable
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_rounded,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        ResponsiveGrid(
          minItemWidth: 320,
          maxColumns: 2,
          children: [
            AppSectionCard(
              title: 'Revenue vs Expense vs Net Profit',
              icon: Icons.bar_chart,
              child: AppBarChart(
                data: [
                  ChartDatum(
                    label: 'Revenue',
                    value: MoneyUtils.paiseToRupees(_summary.grossRevenuePaise),
                    valueText: MoneyUtils.formatPaise(_summary.grossRevenuePaise),
                    color: AppColors.navyPrimary,
                  ),
                  ChartDatum(
                    label: 'Expenses',
                    value: MoneyUtils.paiseToRupees(_summary.totalExpensesPaise),
                    valueText: MoneyUtils.formatPaise(_summary.totalExpensesPaise),
                    color: AppColors.warning,
                  ),
                  ChartDatum(
                    label: _summary.isProfitable ? 'Profit' : 'Loss',
                    value: MoneyUtils.paiseToRupees(_summary.netProfitPaise.abs()),
                    valueText: MoneyUtils.formatPaise(_summary.netProfitPaise),
                    color: _summary.isProfitable ? AppColors.profit : AppColors.loss,
                  ),
                ],
              ),
            ),
            AppSectionCard(
              title: 'Expense Breakdown',
              icon: Icons.pie_chart_outline,
              child: AppDonutChart(
                centerTitle: 'Total Cost',
                centerValue: MoneyUtils.formatPaise(_summary.totalExpensesPaise),
                segments: [
                  ChartDatum(
                    label: 'Direct',
                    value: MoneyUtils.paiseToRupees(_summary.directExpensesPaise),
                    valueText: MoneyUtils.formatPaise(_summary.directExpensesPaise),
                    color: AppColors.navyPrimary,
                  ),
                  ChartDatum(
                    label: 'Fixed',
                    value: MoneyUtils.paiseToRupees(_summary.fixedExpensesPaise),
                    valueText: MoneyUtils.formatPaise(_summary.fixedExpensesPaise),
                    color: AppColors.warning,
                  ),
                  ChartDatum(
                    label: 'Misc',
                    value: MoneyUtils.paiseToRupees(_summary.miscExpensesPaise),
                    valueText: MoneyUtils.formatPaise(_summary.miscExpensesPaise),
                    color: AppColors.slateSecondary,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Key Ratios & Progress',
          icon: Icons.donut_large_outlined,
          child: Wrap(
            spacing: AppSpacing.xxl,
            runSpacing: AppSpacing.lg,
            alignment: WrapAlignment.center,
            children: [
              AppCircularProgress(
                label: 'Net Profit Margin',
                valueText: '${_summary.netMarginPercent.toStringAsFixed(1)}%',
                progress: (_summary.netMarginPercent.abs() / 100.0).clamp(0.0, 1.0),
                color: _summary.isProfitable ? AppColors.profit : AppColors.loss,
              ),
              AppCircularProgress(
                label: 'Payment Collection',
                progress: _summary.grossRevenuePaise <= 0
                    ? 0.0
                    : (_summary.cashCollectedPaise / _summary.grossRevenuePaise).clamp(0.0, 1.0),
                color: AppColors.navyPrimary,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSectionCard(
          title: 'Detailed Income & Expense Breakdown',
          subtitle: 'All values computed using decimal-safe integer paise arithmetic',
          icon: Icons.analytics_outlined,
          child: Column(
            children: [
              AppStatRow(
                label: 'Production Income',
                value: MoneyUtils.formatPaise(_summary.productionIncomePaise),
              ),
              const Divider(),
              AppStatRow(
                label: 'Other Income',
                value: MoneyUtils.formatPaise(_summary.otherIncomePaise),
              ),
              const Divider(),
              AppStatRow(
                label: 'Discounts (−)',
                value: MoneyUtils.formatPaise(-_summary.discountsPaise),
                valueColor: AppColors.warning,
              ),
              const Divider(),
              AppStatRow(
                label: 'Rejection Deductions (−)',
                value: MoneyUtils.formatPaise(-_summary.rejectionsPaise),
                valueColor: AppColors.loss,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppStatRow(
                label: 'Gross Revenue',
                value: MoneyUtils.formatPaise(_summary.grossRevenuePaise),
                emphasize: true,
                valueColor: AppColors.navyPrimary,
                backgroundColor: AppColors.accentSoft,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppStatRow(
                label: 'Direct Expenses (−)',
                value: MoneyUtils.formatPaise(-_summary.directExpensesPaise),
              ),
              const Divider(),
              AppStatRow(
                label: 'Gross Profit',
                value: MoneyUtils.formatPaise(_summary.grossProfitPaise),
                emphasize: true,
              ),
              const Divider(),
              AppStatRow(
                label: 'Fixed / Overhead Expenses (−)',
                value: MoneyUtils.formatPaise(-_summary.fixedExpensesPaise),
              ),
              const Divider(),
              AppStatRow(
                label: 'Misc Expenses (−)',
                value: MoneyUtils.formatPaise(-_summary.miscExpensesPaise),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppStatRow(
                label: _summary.isProfitable ? 'NET PROFIT' : 'NET LOSS',
                value: MoneyUtils.formatPaise(_summary.netProfitPaise),
                emphasize: true,
                valueColor: _summary.isProfitable ? AppColors.profit : AppColors.loss,
                backgroundColor: _summary.isProfitable ? AppColors.profitBg : AppColors.lossBg,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
