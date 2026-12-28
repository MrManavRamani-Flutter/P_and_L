# Issues & Solutions Log — OM MAVTAR STOCK (Part 1)

> Har ek issue jo Excel analysis ya app development mein aaya hai, uski exact details aur diya gaya solution yahan permanently record hai.

---

## A. Excel Formula Bugs Found in `OM MAVTAR STOCK-NOVEMBER-2026.xlsx` (Fixed)

| # | Location in Excel | Exact Problem / Bug | Impact | Solution Applied in App |
|---|---|---|---|---|
| 1 | `INVENTORY DATA!H3` | `=VLOOKUP(A4,last30days!D:AJ,33,0)` — Row 3 mein **`A4`** lookup ho raha tha instead of **`A3`**! | Har SKU ki **Current Month Sale 1 row shift** ho kar galat dikhti thi. | SQL `SUM` + `Map` lookup strictly by exact `sku_code`. |
| 2 | `INVENTORY DATA!D1` & `I1` | `D1 = SUM(D3:D1000)` aur `I1 = SUM(I3:I1020)`, jabki sheet mein **3,484 rows** hain. | Rows `1001–3484` grand total se **miss** ho rahe the. | SQL aggregates (`SUM`) hamesha **100% active rows** par chalte hain. |
| 3 | `INVENTORY DATA!G1` & `S1` | `G1 = sum(G3:G10020)` aur `S1 = sum(S3:S1000020)` — oversized ranges. | Slow performance. | Indexed SQLite queries without fixed row caps. |
| 4 | `emb!M2` (`DAYS`) | `=DAYS360(D2,$O$1,0)` — 30-day month assumption. | Pending days drift. | Exact calendar diff: `InventoryFormulas.exactDaysElapsed(...)`. |
| 5 | `silai program!M2` & `R2` | Hardcoded inline math (`=343-122`, `=25+14`). | Lot history lost. | Dedicated `silai_lots` table with **unlimited lots**. |
| 6 | `DAILY SALES` & `last30days` | **47,560 duplicated `VLOOKUP` formulas**. | Excel heavy/slow. | Single normalized `portal_sales` table. |
| 7 | `DAILY PORTAL SALES!O3` | Blank header column between `Aumira.in` and `extra`. | Unclear channel tracking. | Explicit 12 channels list in `InventoryFormulas.salesChannels`. |
| 8 | `silai program` spelling | `MUDIUM`, `ADVANCE PALNING`, `SILAY PENDING` typos. | Inconsistent filtering. | Standardized enums (`Low`, `Medium`, `High`, `Urgent`). |

---

## B. Deep Codebase Audit — Remaining Issues (Excluding Google Drive)

*Audit Date: 2026-12-28 | Scope: Entire `embroidery_pro/lib/` (except Google Drive sync/OAuth)*

### 1. Critical Logic & Runtime Bugs

