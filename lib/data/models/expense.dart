class Expense {
  static const String tableName = 'expenses';
  static const String colUuid = 'expense_uuid';
  static const String colExpenseDate = 'expense_date';
  static const String colCategoryUuid = 'category_uuid';
  static const String colMachineUuid = 'machine_uuid';
  static const String colVendorName = 'vendor_name';
  static const String colBillNo = 'bill_no';
  static const String colAmountPaise = 'amount_paise';
  static const String colPaymentMode = 'payment_mode';
  static const String colPaymentStatus = 'payment_status';
  static const String colNotes = 'notes';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String expenseUuid;
  final String expenseDate; // YYYY-MM-DD
  final String categoryUuid;
  final String? machineUuid; // Nullable => Factory Common overhead
  final String? vendorName;
  final String? billNo;
  final int amountPaise;
  final String paymentMode; // 'cash' | 'upi' | 'bank' | 'credit'
  final String paymentStatus; // 'paid' | 'pending'
  final String? notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const Expense({
    required this.expenseUuid,
    required this.expenseDate,
    required this.categoryUuid,
    this.machineUuid,
    this.vendorName,
    this.billNo,
    required this.amountPaise,
    this.paymentMode = 'cash',
    this.paymentStatus = 'paid',
    this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: expenseUuid,
        colExpenseDate: expenseDate,
        colCategoryUuid: categoryUuid,
        colMachineUuid: machineUuid,
        colVendorName: vendorName,
        colBillNo: billNo,
        colAmountPaise: amountPaise,
        colPaymentMode: paymentMode,
        colPaymentStatus: paymentStatus,
        colNotes: notes,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory Expense.fromMap(Map<String, Object?> m) => Expense(
        expenseUuid: m[colUuid] as String,
        expenseDate: m[colExpenseDate] as String,
        categoryUuid: m[colCategoryUuid] as String,
        machineUuid: m[colMachineUuid] as String?,
        vendorName: m[colVendorName] as String?,
        billNo: m[colBillNo] as String?,
        amountPaise: m[colAmountPaise] as int,
        paymentMode: m[colPaymentMode] as String,
        paymentStatus: m[colPaymentStatus] as String,
        notes: m[colNotes] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}
