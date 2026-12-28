class ExpenseCategory {
  static const String tableName = 'expense_categories';
  static const String colUuid = 'category_uuid';
  static const String colName = 'name';
  static const String colGroup = 'expense_group';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String categoryUuid;
  final String name;
  final String expenseGroup; // 'direct' | 'fixed' | 'misc'
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const ExpenseCategory({
    required this.categoryUuid,
    required this.name,
    required this.expenseGroup,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: categoryUuid,
        colName: name,
        colGroup: expenseGroup,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory ExpenseCategory.fromMap(Map<String, Object?> m) => ExpenseCategory(
        categoryUuid: m[colUuid] as String,
        name: m[colName] as String,
        expenseGroup: m[colGroup] as String,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

