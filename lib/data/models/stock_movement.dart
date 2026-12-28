/// Stock movement model — replaces `Fresh Inward` and `Return Inward` sheets.
class StockMovement {
  static const String tableName = 'stock_movements';
  static const String colUuid = 'movement_uuid';
  static const String colDate = 'movement_date';
  static const String colSkuCode = 'sku_code';
  static const String colType = 'movement_type'; // 'fresh_inward' | 'return_inward'
  static const String colQty = 'qty';
  static const String colNotes = 'notes';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String movementUuid;
  final String movementDate;
  final String skuCode;
  final String movementType;
  final int qty;
  final String? notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const StockMovement({
    required this.movementUuid,
    required this.movementDate,
    required this.skuCode,
    required this.movementType,
    required this.qty,
    this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: movementUuid,
        colDate: movementDate,
        colSkuCode: skuCode,
        colType: movementType,
        colQty: qty,
        colNotes: notes,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory StockMovement.fromMap(Map<String, Object?> m) => StockMovement(
        movementUuid: m[colUuid] as String,
        movementDate: m[colDate] as String,
        skuCode: m[colSkuCode] as String,
        movementType: m[colType] as String,
        qty: (m[colQty] as num).toInt(),
        notes: m[colNotes] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

