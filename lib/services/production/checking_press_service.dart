import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../security/audit_log_service.dart';

class CheckingPressItem {
  final String itemUuid;
  final String stage; // 'CHECKING' | 'PRESS'
  final String issueDate;
  final String challanNo;
  final String partyName;
  final String skuCode;
  final int totalQty;
  final int receivedQty;
  final String status; // 'PENDING' | 'DONE'
  final String notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final int isDeleted;

  const CheckingPressItem({
    required this.itemUuid,
    required this.stage,
    required this.issueDate,
    required this.challanNo,
    required this.partyName,
    required this.skuCode,
    required this.totalQty,
    required this.receivedQty,
    required this.status,
    required this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = 0,
  });

  int get pendingQty => totalQty > receivedQty ? totalQty - receivedQty : 0;

  Map<String, Object?> toMap() => {
        'item_uuid': itemUuid,
        'stage': stage,
        'issue_date': issueDate,
        'challan_no': challanNo,
        'party_name': partyName,
        'sku_code': skuCode,
        'total_qty': totalQty,
        'received_qty': receivedQty,
        'status': status,
        'notes': notes,
        'device_id': deviceId,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'is_deleted': isDeleted,
      };

  factory CheckingPressItem.fromMap(Map<String, Object?> m) => CheckingPressItem(
        itemUuid: '${m['item_uuid'] ?? ''}',
        stage: '${m['stage'] ?? 'CHECKING'}',
        issueDate: '${m['issue_date'] ?? ''}',
        challanNo: '${m['challan_no'] ?? ''}',
        partyName: '${m['party_name'] ?? ''}',
        skuCode: '${m['sku_code'] ?? ''}',
        totalQty: (m['total_qty'] as num?)?.toInt() ?? 0,
        receivedQty: (m['received_qty'] as num?)?.toInt() ?? 0,
        status: '${m['status'] ?? 'PENDING'}',
        notes: '${m['notes'] ?? ''}',
        deviceId: '${m['device_id'] ?? ''}',
        createdAt: '${m['created_at'] ?? ''}',
        updatedAt: '${m['updated_at'] ?? ''}',
        isDeleted: (m['is_deleted'] as num?)?.toInt() ?? 0,
      );
}

/// SQLite-backed **Checking & IN PRESS** Pipeline Service.
/// Synced automatically across Windows, macOS, Android & iOS via Google Drive!
class CheckingPressService {
  CheckingPressService._();
  static final CheckingPressService instance = CheckingPressService._();
  static const String tableName = 'checking_press_items';
  final _uuid = const Uuid();

  Future<List<CheckingPressItem>> listAll() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      tableName,
      where: 'is_deleted = 0',
      orderBy: 'issue_date DESC, created_at DESC',
    );
    return rows.map(CheckingPressItem.fromMap).toList();
  }

  Future<void> addItem({
    required String stage,
    required String issueDate,
    required String challanNo,
    required String partyName,
    required String skuCode,
    required int totalQty,
    int receivedQty = 0,
    String notes = '',
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final safeRecv = receivedQty < 0 ? 0 : receivedQty;
    final item = CheckingPressItem(
      itemUuid: _uuid.v4(),
      stage: stage.toUpperCase(),
      issueDate: issueDate,
      challanNo: challanNo.trim(),
      partyName: partyName.trim(),
      skuCode: skuCode.trim().toUpperCase(),
      totalQty: totalQty < 0 ? 0 : totalQty,
      receivedQty: safeRecv,
      status: (totalQty - safeRecv) <= 0 ? 'DONE' : 'PENDING',
      notes: notes.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(tableName, item.toMap());
    await AuditLogService.instance.log(
      action: 'CREATE',
      table: tableName,
      recordId: item.itemUuid,
      summary: 'Added ${item.stage}: ${item.skuCode} (${item.totalQty} pcs, Ch #${item.challanNo})',
    );
  }

  Future<void> updateItem(CheckingPressItem item) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final updated = CheckingPressItem(
      itemUuid: item.itemUuid,
      stage: item.stage.toUpperCase(),
      issueDate: item.issueDate,
      challanNo: item.challanNo.trim(),
      partyName: item.partyName.trim(),
      skuCode: item.skuCode.trim().toUpperCase(),
      totalQty: item.totalQty < 0 ? 0 : item.totalQty,
      receivedQty: item.receivedQty < 0 ? 0 : item.receivedQty,
      status: (item.totalQty - item.receivedQty) <= 0 ? 'DONE' : 'PENDING',
      notes: item.notes.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: item.createdAt,
      updatedAt: now,
    );
    await db.update(tableName, updated.toMap(), where: 'item_uuid = ?', whereArgs: [item.itemUuid]);
    await AuditLogService.instance.log(
      action: 'UPDATE',
      table: tableName,
      recordId: item.itemUuid,
      summary: 'Updated ${updated.stage}: ${updated.skuCode} (Recd ${updated.receivedQty}/${updated.totalQty})',
    );
  }

  Future<void> moveCheckingToPress(CheckingPressItem item, int qtyToMove) async {
    if (qtyToMove <= 0) return;
    // Mark Checking as received
    await updateItem(CheckingPressItem(
      itemUuid: item.itemUuid,
      stage: item.stage,
      issueDate: item.issueDate,
      challanNo: item.challanNo,
      partyName: item.partyName,
      skuCode: item.skuCode,
      totalQty: item.totalQty,
      receivedQty: item.receivedQty + qtyToMove,
      status: (item.totalQty - (item.receivedQty + qtyToMove)) <= 0 ? 'DONE' : 'PENDING',
      notes: item.notes,
      deviceId: item.deviceId,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
    ));
    // Create corresponding PRESS entry
    await addItem(
      stage: 'PRESS',
      issueDate: AppDateUtils.toIsoDate(DateTime.now()),
      challanNo: item.challanNo,
      partyName: item.partyName,
      skuCode: item.skuCode,
      totalQty: qtyToMove,
      notes: 'Moved from Checking Ch #${item.challanNo}',
    );
  }

  Future<void> softDelete(CheckingPressItem item) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    await db.update(
      tableName,
      {'is_deleted': 1, 'updated_at': now},
      where: 'item_uuid = ?',
      whereArgs: [item.itemUuid],
    );
    await AuditLogService.instance.log(
      action: 'DELETE',
      table: tableName,
      recordId: item.itemUuid,
      summary: 'Deleted ${item.stage}: ${item.skuCode} (${item.totalQty} pcs)',
    );
  }
}

