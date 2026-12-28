class Party {
  static const String tableName = 'parties';
  static const String colUuid = 'party_uuid';
  static const String colName = 'name';
  static const String colPartyType = 'party_type';
  static const String colPhone = 'phone';
  static const String colOpeningBalancePaise = 'opening_balance_paise';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String partyUuid;
  final String name;
  final String partyType; // 'customer' | 'supplier' | 'both'
  final String? phone;
  final int openingBalancePaise;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const Party({
    required this.partyUuid,
    required this.name,
    this.partyType = 'customer',
    this.phone,
    this.openingBalancePaise = 0,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: partyUuid,
        colName: name,
        colPartyType: partyType,
        colPhone: phone,
        colOpeningBalancePaise: openingBalancePaise,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory Party.fromMap(Map<String, Object?> m) => Party(
        partyUuid: m[colUuid] as String,
        name: m[colName] as String,
        partyType: m[colPartyType] as String,
        phone: m[colPhone] as String?,
        openingBalancePaise: m[colOpeningBalancePaise] as int,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}
