/// Embroidery (EMB) job-work tracker — replaces `emb` sheet.
class EmbProgram {
  static const String tableName = 'emb_programs';
  static const String colUuid = 'emb_uuid';
  static const String colChallanNo = 'issue_challan_no';
  static const String colPoNo = 'po_no';
  static const String colIssueDate = 'issue_date';
  static const String colSkuCode = 'sku_code';
  static const String colColour = 'colour';
  static const String colPart = 'part';
  static const String colIssueQty = 'issue_qty';
  static const String colReceivedQty = 'received_qty';
  static const String colStatus = 'status'; // 'PENDING' | 'DONE'
  static const String colRemark = 'remark';
  static const String colDeviceId = 'device_id';
  static const String colCreatedAt = 'created_at';
  static const String colUpdatedAt = 'updated_at';
  static const String colIsDeleted = 'is_deleted';

  final String embUuid;
  final String issueChallanNo;
  final String poNo;
  final String issueDate;
  final String skuCode;
  final String colour;
  final String part;
  final int issueQty;
  final int receivedQty;
  final String status;
  final String? remark;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final bool isDeleted;

  const EmbProgram({
    required this.embUuid,
    required this.issueChallanNo,
    this.poNo = '',
    required this.issueDate,
    required this.skuCode,
    this.colour = '',
    this.part = 'SUIT',
    required this.issueQty,
    this.receivedQty = 0,
    this.status = 'PENDING',
    this.remark,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  int get pendingQty => issueQty - receivedQty;

  Map<String, Object?> toMap() => {
        colUuid: embUuid,
        colChallanNo: issueChallanNo,
        colPoNo: poNo,
        colIssueDate: issueDate,
        colSkuCode: skuCode,
        colColour: colour,
        colPart: part,
        colIssueQty: issueQty,
        colReceivedQty: receivedQty,
        colStatus: status,
        colRemark: remark,
        colDeviceId: deviceId,
        colCreatedAt: createdAt,
        colUpdatedAt: updatedAt,
        colIsDeleted: isDeleted ? 1 : 0,
      };

  factory EmbProgram.fromMap(Map<String, Object?> m) => EmbProgram(
        embUuid: m[colUuid] as String,
        issueChallanNo: m[colChallanNo] as String,
        poNo: (m[colPoNo] as String?) ?? '',
        issueDate: m[colIssueDate] as String,
        skuCode: m[colSkuCode] as String,
        colour: (m[colColour] as String?) ?? '',
        part: (m[colPart] as String?) ?? 'SUIT',
        issueQty: (m[colIssueQty] as num).toInt(),
        receivedQty: (m[colReceivedQty] as num).toInt(),
        status: (m[colStatus] as String?) ?? 'PENDING',
        remark: m[colRemark] as String?,
        deviceId: m[colDeviceId] as String,
        createdAt: m[colCreatedAt] as String,
        updatedAt: m[colUpdatedAt] as String,
        isDeleted: (m[colIsDeleted] as int) == 1,
      );
}

