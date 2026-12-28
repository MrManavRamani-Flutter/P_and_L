# Embroidery Production Pro — Version Changelog & Issue Tracker

> Every version update, new feature, fixed issue, and remaining open item is tracked here so nothing is ever lost or repeated.

---

## v1.3.1 — 28 December 2026 (Current)
### Ref Screenshots Audit (All 15 Screenshots Verified)
- **`SilaiScreen` Upgraded:** Added KPI cards (`Total Given`, `Received`, `Pending`, `Completion %`), quick status filters (`All`, `Pending`, `Completed`), compact no-scroll desktop table, and visible **`Notes / Shortage Remark`** column (matches Excel col `O`: e.g., `"1 DAGA WALO"`, `"2 pis fabric ochu"`).
- **`EmbScreen` Upgraded:** Added KPI cards (`Total Issued`, `Received`, `EMB Pending`, `Completion %`), quick filters (`All`, `Pending`, `Done`), red/green `Pending` pill, and compact no-scroll desktop table.
- Verified `Return Inward` (`1,422`), `Fresh Inward` (`1,939`), `DAILY SALES` (`2,146`), `Last month sale` (`2,466`), `last30days` (`2,238`), and `INVENTORY DATA` (`8,976` stock, `503` EMB pending).
- **Fixed `Silai Pending` vs `EMB Pending` filter bug:** Both KPI cards previously pointed to the same combined `pendingWork` filter; split into distinct `silaiPending` and `embPending` filters & buttons.
- **Added Global Combined App Theme (`AppThemeService`):** Light / Dark Mode + 5 Brand Color Presets (`Navy`, `Emerald`, `Indigo`, `Slate`, `Teal`) updating the ENTIRE app simultaneously (AppBar, Sidebar, Cards, Tables, Buttons, Inputs).
- **Tabbed Settings Screen:** Cleanly organized into 3 tabs (`General`, `Theme`, `Security`).

---

## v1.3.0 — 28 December 2026
### Fixed Issues
- **CRITICAL: Fixed macOS `EXC_BAD_ACCESS (SIGSEGV)` crash in `DartWorker` during window close** by guarding `onWindowClose()` against re-entry, stopping `AutoBackupScheduler` before SQLite teardown, adding bounded WAL checkpoint timeout, and adding `_isClosing` guard in `AppDatabase`.

### New Features
- **Dedicated Help & Excel Guide Screen (`Help` tab — `HelpScreen`):** Step-by-step explanation of all 10 Excel sheets mapped to app tabs, every formula, Red/Amber/Green color meanings, and daily workflow.
- **Custom Corporate App Logo (`assets/logo/app_icon_1024.png`)** generated and applied across **all 4 platforms**: macOS (`AppIcon.appiconset`), iOS (`AppIcon.appiconset`), Android (`mipmap-*/ic_launcher.png`), and Windows (`app_icon.ico`).
- **Display Names Updated Across All 4 Platforms:** `OM MAVTAR Stock & P&L` set in macOS `Info.plist`, iOS `Info.plist`, Android `AndroidManifest.xml`, and Windows `main.cpp`.

---

## v1.2.1 — 28 December 2026
### UI / UX Upgrades
- **Zero Horizontal Scroll on Desktop:** Compact `AppDataTable` (`columnSpacing: 8`, `horizontalMargin: 10`, short headers, `maxWidth: 1600`) fits ALL 15 columns + `Ledger / Edit` actions on ONE single screen.
- **Google Sheet Conditional Color Highlighting:**
  - `Stock`: Red (`<= 0` empty), Amber (`1–3` low), Green (`> 3` healthy)
  - `Age`: Red (`<= 15d` critical when moving), Amber (`16–45d`), Green (`>= 90d`)
  - `P req`: Red (`> 0` reorder now), Amber (`0` borderline), Green (`< 0` sufficient)
  - `Silai` & `EMB`: Amber pill when pending > 0
- **Clickable KPI Cards + 1-Click Filter Buttons:** `All`, `Empty (0)`, `Reorder`, and `Pending Work`.

---

