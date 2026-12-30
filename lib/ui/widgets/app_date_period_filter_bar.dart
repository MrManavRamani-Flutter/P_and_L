import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';

enum DatePeriodPreset {
  today,
  yesterday,
  last7Days,
  last30Days,
  thisMonth,
  lastMonth,
  singleDate,
  dateRange,
  specificMonth,
  allTime,
}

class DatePeriodSelection {
  final DatePeriodPreset preset;
  final String? startIso; // inclusive YYYY-MM-DD
  final String? endIso;   // inclusive YYYY-MM-DD
  final String label;

  const DatePeriodSelection({
    required this.preset,
    required this.startIso,
    required this.endIso,
    required this.label,
  });

  bool matchesIso(String? isoDate) {
    if (startIso == null || endIso == null) return true;
    if (isoDate == null || isoDate.trim().isEmpty) return false;
    final d = isoDate.trim().length >= 10 ? isoDate.trim().substring(0, 10) : isoDate.trim();
    return d.compareTo(startIso!) >= 0 && d.compareTo(endIso!) <= 0;
  }

  static DatePeriodSelection fromPreset(
    DatePeriodPreset preset, {
    DateTime? anchor,
  }) {
    final now = anchor ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayIso = AppDateUtils.toIsoDate(today);

    switch (preset) {
      case DatePeriodPreset.today:
        return DatePeriodSelection(
          preset: preset,
          startIso: todayIso,
          endIso: todayIso,
          label: 'Today (${DateFormat('dd MMM yyyy').format(today)})',
        );
      case DatePeriodPreset.yesterday:
        final yest = today.subtract(const Duration(days: 1));
        final yIso = AppDateUtils.toIsoDate(yest);
        return DatePeriodSelection(
          preset: preset,
          startIso: yIso,
          endIso: yIso,
          label: 'Yesterday (${DateFormat('dd MMM yyyy').format(yest)})',
        );
      case DatePeriodPreset.last7Days:
        final s = today.subtract(const Duration(days: 6));
        return DatePeriodSelection(
          preset: preset,
          startIso: AppDateUtils.toIsoDate(s),
          endIso: todayIso,
          label: 'Last 7 Days (${DateFormat('dd MMM').format(s)} – ${DateFormat('dd MMM').format(today)})',
        );
      case DatePeriodPreset.last30Days:
        final s = today.subtract(const Duration(days: 29));
        return DatePeriodSelection(
          preset: preset,
          startIso: AppDateUtils.toIsoDate(s),
          endIso: todayIso,
          label: 'Last 30 Days (${DateFormat('dd MMM').format(s)} – ${DateFormat('dd MMM').format(today)})',
        );
      case DatePeriodPreset.thisMonth:
        final s = DateTime(today.year, today.month, 1);
        final e = DateTime(today.year, today.month + 1, 0);
        return DatePeriodSelection(
          preset: preset,
          startIso: AppDateUtils.toIsoDate(s),
          endIso: AppDateUtils.toIsoDate(e),
          label: DateFormat('MMMM yyyy').format(today),
        );
      case DatePeriodPreset.lastMonth:
        final s = DateTime(today.year, today.month - 1, 1);
        final e = DateTime(today.year, today.month, 0);
        return DatePeriodSelection(
          preset: preset,
          startIso: AppDateUtils.toIsoDate(s),
          endIso: AppDateUtils.toIsoDate(e),
          label: DateFormat('MMMM yyyy').format(s),
        );
      case DatePeriodPreset.allTime:
        return const DatePeriodSelection(
          preset: DatePeriodPreset.allTime,
          startIso: null,
          endIso: null,
          label: 'All Time',
        );
      case DatePeriodPreset.singleDate:
      case DatePeriodPreset.dateRange:
      case DatePeriodPreset.specificMonth:
        return DatePeriodSelection(
          preset: preset,
          startIso: todayIso,
          endIso: todayIso,
          label: DateFormat('dd MMM yyyy').format(today),
        );
    }
  }
}

/// 1-Click Smart Date / Range / Month Filter Bar.
/// Gives instant one-tap presets (`Today`, `Yesterday`, `7D`, `30D`, `This Month`,
/// `Last Month`, `All`) plus `Pick Date`, `Pick Range`, and `Pick Month`.
class AppDatePeriodFilterBar extends StatelessWidget {
  final DatePeriodSelection selection;
  final ValueChanged<DatePeriodSelection> onChanged;
  final List<Widget> trailingWidgets;

  const AppDatePeriodFilterBar({
    super.key,
    required this.selection,
    required this.onChanged,
    this.trailingWidgets = const [],
  });

