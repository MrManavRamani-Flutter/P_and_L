/// Silai Program header & child Lot model — replaces `silai program` sheet
/// with UNLIMITED lots (instead of Excel's fixed 22-lot columns).
class SilaiProgram {
  static const String tableName = 'silai_programs';
  static const String colUuid = 'silai_uuid';
  static const String colProDate = 'pro_date';
  static const String colProNo = 'pro_no';
  static const String colPartyName = 'party_name';
  static const String colPriority = 'priority';
  static const String colTimelineDays = 'timeline_days';
  static const String colSkuCode = 'sku_code';
  static const String colGivenDate = 'given_date';
  static const String colQty = 'qty';
  static const String colRepairingQty = 'repairing_qty';
  static const String colNotes = 'notes';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String silaiUuid;
  final String proDate;
  final String proNo;
  final String partyName;
  final String priority; // 'Low' | 'Medium' | 'High' | 'Urgent'
  final int timelineDays;
  final String skuCode;
  final String givenDate;
  final int qty;
  final int repairingQty;
  final String? notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const SilaiProgram({
    required this.silaiUuid,
    required this.proDate,
    required this.proNo,
    required this.partyName,
    this.priority = 'Medium',
    this.timelineDays = 7,
    required this.skuCode,
    required this.givenDate,
    required this.qty,
    this.repairingQty = 0,
    this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: silaiUuid,
        colProDate: proDate,
        colProNo: proNo,
        colPartyName: partyName,
        colPriority: priority,
        colTimelineDays: timelineDays,
        colSkuCode: skuCode,
        colGivenDate: givenDate,
        colQty: qty,
        colRepairingQty: repairingQty,
        colNotes: notes,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory SilaiProgram.fromMap(Map<String, Object?> m) => SilaiProgram(
        silaiUuid: m[colUuid] as String,
        proDate: m[colProDate] as String,
        proNo: m[colProNo] as String,
        partyName: m[colPartyName] as String,
        priority: (m[colPriority] as String?) ?? 'Medium',
        timelineDays: (m[colTimelineDays] as num).toInt(),
        skuCode: m[colSkuCode] as String,
        givenDate: m[colGivenDate] as String,
        qty: (m[colQty] as num).toInt(),
        repairingQty: (m[colRepairingQty] as num?)?.toInt() ?? 0,
        notes: m[colNotes] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

class SilaiLot {
  static const String tableName = 'silai_lots';
  static const String colUuid = 'lot_uuid';
  static const String colSilaiUuid = 'silai_uuid';
  static const String colLotNo = 'lot_no';
  static const String colReceivedQty = 'received_qty';
  static const String colReceivedDate = 'received_date';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String lotUuid;
  final String silaiUuid;
  final int lotNo;
  final int receivedQty;
  final String receivedDate;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const SilaiLot({
    required this.lotUuid,
    required this.silaiUuid,
    required this.lotNo,
    required this.receivedQty,
    required this.receivedDate,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: lotUuid,
        colSilaiUuid: silaiUuid,
        colLotNo: lotNo,
        colReceivedQty: receivedQty,
        colReceivedDate: receivedDate,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory SilaiLot.fromMap(Map<String, Object?> m) => SilaiLot(
        lotUuid: m[colUuid] as String,
        silaiUuid: m[colSilaiUuid] as String,
        lotNo: (m[colLotNo] as num).toInt(),
        receivedQty: (m[colReceivedQty] as num).toInt(),
        receivedDate: m[colReceivedDate] as String,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