## v1.2.0 — 28 December 2026
### New Features
- **Full Real Excel Data Imported (`OM MAVTAR STOCK-NOVEMBER-2026.xlsx`)** via validated bundled seed (`assets/seed/om_mavtar_stock_seed.json`, 358 KB) + `ExcelSeedImportService` auto-load on first launch:
  - **767 SKUs** (2,024 blank rows skipped, 0 negative qty, 0 duplicate SKUs)
  - **420 Stock Movements** (`Fresh Inward` + `Return Inward`)
  - **1,044 Portal Sales** (12 channels)
  - **178 Silai Programs + 201 Received Lots**
  - **128 EMB Programs**
- **Complete SKU Ledger Viewer (`SkuLedgerScreen`):** Click the book icon on any SKU in `Stock` to view its full chronological stock balance, Inward/Sales history, Silai programs, and EMB challans.

### Cleanup
- Removed 7 unused extra screens (`dashboard_screen.dart`, `production_entry_screen.dart`, `records_screen.dart`, `expenses_screen.dart`, `pnl_screen.dart`, `coming_soon_screen.dart`, `no_data_screen.dart`). Project now contains only clean, working screens.

---

## v1.1.1 — 28 December 2026
### New Features
- **Customizable App / Software Name (`AppBrandingService`)** backed by SQLite `app_settings` — default set to **`OM MAVTAR Stock & P&L`**.
- **Settings Screen → App / Software Name card:** Change or reset software name anytime; updates LIVE across AppBar, Drawer, Lock Screen & window title without restart.
- **Unified Database Version 1** (`dbVersion = 1`) with `onOpen` safety check (`CREATE TABLE IF NOT EXISTS`).
- **Sortable, Searchable & Paginated `AppDataTable`** with 1-click `Clear` button & numeric-aware sorting (`↑ / ↓`).

---

## v1.1.0 — 28 December 2026
### New Features
- **All 10 Excel sheets mapped cleanly** into 6 normalized SQLite v2 tables (`skus`, `stock_movements`, `portal_sales`, `silai_programs`, `silai_lots`, `emb_programs`) with safe `onUpgrade` migration (`CREATE TABLE IF NOT EXISTS`).
- **Bug-free `InventoryFormulas` engine** replacing 55,310+ heavy Excel formulas (`Office Inventory`, `Last 30 Days`, `Avg/Day`, `Age 1`, `Lead`, `P req.`, `Silai Pending`, `EMB Pending`, exact calendar `Days`, SKU 2025/2026 Valuation).
- **4 simple, easy-to-read screens:** `Stock` (`InventoryScreen`), `In / Sale` (`InwardSalesScreen` — Fresh Inward, Return Inward & 12 Sales Channels), `Silai` (`SilaiScreen` — unlimited lot receipts!), `EMB` (`EmbScreen`).
- **Dedicated `ISSUES_AND_SOLUTIONS.md`** listing all 8 Excel bugs found + every app fix applied.
- **Navigation simplified** in `HomeShell` to focus cleanly on Part 1 + Viewer, Backup, Trash & Settings.

---

## v1.0.5 — 28 December 2026
### New Features
- **Branded Smooth Loading Screen** (`AppLoadingScreen`) wired into startup Lock Gate so the app never looks hung/frozen.
- **Dedicated "No Data Found" Screen** (`NoDataScreen`) — responsive, reusable full-screen empty state with optional action button.
- **Dedicated "Coming Soon" Screen** (`ComingSoonScreen`) — clean roadmap placeholder for upcoming modules across all 4 platforms.

---

## v1.0.4 — 28 December 2026
### New Features
- **Range-Safe Pagination & Search Filter** built directly into `AppDataTable` (`10 / 25 / 50 / 100` rows per page, live search across row text, `Prev / Next` controls, `"Showing X–Y of Z"` counter).
- Automatically active on **Records, Expenses, Viewer (Excel/PDF), Backup Matrix, and Recycle Bin** tables.
- Added `AppDataTable.computeSlice(...)` static helper with unit tests guaranteeing **zero `RangeError`** on empty or shrinking datasets.
- Created this permanent **`CHANGELOG.md`** version & issue tracker.

---

