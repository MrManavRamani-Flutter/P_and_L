import 'package:uuid/uuid.dart';

import '../../core/utils/date_utils.dart';
import '../../core/utils/device_info_utils.dart';
import '../../data/database/app_database.dart';
import '../security/audit_log_service.dart';

class PartyKhataEntry {
  final String ledgerUuid;
  final String entryDate;
  final String partyName;
  final String category; // Silai | EMB | Checking | Press | Fabric | Other
  final int billPaise;
  final int paidPaise;
  final String paymentMode;
  final String notes;
  final String deviceId;
  final String createdAt;
  final String updatedAt;
  final int isDeleted;

  const PartyKhataEntry({
    required this.ledgerUuid,
    required this.entryDate,
    required this.partyName,
    required this.category,
    required this.billPaise,
    required this.paidPaise,
    required this.paymentMode,
    required this.notes,
    required this.deviceId,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = 0,
  });

  Map<String, Object?> toMap() => {
        'ledger_uuid': ledgerUuid,
        'entry_date': entryDate,
        'party_name': partyName,
        'category': category,
        'bill_paise': billPaise,
        'paid_paise': paidPaise,
        'payment_mode': paymentMode,
        'notes': notes,
        'device_id': deviceId,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'is_deleted': isDeleted,
      };

  factory PartyKhataEntry.fromMap(Map<String, Object?> m) => PartyKhataEntry(
        ledgerUuid: '${m['ledger_uuid'] ?? ''}',
        entryDate: '${m['entry_date'] ?? ''}',
        partyName: '${m['party_name'] ?? ''}',
        category: '${m['category'] ?? 'Silai'}',
        billPaise: (m['bill_paise'] as num?)?.toInt() ?? 0,
        paidPaise: (m['paid_paise'] as num?)?.toInt() ?? 0,
        paymentMode: '${m['payment_mode'] ?? 'Cash'}',
        notes: '${m['notes'] ?? ''}',
        deviceId: '${m['device_id'] ?? ''}',
        createdAt: '${m['created_at'] ?? ''}',
        updatedAt: '${m['updated_at'] ?? ''}',
        isDeleted: (m['is_deleted'] as num?)?.toInt() ?? 0,
      );
}

/// SQLite-backed **Karigar / Party Khata & Payment Ledger**.
/// Synced across Windows, macOS, Android & iOS via Google Drive!
class PartyKhataService {
  PartyKhataService._();
  static final PartyKhataService instance = PartyKhataService._();
  static const String tableName = 'party_ledger_entries';
  final _uuid = const Uuid();

  Future<List<PartyKhataEntry>> listAll() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      tableName,
      where: 'is_deleted = 0',
      orderBy: 'entry_date DESC, created_at DESC',
    );
    return rows.map(PartyKhataEntry.fromMap).toList();
  }

  Future<void> addEntry({
    required String entryDate,
    required String partyName,
    required String category,
    required int billPaise,
    required int paidPaise,
    required String paymentMode,
    String notes = '',
  }) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final e = PartyKhataEntry(
      ledgerUuid: _uuid.v4(),
      entryDate: entryDate,
      partyName: partyName.trim(),
      category: category,
      billPaise: billPaise < 0 ? 0 : billPaise,
      paidPaise: paidPaise < 0 ? 0 : paidPaise,
      paymentMode: paymentMode,
      notes: notes.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert(tableName, e.toMap());
    await AuditLogService.instance.log(
      action: 'CREATE',
      table: tableName,
      recordId: e.ledgerUuid,
      summary: 'Khata ${e.partyName} (${e.category}): Bill ₹${e.billPaise ~/ 100}, Paid ₹${e.paidPaise ~/ 100}',
    );
  }

  Future<void> updateEntry(PartyKhataEntry e) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    final updated = PartyKhataEntry(
      ledgerUuid: e.ledgerUuid,
      entryDate: e.entryDate,
      partyName: e.partyName.trim(),
      category: e.category,
      billPaise: e.billPaise < 0 ? 0 : e.billPaise,
      paidPaise: e.paidPaise < 0 ? 0 : e.paidPaise,
      paymentMode: e.paymentMode,
      notes: e.notes.trim(),
      deviceId: DeviceInfoUtils.deviceId,
      createdAt: e.createdAt,
      updatedAt: now,
    );
    await db.update(tableName, updated.toMap(), where: 'ledger_uuid = ?', whereArgs: [e.ledgerUuid]);
    await AuditLogService.instance.log(
      action: 'UPDATE',
      table: tableName,
      recordId: e.ledgerUuid,
      summary: 'Updated Khata ${updated.partyName}: Bill ₹${updated.billPaise ~/ 100}, Paid ₹${updated.paidPaise ~/ 100}',
    );
  }

  Future<void> softDelete(PartyKhataEntry e) async {
    final db = await AppDatabase.instance.database;
    final now = AppDateUtils.nowIsoUtc();
    await db.update(
      tableName,
      {'is_deleted': 1, 'updated_at': now},
      where: 'ledger_uuid = ?',
      whereArgs: [e.ledgerUuid],
    );
    await AuditLogService.instance.log(
      action: 'DELETE',
      table: tableName,
      recordId: e.ledgerUuid,
      summary: 'Deleted Khata entry for ${e.partyName}',
    );
  }
}