| # | Severity | File / Location | Exact Issue | Impact |
|---|---|---|---|---|
| 1 | **HIGH** | `lib/ui/screens/inventory_screen.dart` | **Duplicate SKU code overwrite risk:** `upsertSku()` generates a new `skuUuid` when adding a SKU and uses `ConflictAlgorithm.replace`. If user adds an existing `skuCode` (e.g. `10021-A-L`), it creates a duplicate or hits `UNIQUE` constraint error without a friendly validation message. | Potential runtime SQLite exception or duplicate SKU rows. |
| 2 | **HIGH** | `lib/ui/screens/inward_sales_screen.dart` | **No SKU validation / autocomplete:** User can type any random SKU code (typo like `OM-102-MM`) and save it. It won't link to any row in Stock Master! | Orphaned sales/inward entries that silently disappear from Stock totals. |
| 3 | **HIGH** | `lib/ui/screens/silai_screen.dart` & `emb_screen.dart` | **No validation against over-receiving:** `addSilaiLot()` and `upsertEmbProgram()` allow receiving more qty than issued/pending (can make `pendingQty` negative without warning). | Negative pending quantities corrupt Stock `P req.` calculation. |
| 4 | **HIGH** | `lib/ui/screens/data_preview_screen.dart` | **Still connected to old Production/Expenses/P&L tables (empty!):** Viewer screen shows `Production Entries`, `Expenses`, `P&L` instead of active Part 1 data (**Stock Master, Inward, Portal Sales, Silai, EMB**). | Clicking Viewer shows "No Data To Preview" even though 2,738 real rows exist! |
| 5 | **HIGH** | `lib/ui/screens/recycle_bin_screen.dart` | **Does NOT support Part 1 tables:** Only reads deleted `ProductionEntry`, `Expense`, `Machine`. Deleted `SKUs`, `Stock Movements`, `Portal Sales`, `Silai`, and `EMB` never appear in Trash. | Users cannot restore deleted stock records. |
| 6 | **MEDIUM** | `lib/ui/screens/inventory_screen.dart` (`_openSkuDialog`) | **Missing `TextEditingController.dispose()` on dialog cancel/error if exception occurs**, plus dialog allows negative `Opening Stock` / `Lead Days` / `Price`. | Negative values skew inventory & valuation. |
| 7 | **MEDIUM** | `lib/data/repositories/stock_repository.dart` | **Recent movements/sales capped at `limit: 200`:** `getRecentMovements()` & `getRecentSales()` hide older rows even though 420 movements & 1,044 sales are imported. | User cannot see or search older transactions in `In / Sale` tab. |
| 8 | **MEDIUM** | `lib/ui/screens/inventory_screen.dart` | **`P req.` cell uses `toStringAsFixed(0)` rounding without consistent rule:** `0.4` prints as `0` (amber) even though `pReq > 0` makes it RED. | Confusing color vs number (`0` shown inside a red pill!). |
| 9 | **MEDIUM** | `lib/ui/screens/settings_screen.dart` / `lock_screen.dart` | **No `obscureText` toggle on PIN fields:** PIN is typed in plain visible text on both Login and Settings screens. | Security privacy gap on shared PC/mobile. |
| 10 | **MEDIUM** | `lib/ui/screens/lock_screen.dart` | **App Lock `verifyPin()` has no enter-key submit (`onFieldSubmitted`) and no attempt lockout / cooldown.** | Minor UX friction + unlimited PIN guessing attempts. |

---

### 2. Missing CRUD (Add / Edit / Delete) Across Part 1 Screens

| # | Screen | Current State | What Is Missing |
|---|---|---|---|
| 1 | `Stock Master` (`inventory_screen.dart`) | Add & Edit exist | **Soft Delete SKU** button missing (with confirm dialog + Recycle Bin restore). |
| 2 | `In / Sale` (`inward_sales_screen.dart`) | Add only | **Edit & Delete** missing for Portal Sales, Fresh Inward & Return Inward entries. |
| 3 | `Silai` (`silai_screen.dart`) | Add program & `+ Lot` only | **Edit/Delete Silai Program**, **View/Edit/Delete individual Lots**, and **Date picker** (currently always uses `DateTime.now()`). |
| 4 | `EMB` (`emb_screen.dart`) | Add & Receive qty only | **Edit full challan**, **Delete challan**, **Remark edit**, and **Date picker** (currently always uses `DateTime.now()`). |
| 5 | `In / Sale` (`inward_sales_screen.dart`) | Uses `DateTime.now()` only | **Date Picker** missing — user cannot backdate yesterday's sale/inward entry. |

---

### 3. Missing Filter, Search & Sort Options

| # | Screen | What Is Missing |
|---|---|---|
| 1 | `Stock Master` | **No filter by Size (`M/L/XL/XXL`) or Style Code**, **no Low Stock (1–3) filter button**, **no High-Age/Dead Stock (`>= 90d`) filter**. |
| 2 | `In / Sale` | **No Channel dropdown filter** (e.g. only Amazon / Meesho / Flipkart), **no Date Range filter** (Today / 7d / Month / Custom), **no Fresh vs Return toggle in Inward table** (shows both mixed when mode is not `portal_sale`). |
| 3 | `Silai` | **No Party Name filter**, **no Priority filter** (`Urgent / High / Medium / Low`), **no Overdue (`days > timeline`) filter**. |
| 4 | `EMB` | **No Colour / Part (`SUIT / LACE`) filter**, **no Overdue (`days > threshold`) filter**, **no Date Range filter**. |
| 5 | `AppDataTable` (`app_data_table.dart`) | **Custom `Container` pills (`_cellPill`) extract text safely**, BUT `Row` action cells & `AppStatusBadge` with complex children may sort inconsistently; **no Export-filtered-rows button** on tables. |

---

### 4. Remaining Dark Mode / Hardcoded Color Bugs