## v1.0.3 — 28 December 2026
### New Features
- **Global Runtime Crash Protection** (`runZonedGuarded`, `FlutterError.onError`, `PlatformDispatcher.instance.onError`, custom `ErrorWidget.builder`).
- **Auto-Dismiss Delay on `AppSnackbar`** (2.5s success/info, 3s warning, 4s error + `clearSnackBars()`).
- **Recycle Bin (`Trash` tab)** — View & restore soft-deleted Production Entries, Expenses, and Machines 100+ times freely with UUID safety.
- **Pure-Flutter Charts & Progress Library** (`AppBarChart`, `AppDonutChart`, `AppLineChart`, `AppCircularProgress`, `AppHorizontalBarChart`) wired into `P&L` screen.
- **Centralized Theme (`lib/core/theme/theme.dart`)** & **Separate Strings Folder (`lib/core/strings/strings.dart`)**.
- **PDF / Excel (`.xlsx`) / CSV Viewer & Export Screen (`Viewer` tab)** (`report_export_service.dart` + `data_preview_screen.dart`).
- **Full Production Entry P&L Fields** (`Other Income`, `Discount`, `Rejection`, `Paid Amount`, `Payment Status`).
- **Production Records Edit Dialog** (full Add / Edit / Soft Delete).

### Fixed Issues
- Fixed `CardTheme` → `CardThemeData` for Flutter 3.47+.
- Removed duplicate `sqflite` import in `app_database.dart`.
- Added `tableName` & `col*` constants to `ProductionEntry`, `Expense`, `BackupRecord` (matching `Machine`, `Party`, `ExpenseCategory`, `PaymentRecord`, `MergeLog`).
- Cleaned `analysis_options.yaml` warning (`flutter_lints` include removed).
- Fixed `prefer_const_constructors` hints in `report_export_service.dart` & `main.dart`.

---

## v1.0.2 — 28 December 2026
### New Features
- **Offline App Lock / Login System** (`AppLockService`, salted SHA-256 hash in OS secure storage, in-memory session unlock so reopening always asks for PIN).
- **Settings Screen:** Lock ON/OFF toggle, Setup PIN, Change PIN, Reset Lock, Forgot PIN offline recovery, Lock Now.
- **Customizable Widgets Library** (`AppPageContainer`, `ResponsiveGrid`, `SummaryCard`, `AppSectionCard`, `AppStatRow`, `AppStatusBadge`, `AppPrimaryButton`, `AppSecondaryButton`, `AppDangerButton`, `AppTextField`, `AppDropdownField`, `AppInfoBanner`, `AppEmptyState`, `AppConfirmDialog`, `AppProgressBar`, `AppRowActions`).
- **Excel-format Expenses Screen** with Add / Edit / Soft Delete.

---

## v1.0.1 — 28 December 2026
### New Features
- Generated official Flutter native runners for **4 platforms ONLY**: `windows/`, `macos/`, `android/`, `ios/` (**NO `web/`**, **NO `linux/`**).
- Core offline-first SQLite WAL database (`sqflite_common_ffi` + `sqflite`) with `VACUUM INTO` snapshot & `PRAGMA integrity_check`.
- 4-Tier Backup & Non-Destructive Merge Engine (`Daily`, `DeviceSync`, `Weekly`, `Monthly`, `Yearly`) + Google Drive API v3 OAuth 2.0 service.
- Master Specification updated to **Document Version 2.1** (v1.0 preserved safely).

---

## Open / Remaining Issues Tracker
| # | Item | Priority | Status |
|---|------|----------|--------|
| 1 | Google Drive OAuth Client IDs (Desktop, Android SHA-1, iOS Info.plist) + Publish Consent Screen to **In production** | High | Pending user Google Cloud setup |
| 2 | Selectable Google Drive Backup Restore UI list on `BackupSyncScreen` | High | Backend ready (`RestoreService`), UI list pending |
| 3 | Actual live build/run verification on Windows, macOS, Android, and iOS | High | `flutter analyze` (0 errors) & unit tests passing; native run pending |
| 4 | Dedicated **Machines & Parties CRUD / Ledger** screen | Medium | Models & DB tables ready, UI pending |
| 5 | Direct "Open / Share" button for exported `.xlsx` / `.csv` / `.pdf` files | Medium | Save working cleanly; open/share button pending |
| 6 | Windows Task Scheduler helper for backups while app is completely closed | Medium | Documented, script pending |
| 7 | Move remaining inline English strings on secondary screens into `lib/core/strings/` | Low | `home_shell` & `dashboard` done |
| 8 | Flutter 3.47 `material.dart` → `material_ui.dart` deprecation info hints | Low | Non-blocking info notice only |

