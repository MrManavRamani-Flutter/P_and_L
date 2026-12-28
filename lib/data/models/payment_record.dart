class PaymentRecord {
  static const String tableName = 'payments';
  static const String colUuid = 'payment_uuid';
  static const String colPaymentDate = 'payment_date';
  static const String colPartyUuid = 'party_uuid';
  static const String colProductionRecordUuid = 'production_record_uuid';
  static const String colDirection = 'direction';
  static const String colAmountPaise = 'amount_paise';
  static const String colPaymentMode = 'payment_mode';
  static const String colNotes = 'notes';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String paymentUuid;
  final String paymentDate;
  final String? partyUuid;
  final String? productionRecordUuid;
  final String direction; // 'in' | 'out'
  final int amountPaise;
  final String paymentMode;
  final String? notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const PaymentRecord({
    required this.paymentUuid,
    required this.paymentDate,
    this.partyUuid,
    this.productionRecordUuid,
    this.direction = 'in',
    required this.amountPaise,
    this.paymentMode = 'cash',
    this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: paymentUuid,
        colPaymentDate: paymentDate,
        colPartyUuid: partyUuid,
        colProductionRecordUuid: productionRecordUuid,
        colDirection: direction,
        colAmountPaise: amountPaise,
        colPaymentMode: paymentMode,
        colNotes: notes,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory PaymentRecord.fromMap(Map<String, Object?> m) => PaymentRecord(
        paymentUuid: m[colUuid] as String,
        paymentDate: m[colPaymentDate] as String,
        partyUuid: m[colPartyUuid] as String?,
        productionRecordUuid: m[colProductionRecordUuid] as String?,
        direction: m[colDirection] as String,
        amountPaise: m[colAmountPaise] as int,
        paymentMode: m[colPaymentMode] as String,
        notes: m[colNotes] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