  Future<void> _pickSingleDate(BuildContext context) async {
    final init = (selection.startIso != null ? DateTime.tryParse(selection.startIso!) : null) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null) return;
    final iso = AppDateUtils.toIsoDate(picked);
    onChanged(
      DatePeriodSelection(
        preset: DatePeriodPreset.singleDate,
        startIso: iso,
        endIso: iso,
        label: 'Date: ${DateFormat('dd MMM yyyy').format(picked)}',
      ),
    );
  }

  Future<void> _pickDateRange(BuildContext context) async {
    final now = DateTime.now();
    final initStart = (selection.startIso != null ? DateTime.tryParse(selection.startIso!) : null) ??
        now.subtract(const Duration(days: 6));
    final initEnd = (selection.endIso != null ? DateTime.tryParse(selection.endIso!) : null) ?? now;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: DateTimeRange(
        start: initStart.isAfter(initEnd) ? initEnd : initStart,
        end: initEnd,
      ),
    );
    if (picked == null) return;
    onChanged(
      DatePeriodSelection(
        preset: DatePeriodPreset.dateRange,
        startIso: AppDateUtils.toIsoDate(picked.start),
        endIso: AppDateUtils.toIsoDate(picked.end),
        label: '${DateFormat('dd MMM').format(picked.start)} → ${DateFormat('dd MMM yyyy').format(picked.end)}',
      ),
    );
  }

  Future<void> _pickMonth(BuildContext context) async {
    final now = DateTime.now();
    int selYear = (selection.startIso != null ? DateTime.tryParse(selection.startIso!)?.year : null) ?? now.year;
    int selMonth = (selection.startIso != null ? DateTime.tryParse(selection.startIso!)?.month : null) ?? now.month;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Select Month & Year'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setD(() => selYear--),
                    ),
                    Text('$selYear', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => setD(() => selYear++),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(12, (idx) {
                    final m = idx + 1;
                    final mName = DateFormat('MMM').format(DateTime(selYear, m, 1));
                    final active = m == selMonth;
                    return ChoiceChip(
                      label: Text(mName),
                      selected: active,
                      onSelected: (_) {
                        final s = DateTime(selYear, m, 1);
                        final e = DateTime(selYear, m + 1, 0);
                        Navigator.of(ctx).pop();
                        onChanged(
                          DatePeriodSelection(
                            preset: DatePeriodPreset.specificMonth,
                            startIso: AppDateUtils.toIsoDate(s),
                            endIso: AppDateUtils.toIsoDate(e),
                            label: 'Month: ${DateFormat('MMMM yyyy').format(s)}',
                          ),
                        );
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String text, DatePeriodPreset preset) {
    final active = selection.preset == preset;
    return ChoiceChip(
      label: Text(text, style: TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
      selected: active,
      selectedColor: AppColors.info.withValues(alpha: 0.2),
      onSelected: (_) => onChanged(DatePeriodSelection.fromPreset(preset)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.4)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Icon(Icons.filter_alt_outlined, size: 18, color: AppColors.info),
          _chip(context, 'Today', DatePeriodPreset.today),
          _chip(context, 'Yesterday', DatePeriodPreset.yesterday),
          _chip(context, '7 Days', DatePeriodPreset.last7Days),
          _chip(context, '30 Days', DatePeriodPreset.last30Days),
          _chip(context, 'This Month', DatePeriodPreset.thisMonth),
          _chip(context, 'Last Month', DatePeriodPreset.lastMonth),
          _chip(context, 'All Time', DatePeriodPreset.allTime),
          ActionChip(
            avatar: const Icon(Icons.today_outlined, size: 15),
            label: Text(
              selection.preset == DatePeriodPreset.singleDate ? selection.label : 'Pick Date',
              style: const TextStyle(fontSize: 12),
            ),
            backgroundColor: selection.preset == DatePeriodPreset.singleDate
                ? AppColors.info.withValues(alpha: 0.2)
                : null,
            onPressed: () => _pickSingleDate(context),
          ),
          ActionChip(
            avatar: const Icon(Icons.date_range_outlined, size: 15),
            label: Text(
              selection.preset == DatePeriodPreset.dateRange ? selection.label : 'Date Range',
              style: const TextStyle(fontSize: 12),
            ),
            backgroundColor: selection.preset == DatePeriodPreset.dateRange
                ? AppColors.info.withValues(alpha: 0.2)
                : null,
            onPressed: () => _pickDateRange(context),
          ),
          ActionChip(
            avatar: const Icon(Icons.calendar_month_outlined, size: 15),
            label: Text(
              selection.preset == DatePeriodPreset.specificMonth ? selection.label : 'Pick Month',
              style: const TextStyle(fontSize: 12),
            ),
            backgroundColor: selection.preset == DatePeriodPreset.specificMonth
                ? AppColors.info.withValues(alpha: 0.2)
                : null,
            onPressed: () => _pickMonth(context),
          ),
          ...trailingWidgets,
        ],
      ),
    );
  }
}
