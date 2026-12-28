import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/models/expense.dart';
import '../../data/repositories/expense_repository.dart';
import '../widgets/widgets.dart';

/// Excel-format Expenses screen with full Add, Edit & Soft Delete.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _repo = ExpenseRepository();
  final _amountCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _billCtrl = TextEditingController();

  List<Map<String, Object?>> _categories = [];
  List<Expense> _expenses = [];
  String? _selectedCategoryUuid;
  String _paymentMode = 'cash';
  String _paymentStatus = 'paid';
  String? _editingUuid;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _vendorCtrl.dispose();
    _billCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cats = await _repo.getCategories();
    final range = AppDateUtils.monthRange(DateTime.now());
    final rows = await _repo.getByDateRange(range.startIso, range.endIso);
    if (!mounted) return;
    setState(() {
      _categories = cats;
      _selectedCategoryUuid ??= cats.isNotEmpty ? cats.first['category_uuid'] as String : null;
      _expenses = rows;
      _loading = false;
    });
  }

  void _startEdit(Expense exp) {
    setState(() {
      _editingUuid = exp.expenseUuid;
      _selectedCategoryUuid = exp.categoryUuid;
      _amountCtrl.text = MoneyUtils.paiseToRupees(exp.amountPaise).toStringAsFixed(2);
      _vendorCtrl.text = exp.vendorName ?? '';
      _billCtrl.text = exp.billNo ?? '';
      _paymentMode = exp.paymentMode;
      _paymentStatus = exp.paymentStatus;
    });
  }

  void _clearForm() {
    setState(() {
      _editingUuid = null;
      _amountCtrl.clear();
      _vendorCtrl.clear();
      _billCtrl.clear();
      _paymentMode = 'cash';
      _paymentStatus = 'paid';
    });
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (_selectedCategoryUuid == null || amount == null || amount <= 0) {
      AppSnackbar.warning(context, 'Select category and enter a valid positive amount.');
      return;
    }
    await _repo.saveExpense(
      expenseUuid: _editingUuid,
      date: DateTime.now(),
      categoryUuid: _selectedCategoryUuid!,
      vendorName: _vendorCtrl.text.trim(),
      billNo: _billCtrl.text.trim(),
      amountRupees: amount,
      paymentMode: _paymentMode,
      paymentStatus: _paymentStatus,
    );
    _clearForm();
    await _load();
    if (!mounted) return;
    AppSnackbar.success(context, 'Expense saved safely!');
  }

  Future<void> _delete(Expense exp) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'Delete Expense?',
      message: 'This uses soft delete so backup history stays safe.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    await _repo.softDelete(exp.expenseUuid);
    await _load();
    if (!mounted) return;
    AppSnackbar.info(context, 'Expense deleted safely.');
  }

  String _categoryName(String uuid) {
    final found = _categories.where((c) => c['category_uuid'] == uuid);
    return found.isEmpty ? 'General' : (found.first['name'] as String);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return AppPageContainer(
      title: 'Expenses (Add / Edit / Delete)',
      subtitle: 'Direct, Fixed & Misc factory expenses in Excel-format table',
      onRefresh: _load,
      children: [
        AppSectionCard(
          title: _editingUuid == null ? 'Add Expense' : 'Edit Expense',
          icon: Icons.receipt_long_outlined,
          actions: [
            if (_editingUuid != null)
              AppSecondaryButton(label: 'Cancel Edit', onPressed: _clearForm),
          ],
          child: Column(
            children: [
              ResponsiveGrid(
                minItemWidth: 220,
                maxColumns: 3,
                children: [
                  AppDropdownField<String>(
                    label: 'Category',
                    value: _selectedCategoryUuid,
                    items: _categories
                        .map((c) => DropdownMenuItem(
                              value: c['category_uuid'] as String,
                              child: Text(c['name'] as String, softWrap: true),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedCategoryUuid = v),
                  ),
                  AppTextField(
                    controller: _amountCtrl,
                    label: 'Amount (₹)',
                    hint: 'e.g. 1200',
                    prefixIcon: Icons.currency_rupee,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  AppTextField(
                    controller: _vendorCtrl,
                    label: 'Vendor / Party',
                    hint: 'Optional',
                    prefixIcon: Icons.store_outlined,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              ResponsiveGrid(
                minItemWidth: 200,
                maxColumns: 3,
                children: [
                  AppTextField(
                    controller: _billCtrl,
                    label: 'Bill No.',
                    hint: 'Optional',
                    prefixIcon: Icons.tag,
                  ),
                  AppDropdownField<String>(
                    label: 'Payment Mode',
                    value: _paymentMode,
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'upi', child: Text('UPI')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                      DropdownMenuItem(value: 'credit', child: Text('Credit')),
                    ],
                    onChanged: (v) => setState(() => _paymentMode = v ?? 'cash'),
                  ),
                  AppDropdownField<String>(
                    label: 'Payment Status',
                    value: _paymentStatus,
                    items: const [
                      DropdownMenuItem(value: 'paid', child: Text('Paid')),
                      DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    ],
                    onChanged: (v) => setState(() => _paymentStatus = v ?? 'paid'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: AppPrimaryButton(
                  label: _editingUuid == null ? 'Save Expense' : 'Update Expense',
                  icon: Icons.save_outlined,
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_expenses.isEmpty)
          const AppEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No Expenses Recorded',
            message: 'Add your first factory expense above to track accurate Profit & Loss.',
          )
        else
          AppDataTable(
            columns: const ['Date', 'Category', 'Vendor', 'Amount', 'Status', 'Actions'],
            rows: _expenses
                .map((e) => [
                      Text(e.expenseDate, softWrap: true),
                      Text(_categoryName(e.categoryUuid), softWrap: true),
                      Text((e.vendorName?.isNotEmpty ?? false) ? e.vendorName! : '—', softWrap: true),
                      Text(
                        MoneyUtils.formatPaise(e.amountPaise),
                        softWrap: true,
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.navyPrimary),
                      ),
                      AppStatusBadge(
                        label: e.paymentStatus.toUpperCase(),
                        tone: e.paymentStatus == 'paid'
                            ? AppStatusTone.success
                            : AppStatusTone.warning,
                      ),
                      AppRowActions(
                        onEdit: () => _startEdit(e),
                        onDelete: () => _delete(e),
                      ),
                    ])
                .toList(),
          ),
      ],
    );
  }
}

