# Issues & Solutions Log — OM MAVTAR STOCK (Part 1)

> Har ek issue jo Excel analysis ya app development mein aaya hai, uski exact details aur diya gaya solution yahan permanently record hai.

---

## A. Excel Formula Bugs Found in `OM MAVTAR STOCK-NOVEMBER-2026.xlsx`

| # | Location in Excel | Exact Problem / Bug | Impact | Solution Applied in App |
|---|---|---|---|---|
| 1 | `INVENTORY DATA!H3` | `=VLOOKUP(A4,last30days!D:AJ,33,0)` — Row 3 mein **`A4`** lookup ho raha tha instead of **`A3`**! | Har SKU ki **Current Month Sale 1 row shift** ho kar galat dikhti thi. | SQL `SUM` + `Map` lookup strictly by exact `sku_code` (zero row-shift bug!). |
| 2 | `INVENTORY DATA!D1` & `I1` | `D1 = SUM(D3:D1000)` aur `I1 = SUM(I3:I1020)`, jabki sheet mein **3,484 rows** hain (`B1 = SUM(B3:B3484)`). | Rows `1001–3484` ka Return Inward aur Last 30 Days Sale grand total se **miss** ho raha tha. | SQL aggregates (`SUM`) hamesha **100% active rows** par chalte hain — koi hardcoded row range nahi. |
| 3 | `INVENTORY DATA!G1` & `S1` | `G1 = sum(G3:G10020)` aur `S1 = sum(S3:S1000020)` — random oversized ranges. | Performance slow aur inconsistent formula maintenance. | Clean indexed SQLite queries without fixed row caps. |
| 4 | `emb!M2` (`DAYS`) | `=DAYS360(D2,$O$1,0)` — har mahine ko 30 din maankar days nikaalta tha. | Real calendar days pending **galat** dikhte the (e.g., 31-day months / Feb mein drift). | Exact calendar diff: `DateTime.now().difference(issueDate).inDays`. |
| 5 | `silai program!M2` & `R2` | Hardcoded inline math jaise `=343-122` aur `=25+14`. | Lot history aur audit trail lost hota tha; manual editing error risk. | Dedicated `silai_lots` child table with **unlimited lots** (no 22-lot cap!). |
| 6 | `DAILY SALES` & `last30days` | 23,781 + 23,779 = **47,560 duplicated `VLOOKUP` formulas** sirf data copy karne ke liye. | Excel heavy/slow hota tha aur ek sort se saare formulas toot jaate the. | Single normalized `portal_sales` table → `DAILY SALES`, `Last 30 Days`, aur `Last Month` sab auto-computed! |
| 7 | `DAILY PORTAL SALES!O3` | Blank header column between `Aumira.in` and `extra`. | Unclear channel tracking. | Clean explicit list of channels (11 named + `Other`). |
| 8 | `silai program` spelling | `MUDIUM`, `ADVANCE PALNING`, `SILAY PENDING` typos. | Inconsistent filtering/reporting. | Standardized dropdown enums (`Low`, `Medium`, `High`, `Urgent`). |

---

## B. App Architecture & Data Safety Issues Fixed

| # | Issue | Solution Applied |
|---|---|---|
| 1 | `RangeError` risk in filtered/paginated tables | `AppDataTable.computeSlice(...)` clamps `page`, `start`, and `end` safely + unit tested. |
| 2 | Floating-point currency drift | All money values stored as **integer paise** (`price_2025_paise`, `price_2026_paise`, etc.). |
| 3 | Schema upgrade losing old data | SQLite `onUpgrade` (`version: 1 → 2`) adds Part 1 tables using `CREATE TABLE IF NOT EXISTS` — **zero data loss**. |
| 4 | Hard delete breaking audit/history | Every table uses `is_deleted = 1` soft delete with `updated_at` timestamp + Recycle Bin restore. |
| 5 | UI complexity for end user | Clean, simple 4-step workflow: **Stock Master**, **Inward & Sales**, **Silai**, **EMB** — user only enters raw data, every total & reorder qty auto-calculates! |
| 6 | Text clipping / ellipsis on mobile | All cards, tables, and rows use `softWrap: true` + horizontal scroll on wide tables. |
| 7 | Sudden runtime crashes | `runZonedGuarded`, `FlutterError.onError`, `PlatformDispatcher.instance.onError`, and custom `ErrorWidget.builder`. |

---

## C. Pending External Setup (Not Code Bugs)
1. **Google Drive OAuth Credentials:** Add real Desktop Client ID/Secret (`--dart-define`), Android SHA-1, and iOS URL scheme from Google Cloud Console, and publish Consent Screen to **In production** (fixes 7-day token expiry).
2. **Real Excel Data Import (Optional Next Step):** CSV/XLSX bulk importer to load existing 3,484 SKUs from `OM MAVTAR STOCK-NOVEMBER-2026.xlsx` in 1 click.