| # | File | Hardcoded Light Color / Issue | Fix Needed |
|---|---|---|---|
| 1 | `lib/ui/screens/inventory_screen.dart` | `_cellPill` uses `AppColors.lossBg` / `warningBg` / `profitBg` (bright pastel light backgrounds) and `SummaryCard` passes light `tintBackground` — looks harsh in Dark Mode. | Use dark-mode alpha tints (like `AppStatusBadge` already does). |
| 2 | `lib/ui/screens/silai_screen.dart` & `emb_screen.dart` | `SummaryCard` uses hardcoded `AppColors.navyPrimary` & light `tintBackground` (navy icon/text on dark slate card has low contrast in Dark Mode!). | Use bright readable accent color when `isDark` (e.g. `#93C5FD` instead of `#17365D`). |
| 3 | `lib/ui/screens/sku_ledger_screen.dart` | `SummaryCard` uses hardcoded `AppColors.navyPrimary` and `AppColors.slateSecondary` (low contrast in Dark Mode). | Make accent colors brightness-aware. |
| 4 | `lib/ui/screens/lock_screen.dart` | `backgroundColor: AppColors.background` — stays white/light even when Dark Mode is ON! | Use `Theme.of(context).scaffoldBackgroundColor`. |
| 5 | `lib/ui/screens/app_loading_screen.dart` | `backgroundColor: AppColors.background`, `AppColors.accentSoft`, `AppColors.navyPrimary` — stays light in Dark Mode. | Use `Theme.of(context)` colors. |
| 6 | `lib/ui/screens/data_preview_screen.dart` | CSV preview hardcodes `AppColors.surfaceMuted` and `AppColors.textPrimary`. | Use `Theme.of(context).colorScheme`. |
| 7 | `lib/ui/screens/help_screen.dart` | `P req.` stat row hardcodes `AppColors.navyPrimary` text color. | Use brightness-aware color. |
| 8 | `lib/ui/widgets/app_row_actions.dart` | Edit icon hardcodes `AppColors.navyPrimary` (low contrast in Dark Mode). | Use `Theme.of(context).colorScheme`. |
| 9 | `lib/ui/widgets/charts/*.dart` | All 5 chart widgets (`bar`, `line`, `donut`, `horizontal_bar`, `circular_progress`) hardcode `AppColors.textPrimary` / `textSecondary` / `divider` / `surface`. | Make charts read `Theme.of(context)`. |
| 10 | `lib/main.dart` | `ErrorWidget.builder` hardcodes `AppColors.surfaceMuted` / `AppColors.textPrimary`. | Use neutral fallback readable in both modes. |

---

### 5. Code Quality & Architecture Notes

| # | Item | Details |
|---|---|---|
| 1 | **Flutter 3.47 analyzer infos** | 40+ info-only hints about `package:flutter/material.dart` deprecation + 2 `prefer_const_constructors` in `help_screen.dart`. Zero errors, zero warnings. |
| 2 | **Unused Part-2 legacy files still in repo** | `expense_repository.dart`, `machine_repository.dart`, `pnl_repository.dart`, `production_repository.dart` and old models (`machine.dart`, `production_entry.dart`, `expense.dart`, `party.dart`, `payment_record.dart`, `pnl_summary.dart`) remain only because `data_preview_screen.dart` and `recycle_bin_screen.dart` still reference them. Once those 2 screens switch to Part 1 stock tables, these can be cleanly isolated or kept ready for Part 2. |
| 3 | **Missing unit tests for new logic** | Only 5 baseline tests exist. Should add tests for `InventoryFormulas`, `StockRepository` aggregations, `AppLockService` fallback, and `ExcelSeedImportService` idempotency. |
| 4 | **`InventoryScreen` rebuild performance** | `getInventoryDashboard()` runs 9 SQL aggregate queries on every save/refresh. Fine at 767 SKUs, but adding a search/filter-aware cache or single combined query will make it instant even at 10,000+ SKUs. |

---

## C. Recent Fixes Completed

| # | Commit / Date | Fix Applied |
|---|---|---|
| 1 | `32a30e4` | Fixed macOS close `SIGSEGV` crash (`sqflite_darwin` instead of `sqflite_common_ffi` on macOS) + `CFBundleIconFile = AppIcon`. |
| 2 | `ae49345` | Added Keychain-safe salted SHA-256 SQLite fallback in `AppLockService` for unsigned macOS builds. |
| 3 | `23a66e5` | Fixed invisible cursor in Dark Mode (`Colors.white` in Dark, `#0F172A` in Light) + bright blue focus border globally. |
| 4 | *(Current)* | **Removed Theme tab & all 7 color presets.** Kept ONLY clean **Light / Dark Mode** toggle in `Settings → General` + fixed mobile `Drawer` Dark Mode colors. |
