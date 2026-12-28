class ProductionEntry {
  static const String tableName = 'production_entries';
  static const String colUuid = 'record_uuid';
  static const String colEntryDate = 'entry_date';
  static const String colPartyUuid = 'party_uuid';
  static const String colDesignNo = 'design_no';
  static const String colMachineUuid = 'machine_uuid';
  static const String colEntryType = 'entry_type';
  static const String colTotalStitch = 'total_stitch';
  static const String colRatePaise = 'rate_paise';
  static const String colHeads = 'heads';
  static const String colAmountPerHeadPaise = 'amount_per_head_paise';
  static const String colFinalAmountPaise = 'final_amount_paise';
  static const String colDiscountPaise = 'discount_paise';
  static const String colRejectionPaise = 'rejection_paise';
  static const String colOtherIncomePaise = 'other_income_paise';
  static const String colPaymentStatus = 'payment_status';
  static const String colPaidAmountPaise = 'paid_amount_paise';
  static const String colNotes = 'notes';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String recordUuid;
  final String entryDate; // YYYY-MM-DD
  final String? partyUuid;
  final String designNo;
  final String machineUuid;
  final String entryType; // 'normal' | 'sample' | 'rework' | 'rejected'
  final int totalStitch;
  final int ratePaise;
  final int heads;
  final int amountPerHeadPaise;
  final int finalAmountPaise;
  final int discountPaise;
  final int rejectionPaise;
  final int otherIncomePaise;
  final String paymentStatus; // 'paid' | 'partial' | 'pending'
  final int paidAmountPaise;
  final String? notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const ProductionEntry({
    required this.recordUuid,
    required this.entryDate,
    this.partyUuid,
    required this.designNo,
    required this.machineUuid,
    this.entryType = 'normal',
    required this.totalStitch,
    required this.ratePaise,
    required this.heads,
    required this.amountPerHeadPaise,
    required this.finalAmountPaise,
    this.discountPaise = 0,
    this.rejectionPaise = 0,
    this.otherIncomePaise = 0,
    this.paymentStatus = 'pending',
    this.paidAmountPaise = 0,
    this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  int get netRevenuePaise =>
      finalAmountPaise + otherIncomePaise - discountPaise - rejectionPaise;

  int get pendingAmountPaise =>
      (netRevenuePaise - paidAmountPaise).clamp(0, netRevenuePaise);

  Map<String, Object?> toMap() => {
        colUuid: recordUuid,
        colEntryDate: entryDate,
        colPartyUuid: partyUuid,
        colDesignNo: designNo,
        colMachineUuid: machineUuid,
        colEntryType: entryType,
        colTotalStitch: totalStitch,
        colRatePaise: ratePaise,
        colHeads: heads,
        colAmountPerHeadPaise: amountPerHeadPaise,
        colFinalAmountPaise: finalAmountPaise,
        colDiscountPaise: discountPaise,
        colRejectionPaise: rejectionPaise,
        colOtherIncomePaise: otherIncomePaise,
        colPaymentStatus: paymentStatus,
        colPaidAmountPaise: paidAmountPaise,
        colNotes: notes,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory ProductionEntry.fromMap(Map<String, Object?> m) => ProductionEntry(
        recordUuid: m[colUuid] as String,
        entryDate: m[colEntryDate] as String,
        partyUuid: m[colPartyUuid] as String?,
        designNo: m[colDesignNo] as String,
        machineUuid: m[colMachineUuid] as String,
        entryType: m[colEntryType] as String,
        totalStitch: m[colTotalStitch] as int,
        ratePaise: m[colRatePaise] as int,
        heads: m[colHeads] as int,
        amountPerHeadPaise: m[colAmountPerHeadPaise] as int,
        finalAmountPaise: m[colFinalAmountPaise] as int,
        discountPaise: m[colDiscountPaise] as int,
        rejectionPaise: m[colRejectionPaise] as int,
        otherIncomePaise: m[colOtherIncomePaise] as int,
        paymentStatus: m[colPaymentStatus] as String,
        paidAmountPaise: m[colPaidAmountPaise] as int,
        notes: m[colNotes] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}
