import '../../core/utils/date_utils.dart';
import '../../core/utils/money_utils.dart';
import '../../data/database/app_database.dart';
import '../branding/app_branding_service.dart';

/// Generates an accurate 1-Tap **Daily Owner WhatsApp Closing Report**
/// directly from live SQLite tables (zero hardcoded/fake numbers).
class DailyReportService {
  DailyReportService._();
  static final DailyReportService instance = DailyReportService._();

  Future<String> buildTodayWhatsAppSummary({DateTime? date}) async {
    final target = date ?? DateTime.now();
    final iso = AppDateUtils.toIsoDate(target);
    final db = await AppDatabase.instance.database;

    final freshToday = _firstInt(await db.rawQuery(
      "SELECT COALESCE(SUM(qty), 0) AS t FROM stock_movements WHERE is_deleted = 0 AND movement_type = 'fresh_inward' AND movement_date = ?",
      [iso],
    ));
    final returnToday = _firstInt(await db.rawQuery(
      "SELECT COALESCE(SUM(qty), 0) AS t FROM stock_movements WHERE is_deleted = 0 AND movement_type = 'return_inward' AND movement_date = ?",
      [iso],
    ));
    final saleRows = await db.rawQuery(
      'SELECT channel, COALESCE(SUM(qty), 0) AS t FROM portal_sales WHERE is_deleted = 0 AND sale_date = ? GROUP BY channel ORDER BY t DESC',
      [iso],
    );
    final salesToday = saleRows.fold<int>(0, (s, r) => s + ((r['t'] as num?)?.toInt() ?? 0));

    final silaiPend = _firstInt(await db.rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN qty - recv > 0 THEN qty - recv ELSE 0 END), 0) AS t
      FROM (
        SELECT p.qty AS qty, COALESCE(SUM(l.received_qty), 0) AS recv
        FROM silai_programs p
        LEFT JOIN silai_lots l ON l.silai_uuid = p.silai_uuid AND l.is_deleted = 0
        WHERE p.is_deleted = 0
        GROUP BY p.silai_uuid, p.qty
      )
    '''));

    final embPend = _firstInt(await db.rawQuery(
      'SELECT COALESCE(SUM(CASE WHEN issue_qty - received_qty > 0 THEN issue_qty - received_qty ELSE 0 END), 0) AS t FROM emb_programs WHERE is_deleted = 0',
    ));

    final khataDue = _firstInt(await db.rawQuery(
      'SELECT COALESCE(SUM(bill_paise - paid_paise), 0) AS t FROM party_ledger_entries WHERE is_deleted = 0',
    ));

    final totalSkus = _firstInt(await db.rawQuery(
      'SELECT COUNT(*) AS t FROM skus WHERE is_deleted = 0',
    ));

    final channelLines = saleRows
        .where((r) => ((r['t'] as num?)?.toInt() ?? 0) > 0)
        .map((r) => '  • ${r['channel']}: *${r['t']} pcs*')
        .toList();

    return [
      '*${AppBrandingService.instance.currentAppName} — Daily Report ($iso)*',
      '',
      '📦 *Today Stock Movement:*',
      '• Fresh Inward: *$freshToday pcs*',
      '• Return Inward: *$returnToday pcs*',
      '• Outward / Portal Sales: *$salesToday pcs*',
      if (channelLines.isNotEmpty) ...channelLines,
      '',
      '🧵 *Pipeline Pending:*',
      '• Silai Pending: *$silaiPend pcs*',
      '• EMB Pending: *$embPend pcs*',
      '• Active Master SKUs: *$totalSkus*',
      '',
      '💰 *Karigar / Party Khata Balance Due:* ${MoneyUtils.formatPaise(khataDue)}',
    ].join('\n');
  }

  int _firstInt(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return 0;
    return (rows.first.values.first as num?)?.toInt() ?? 0;
  }
}

