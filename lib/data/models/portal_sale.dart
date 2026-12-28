/// Daily portal sale entry — replaces `DAILY PORTAL SALES`, `DAILY SALES`,
/// `last30days`, and `Last month sale` sheets (47,560+ formulas eliminated!).
class PortalSale {
  static const String tableName = 'portal_sales';
  static const String colUuid = 'sale_uuid';
  static const String colSaleDate = 'sale_date';
  static const String colSkuCode = 'sku_code';
  static const String colChannel = 'channel';
  static const String colQty = 'qty';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String saleUuid;
  final String saleDate;
  final String skuCode;
  final String channel;
  final int qty;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const PortalSale({
    required this.saleUuid,
    required this.saleDate,
    required this.skuCode,
    required this.channel,
    required this.qty,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: saleUuid,
        colSaleDate: saleDate,
        colSkuCode: skuCode,
        colChannel: channel,
        colQty: qty,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory PortalSale.fromMap(Map<String, Object?> m) => PortalSale(
        saleUuid: m[colUuid] as String,
        saleDate: m[colSaleDate] as String,
        skuCode: m[colSkuCode] as String,
        channel: m[colChannel] as String,
        qty: (m[colQty] as num).toInt(),
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

