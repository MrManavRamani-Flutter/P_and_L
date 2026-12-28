/// Master SKU model — combines `sku name` + static columns of `INVENTORY DATA`.
class SkuItem {
  static const String tableName = 'skus';
  static const String colUuid = 'sku_uuid';
  static const String colSkuCode = 'sku_code';
  static const String colStyleCode = 'style_code';
  static const String colSize = 'size';
  static const String colOpeningStock = 'opening_stock';
  static const String colFabricLeadDays = 'fabric_lead_days';
  static const String colWorkLeadDays = 'work_lead_days';
  static const String colSilaiLeadDays = 'silai_lead_days';
  static const String colPrice2025Paise = 'price_2025_paise';
  static const String colPrice2026Paise = 'price_2026_paise';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String skuUuid;
  final String skuCode;
  final String styleCode;
  final String size;
  final int openingStock;
  final int fabricLeadDays;
  final int workLeadDays;
  final int silaiLeadDays;
  final int price2025Paise;
  final int price2026Paise;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const SkuItem({
    required this.skuUuid,
    required this.skuCode,
    this.styleCode = '',
    this.size = '',
    this.openingStock = 0,
    this.fabricLeadDays = 10,
    this.workLeadDays = 10,
    this.silaiLeadDays = 10,
    this.price2025Paise = 0,
    this.price2026Paise = 0,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Map<String, Object?> toMap() => {
        colUuid: skuUuid,
        colSkuCode: skuCode,
        colStyleCode: styleCode,
        colSize: size,
        colOpeningStock: openingStock,
        colFabricLeadDays: fabricLeadDays,
        colWorkLeadDays: workLeadDays,
        colSilaiLeadDays: silaiLeadDays,
        colPrice2025Paise: price2025Paise,
        colPrice2026Paise: price2026Paise,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory SkuItem.fromMap(Map<String, Object?> m) => SkuItem(
        skuUuid: m[colUuid] as String,
        skuCode: m[colSkuCode] as String,
        styleCode: (m[colStyleCode] as String?) ?? '',
        size: (m[colSize] as String?) ?? '',
        openingStock: (m[colOpeningStock] as num).toInt(),
        fabricLeadDays: (m[colFabricLeadDays] as num).toInt(),
        workLeadDays: (m[colWorkLeadDays] as num).toInt(),
        silaiLeadDays: (m[colSilaiLeadDays] as num).toInt(),
        price2025Paise: (m[colPrice2025Paise] as num).toInt(),
        price2026Paise: (m[colPrice2026Paise] as num).toInt(),
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

