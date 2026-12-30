import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../services/production/party_khata_service.dart';
import '../widgets/widgets.dart';

/// Modular **Karigar & Party Khata** Tab embedded in Production Manager.
class PartyKhataTab extends StatefulWidget {
  const PartyKhataTab({super.key});

  @override
  State<PartyKhataTab> createState() => _PartyKhataTabState();
}

class _PartyKhataTabState extends State<PartyKhataTab> {
  static const _categories = ['Silai', 'EMB', 'Checking', 'Press', 'Fabric', 'Other'];
  static const _modes = ['Cash', 'UPI', 'Bank / NEFT', 'Cheque'];

  final _svc = PartyKhataService.instance;
  List<PartyKhataEntry> _entries = [];
  bool _loading = true;
  String _search = '';
  String _catFilter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await _svc.listAll();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  Future<void> _openDialog({PartyKhataEntry? existing}) async {
    String cat = existing?.category ?? 'Silai';
    if (!_categories.contains(cat)) cat = 'Other';
    String mode = existing?.paymentMode ?? 'Cash';
    if (!_modes.contains(mode)) mode = 'Cash';

    final partyCtrl = TextEditingController(text: existing?.partyName ?? '');
    final billCtrl = TextEditingController(
      text: existing != null ? MoneyUtils.paiseToRupees(existing.billPaise).toStringAsFixed(0) : '0',
    );
    final paidCtrl = TextEditingController(
      text: existing != null ? MoneyUtils.paiseToRupees(existing.paidPaise).toStringAsFixed(0) : '0',
    );
    final dateCtrl = TextEditingController(
      text: existing?.entryDate ?? AppDateUtils.toIsoDate(DateTime.now()),
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String? err;

    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(existing == null ? 'Add Party / Karigar Entry' : 'Edit — ${existing.partyName}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(
                        child: AppDropdownField<String>(
                          label: 'Category',
                          value: cat,
                          items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                          onChanged: (v) => setD(() => cat = v ?? 'Silai'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppTextField(label: 'Date (YYYY-MM-DD)', controller: dateCtrl),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Party / Karigar Name *', controller: partyCtrl),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: AppTextField(
                          label: 'Bill / Work Amount (₹)',
                          controller: billCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppTextField(
                          label: 'Paid Amount (₹)',
                          controller: paidCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    AppDropdownField<String>(
                      label: 'Payment Mode',
                      value: mode,
                      items: _modes.map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                      onChanged: (v) => setD(() => mode = v ?? 'Cash'),
                    ),
                    const SizedBox(height: 10),
                    AppTextField(label: 'Notes / Challan Ref', controller: notesCtrl),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!, style: const TextStyle(color: AppColors.loss, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (partyCtrl.text.trim().isEmpty) {
                    setD(() => err = 'Party Name required hai.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: Text(existing == null ? 'Save' : 'Update'),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final billP = MoneyUtils.rupeesToPaise(double.tryParse(billCtrl.text.trim()) ?? 0);
      final paidP = MoneyUtils.rupeesToPaise(double.tryParse(paidCtrl.text.trim()) ?? 0);
      final dt = dateCtrl.text.trim().isEmpty ? AppDateUtils.toIsoDate(DateTime.now()) : dateCtrl.text.trim();

      if (existing == null) {
        await _svc.addEntry(
          entryDate: dt,
          partyName: partyCtrl.text.trim(),
          category: cat,
          billPaise: billP,
          paidPaise: paidP,
          paymentMode: mode,
          notes: notesCtrl.text.trim(),
        );
      } else {
        await _svc.updateEntry(PartyKhataEntry(
          ledgerUuid: existing.ledgerUuid,
          entryDate: dt,
          partyName: partyCtrl.text.trim(),
          category: cat,
          billPaise: billP,
          paidPaise: paidP,
          paymentMode: mode,
          notes: notesCtrl.text.trim(),
          deviceId: existing.deviceId,
          createdAt: existing.createdAt,
          updatedAt: existing.updatedAt,
        ));
      }
      await _load();
    } finally {
      partyCtrl.dispose();
      billCtrl.dispose();
      paidCtrl.dispose();
      dateCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final totBill = _entries.fold<int>(0, (s, e) => s + e.billPaise);
    final totPaid = _entries.fold<int>(0, (s, e) => s + e.paidPaise);
    final netDue = totBill - totPaid;

    final filtered = _entries.where((e) {
      if (_catFilter != 'All' && e.category != _catFilter) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.toLowerCase();
        if (!'${e.partyName} ${e.category} ${e.notes}'.toLowerCase().contains(q)) return false;
      }
      return true;
    }).toList();

    return AppPageContainer(
      title: 'Karigar & Party Khata',
      subtitle: 'Silai, EMB, Checking, Press & Fabric party bills, payments & balance due',
      actions: [
        AppPrimaryButton(
          label: 'Add Khata Entry',
          icon: Icons.add,
          onPressed: () => _openDialog(),
        ),
      ],
      children: [
        ResponsiveGrid(
          minItemWidth: 200,
          maxColumns: 3,
          children: [
            SummaryCard(
              title: 'Total Work Bills',
              value: MoneyUtils.formatPaise(totBill),
              subtitle: '${_entries.length} ledger entries',
              accentColor: AppColors.info,
              icon: Icons.receipt_long_outlined,
            ),
            SummaryCard(
              title: 'Total Paid',
              value: MoneyUtils.formatPaise(totPaid),
              subtitle: 'Cash / UPI / Bank',
              accentColor: AppColors.profit,
              icon: Icons.payments_outlined,
            ),
            SummaryCard(
              title: 'Balance Due',
              value: MoneyUtils.formatPaise(netDue),
              subtitle: netDue > 0 ? 'Payable to parties' : 'Settled / Advance',
              accentColor: netDue > 0 ? AppColors.warning : AppColors.profit,
              icon: Icons.account_balance_wallet_outlined,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: AppTextField(
                label: 'Search Party / Notes',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            ...['All', ..._categories].map((c) => ChoiceChip(
                  label: Text(c),
                  selected: _catFilter == c,
                  onSelected: (_) => setState(() => _catFilter = c),
                )),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No Khata Entries Yet',
            message: 'Tap "Add Khata Entry" to record Karigar bills & payments.',
          )
        else
          AppDataTable(
            columns: const ['Date', 'Party', 'Category', 'Bill (₹)', 'Paid (₹)', 'Mode', 'Balance', 'Notes', 'Actions'],
            rows: filtered.map((e) {
              final bal = e.billPaise - e.paidPaise;
              return [
                Text(e.entryDate),
                Text(e.partyName, style: const TextStyle(fontWeight: FontWeight.w700)),
                AppStatusBadge(label: e.category, tone: AppStatusTone.info),
                Text(MoneyUtils.formatPaise(e.billPaise)),
                Text(MoneyUtils.formatPaise(e.paidPaise)),
                Text(e.paymentMode),
                AppStatusBadge(
                  label: MoneyUtils.formatPaise(bal),
                  tone: bal > 0 ? AppStatusTone.warning : AppStatusTone.success,
                ),
                Text(e.notes.isEmpty ? '—' : e.notes),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Copy WhatsApp Statement',
                      icon: const Icon(Icons.chat_outlined, size: 18, color: AppColors.profit),
                      onPressed: () {
                        final msg = 'OM MAVTAR Khata — ${e.partyName} (${e.category}, ${e.entryDate}): '
                            'Bill ${MoneyUtils.formatPaise(e.billPaise)}, Paid ${MoneyUtils.formatPaise(e.paidPaise)}, '
                            'Balance ${MoneyUtils.formatPaise(bal)}.';
                        Clipboard.setData(ClipboardData(text: msg));
                        AppSnackbar.success(context, 'Khata statement copied for ${e.partyName}!');
                      },
                    ),
                    IconButton(
                      tooltip: 'Edit',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _openDialog(existing: e),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.loss),
                      onPressed: () async {
                        await _svc.softDelete(e);
                        await _load();
                      },
                    ),
                  ],
                ),
              ];
            }).toList(),
          ),
      ],
    );
  }
}

