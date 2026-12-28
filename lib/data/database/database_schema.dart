import '../../core/constants/db_constants.dart';

/// Complete SQLite schema supporting:
/// - Permanent UUIDs (merge-safe across Windows, macOS, Android, iOS)
/// - Soft deletes (`is_deleted = 1`, NEVER hard-delete live history)
/// - Integer paise storage (ZERO floating-point rounding drift)
/// - Full Profit & Loss (Direct / Fixed / Misc expenses + Payments)
/// - Conflict logs, Backup history, and Weekly/Monthly/Yearly Merge logs
class DatabaseSchema {
  static const List<String> createStatements = <String>[
    // 1. Machines
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableMachines} (
      machine_uuid TEXT PRIMARY KEY,
      machine_no TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      default_heads INTEGER NOT NULL DEFAULT 12,
      is_active INTEGER NOT NULL DEFAULT 1,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 2. Parties (Customers / Suppliers)
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableParties} (
      party_uuid TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      party_type TEXT NOT NULL DEFAULT 'customer',
      phone TEXT,
      opening_balance_paise INTEGER NOT NULL DEFAULT 0,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 3. Production Entries
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableProductionEntries} (
      record_uuid TEXT PRIMARY KEY,
      entry_date TEXT NOT NULL,
      party_uuid TEXT,
      design_no TEXT NOT NULL,
      machine_uuid TEXT NOT NULL,
      entry_type TEXT NOT NULL DEFAULT 'normal',
      total_stitch INTEGER NOT NULL,
      rate_paise INTEGER NOT NULL,
      heads INTEGER NOT NULL,
      amount_per_head_paise INTEGER NOT NULL,
      final_amount_paise INTEGER NOT NULL,
      discount_paise INTEGER NOT NULL DEFAULT 0,
      rejection_paise INTEGER NOT NULL DEFAULT 0,
      other_income_paise INTEGER NOT NULL DEFAULT 0,
      payment_status TEXT NOT NULL DEFAULT 'pending',
      paid_amount_paise INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 4. Expense Categories
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableExpenseCategories} (
      category_uuid TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      expense_group TEXT NOT NULL,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 5. Expenses (optional machine_uuid for Machine-wise P&L)
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableExpenses} (
      expense_uuid TEXT PRIMARY KEY,
      expense_date TEXT NOT NULL,
      category_uuid TEXT NOT NULL,
      machine_uuid TEXT,
      vendor_name TEXT,
      bill_no TEXT,
      amount_paise INTEGER NOT NULL,
      payment_mode TEXT NOT NULL DEFAULT 'cash',
      payment_status TEXT NOT NULL DEFAULT 'paid',
      notes TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 6. Payments (Cashflow vs Profit tracking)
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tablePayments} (
      payment_uuid TEXT PRIMARY KEY,
      payment_date TEXT NOT NULL,
      party_uuid TEXT,
      production_record_uuid TEXT,
      direction TEXT NOT NULL DEFAULT 'in',
      amount_paise INTEGER NOT NULL,
      payment_mode TEXT NOT NULL DEFAULT 'cash',
      notes TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',

    // 7. Backup History
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableBackupHistory} (
      backup_uuid TEXT PRIMARY KEY,
      backup_type TEXT NOT NULL,
      file_name TEXT NOT NULL,
      local_path TEXT NOT NULL,
      drive_file_id TEXT,
      file_size_bytes INTEGER NOT NULL,
      sha256_checksum TEXT NOT NULL,
      status TEXT NOT NULL,
      error_message TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    ''',

    // 8. Weekly / Monthly / Yearly Merge Logs
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableMergeLogs} (
      merge_uuid TEXT PRIMARY KEY,
      merge_tier TEXT NOT NULL,
      period_key TEXT NOT NULL,
      start_date TEXT NOT NULL,
      end_date TEXT NOT NULL,
      record_count INTEGER NOT NULL,
      total_revenue_paise INTEGER NOT NULL,
      total_expense_paise INTEGER NOT NULL,
      net_profit_paise INTEGER NOT NULL,
      archive_path TEXT NOT NULL,
      drive_file_id TEXT,
      status TEXT NOT NULL,
      created_at TEXT NOT NULL
    );
    ''',

    // 9. Conflict Logs (when same UUID is edited on 2 devices before sync)
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableConflictLogs} (
      conflict_uuid TEXT PRIMARY KEY,
      table_name TEXT NOT NULL,
      record_uuid TEXT NOT NULL,
      winner_device_id TEXT NOT NULL,
      loser_device_id TEXT NOT NULL,
      loser_payload_json TEXT NOT NULL,
      detected_at TEXT NOT NULL
    );
    ''',

    // 10. App Settings
    '''
    CREATE TABLE IF NOT EXISTS ${DbConstants.tableAppSettings} (
      setting_key TEXT PRIMARY KEY,
      setting_value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    ''',

    // Helpful indexes for fast Daily/Monthly/Yearly reports & merge lookups
    'CREATE INDEX IF NOT EXISTS idx_prod_date ON ${DbConstants.tableProductionEntries}(entry_date);',
    'CREATE INDEX IF NOT EXISTS idx_prod_machine ON ${DbConstants.tableProductionEntries}(machine_uuid);',
    'CREATE INDEX IF NOT EXISTS idx_prod_updated ON ${DbConstants.tableProductionEntries}(updated_at);',
    'CREATE INDEX IF NOT EXISTS idx_exp_date ON ${DbConstants.tableExpenses}(expense_date);',
    'CREATE INDEX IF NOT EXISTS idx_exp_machine ON ${DbConstants.tableExpenses}(machine_uuid);',
    'CREATE INDEX IF NOT EXISTS idx_pay_date ON ${DbConstants.tablePayments}(payment_date);',
  ];

  /// Part 1 (`OM MAVTAR STOCK`) normalized SQLite tables (v2 migration).
  /// Replaces all 10 Excel sheets & eliminates 55,310+ heavy VLOOKUP formulas.
  static const List<String> part1StockStatements = <String>[
    '''
    CREATE TABLE IF NOT EXISTS skus (
      sku_uuid TEXT PRIMARY KEY,
      sku_code TEXT NOT NULL UNIQUE,
      style_code TEXT NOT NULL DEFAULT '',
      size TEXT NOT NULL DEFAULT '',
      opening_stock INTEGER NOT NULL DEFAULT 0,
      fabric_lead_days INTEGER NOT NULL DEFAULT 10,
      work_lead_days INTEGER NOT NULL DEFAULT 10,
      silai_lead_days INTEGER NOT NULL DEFAULT 10,
      price_2025_paise INTEGER NOT NULL DEFAULT 0,
      price_2026_paise INTEGER NOT NULL DEFAULT 0,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS stock_movements (
      movement_uuid TEXT PRIMARY KEY,
      movement_date TEXT NOT NULL,
      sku_code TEXT NOT NULL,
      movement_type TEXT NOT NULL,
      qty INTEGER NOT NULL,
      notes TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS portal_sales (
      sale_uuid TEXT PRIMARY KEY,
      sale_date TEXT NOT NULL,
      sku_code TEXT NOT NULL,
      channel TEXT NOT NULL,
      qty INTEGER NOT NULL,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS silai_programs (
      silai_uuid TEXT PRIMARY KEY,
      pro_date TEXT NOT NULL,
      pro_no TEXT NOT NULL,
      party_name TEXT NOT NULL,
      priority TEXT NOT NULL DEFAULT 'Medium',
      timeline_days INTEGER NOT NULL DEFAULT 7,
      sku_code TEXT NOT NULL,
      given_date TEXT NOT NULL,
      qty INTEGER NOT NULL,
      repairing_qty INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS silai_lots (
      lot_uuid TEXT PRIMARY KEY,
      silai_uuid TEXT NOT NULL,
      lot_no INTEGER NOT NULL,
      received_qty INTEGER NOT NULL,
      received_date TEXT NOT NULL,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS emb_programs (
      emb_uuid TEXT PRIMARY KEY,
      issue_challan_no TEXT NOT NULL,
      po_no TEXT NOT NULL DEFAULT '',
      issue_date TEXT NOT NULL,
      sku_code TEXT NOT NULL,
      colour TEXT NOT NULL DEFAULT '',
      part TEXT NOT NULL DEFAULT 'SUIT',
      issue_qty INTEGER NOT NULL,
      received_qty INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'PENDING',
      remark TEXT,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      is_deleted INTEGER NOT NULL DEFAULT 0
    );
    ''',
    'CREATE INDEX IF NOT EXISTS idx_mov_sku_date ON stock_movements(sku_code, movement_date);',
    'CREATE INDEX IF NOT EXISTS idx_sale_sku_date ON portal_sales(sku_code, sale_date);',
    'CREATE INDEX IF NOT EXISTS idx_silai_sku ON silai_programs(sku_code);',
    'CREATE INDEX IF NOT EXISTS idx_lot_silai ON silai_lots(silai_uuid);',
    'CREATE INDEX IF NOT EXISTS idx_emb_sku ON emb_programs(sku_code);',
    '''
    CREATE TABLE IF NOT EXISTS monthly_stock_snapshots (
      snapshot_uuid TEXT PRIMARY KEY,
      period_key TEXT NOT NULL,
      period_label TEXT NOT NULL,
      year INTEGER NOT NULL,
      month INTEGER NOT NULL,
      sku_code TEXT NOT NULL,
      opening_stock INTEGER NOT NULL DEFAULT 0,
      fresh_inward INTEGER NOT NULL DEFAULT 0,
      return_inward INTEGER NOT NULL DEFAULT 0,
      outward_sale INTEGER NOT NULL DEFAULT 0,
      closing_stock INTEGER NOT NULL DEFAULT 0,
      silai_pending INTEGER NOT NULL DEFAULT 0,
      emb_pending INTEGER NOT NULL DEFAULT 0,
      valuation_2026_paise INTEGER NOT NULL DEFAULT 0,
      closed_at TEXT NOT NULL,
      UNIQUE(period_key, sku_code)
    );
    ''',
    'CREATE INDEX IF NOT EXISTS idx_snap_period ON monthly_stock_snapshots(period_key);',
    'CREATE INDEX IF NOT EXISTS idx_snap_year ON monthly_stock_snapshots(year);',
  ];

  /// Default P&L Expense Categories seeded on first run.
  static const List<Map<String, String>> defaultExpenseCategories = [
    {'id': 'cat_thread', 'name': 'Thread / Yarn', 'group': 'direct'},
    {'id': 'cat_zari', 'name': 'Zari / Sequins / Beads', 'group': 'direct'},
    {'id': 'cat_backing', 'name': 'Backing / Fusing Paper', 'group': 'direct'},
    {'id': 'cat_spares', 'name': 'Needles / Oil / Spares', 'group': 'direct'},
    {'id': 'cat_wages', 'name': 'Direct Operator Wages', 'group': 'direct'},
    {'id': 'cat_electricity', 'name': 'Electricity Bill', 'group': 'fixed'},
    {'id': 'cat_rent', 'name': 'Factory Rent', 'group': 'fixed'},
    {'id': 'cat_salary', 'name': 'Fixed Salaries / Helpers', 'group': 'fixed'},
    {'id': 'cat_maintenance', 'name': 'Machine AMC / Maintenance', 'group': 'fixed'},
    {'id': 'cat_transport', 'name': 'Transport / Delivery', 'group': 'misc'},
    {'id': 'cat_packaging', 'name': 'Packaging / Office / Tea', 'group': 'misc'},
  ];
}

