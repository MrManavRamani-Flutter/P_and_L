# Embroidery Production Pro (`v1.0.5+5`)

Offline-first **Embroidery Production Management, Profit & Loss (P&L), 4-Tier Safe Backup & Merge, PDF/Excel/CSV Viewer, and Google Drive Two-Way Sync** application built with **Flutter**.

> **Supported Platforms ONLY:** **Windows Desktop**, **macOS Desktop**, **Android Mobile**, and **iOS (iPhone)**.
> *(NO Web and NO Linux platforms are included.)*

---

## Key Features

- **Production Entry & Calculation Engine**
  - Exact formula with decimal-safe integer-paise arithmetic (zero floating-point rounding drift):
    - `Final Stitch = Total Stitch ÷ 1,000`
    - `Amount (1 Head) = Final Stitch × Rate`
    - `Final Amount = Heads × Amount`
    - `Adjusted Net Revenue = Final Amount + Other Income − Discount − Rejection`
  - Live formula explanation panel inside the Entry screen.
  - Full **Add / Edit / Soft Delete** on Production Records & Expenses.
- **Complete Profit & Loss (P&L) Module**
  - Categorized expenses (`Direct`, `Fixed / Overhead`, `Misc`).
  - Indian Financial Year (`1 Apr – 31 Mar`) and Calendar Year (`1 Jan – 31 Dec`) toggle.
  - Pure-Flutter responsive **Charts & Progress Library** (`AppBarChart`, `AppDonutChart`, `AppLineChart`, `AppCircularProgress`, `AppHorizontalBarChart`).
- **Excel-Style Paginated Data Tables**
  - Live **Search / Filter** bar + **Rows-per-page** (`10 / 25 / 50 / 100`) + `Prev / Next` controls.
  - Range-safe `AppDataTable.computeSlice(...)` guarantees zero `RangeError`.
  - Horizontal scroll with `softWrap: true` everywhere — **zero text ellipsis (`...`)**.
- **PDF / Excel (`.xlsx`) / CSV Viewer & Export**
  - Dedicated `Viewer` tab to preview & export Production, Expenses, and P&L reports as `.xlsx`, `.csv`, or styled A4 `.pdf`.
  - Files save safely to `Documents/EmbroideryPro_Exports/`.
- **Recycle Bin (`Trash` Tab)**
  - Every delete is a **soft delete (`is_deleted = 1`)**.
  - Restore deleted Production Entries, Expenses, and Machines 100+ times freely with zero corruption.
- **Offline App Lock / Security System**
  - PIN & Security Question answer stored as **salted SHA-256 hashes** in OS secure storage (Windows Credential Manager / macOS Keychain / Android Keystore / iOS Keychain).
  - Session unlock is strictly in-memory — reopening the app always shows the **Login / Lock Screen** when Lock is ON.
  - Settings include **Lock ON/OFF**, **Change PIN**, **Reset Lock**, **Forgot PIN** (offline recovery), and **Lock Now**.
- **Google Drive Backup & 4-Tier Non-Destructive Merge (NO Firebase / NO Supabase)**
  - Live SQLite DB (WAL mode) stays offline-first in the OS App Support directory.
  - Clean backups use `PRAGMA wal_checkpoint(TRUNCATE)` → `VACUUM INTO` → `PRAGMA integrity_check` → atomic `.tmp` rename → SHA-256 `manifest.json`.
  - Separate `DeviceSync/<DEVICE>/` folders (`WINDOWS_PC`, `MACOS_PC`, `ANDROID_MOBILE`, `IPHONE_IOS`) — **zero overwrites** across devices.
  - Daily Backup (`8:00 PM` + App Close + Manual), Weekly Merge, Monthly Merge, and Yearly Merge (never deletes live records).
- **Stability & Maintainability**
  - Global runtime crash protection (`runZonedGuarded`, `FlutterError.onError`, `PlatformDispatcher.instance.onError`, custom `ErrorWidget.builder`).
  - Smooth branded `AppLoadingScreen`, `NoDataScreen`, and `ComingSoonScreen`.
  - Auto-dismiss `AppSnackbar` with configurable delay.
  - Centralized **Theme** (`lib/core/theme/theme.dart`) and **Strings** (`lib/core/strings/strings.dart`).
  - Every table has its own model class with `tableName` & `col*` constants inside `lib/data/models/`.

---

## Project Structure

```text
embroidery_pro/
├── android/                  # Android native runner
├── ios/                      # iOS native runner
├── macos/                    # macOS native runner
├── windows/                  # Windows native runner
├── lib/
│   ├── main.dart             # Entry point + global crash protection + desktop close hook
│   ├── app.dart              # Startup Lock Gate + AppLoadingScreen
│   ├── core/
│   │   ├── config/           # AppConfig & GoogleDriveConfig
│   │   ├── constants/        # DbConstants
│   │   ├── strings/          # Centralized UI strings (barrel: strings.dart)
│   │   ├── theme/            # Colors, spacing, typography, ThemeData (barrel: theme.dart)
│   │   └── utils/            # MoneyUtils (paise math), DateUtils (FY/CY), HashUtils, DeviceInfo
│   ├── data/
│   │   ├── database/         # AppDatabase (WAL + VACUUM INTO) & DatabaseSchema
│   │   ├── models/           # 1 class model per SQLite table (barrel: models.dart)
│   │   └── repositories/     # Production, Expense, Machine, P&L, Recycle Bin repositories
│   ├── services/
│   │   ├── backup/           # BackupService, MergeEngine, RestoreService, AutoBackupScheduler
│   │   ├── drive/            # GoogleDriveAuthService & GoogleDriveService (API v3)
│   │   ├── export/           # ReportExportService (.xlsx, .csv, .pdf)
│   │   └── security/         # AppLockService (salted SHA-256)
│   └── ui/
│       ├── screens/          # HomeShell, Dashboard, Entry, Records, Expenses, P&L, Viewer, Backup, Trash, Settings, Lock, Loading, NoData, ComingSoon
│       └── widgets/          # Customizable responsive widgets + pure-Flutter charts/
├── test/                     # Unit tests (formula, P&L deductions, FY keys, pagination safety)
├── CHANGELOG.md              # Full version history & open issue tracker
├── GOOGLE_DRIVE_SETUP.md     # One-time Google Cloud Console OAuth 2.0 setup guide
└── pubspec.yaml
```

---

## Getting Started

### 1. Install Dependencies
```bash
cd embroidery_pro
flutter pub get
```

### 2. Run Tests & Analyzer
```bash
flutter test
flutter analyze --no-fatal-infos
```

### 3. Run the App

**macOS Desktop:**
```bash
flutter run -d macos \
  --dart-define=GOOGLE_DESKTOP_CLIENT_ID=YOUR_ID.apps.googleusercontent.com \
  --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=YOUR_SECRET
```

**Windows Desktop:**
```bash
flutter run -d windows \
  --dart-define=GOOGLE_DESKTOP_CLIENT_ID=YOUR_ID.apps.googleusercontent.com \
  --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=YOUR_SECRET
```

**Android / iOS:**
```bash
flutter run -d android
flutter run -d ios
```

*(Note: Core offline features — Production Entry, Records, Expenses, P&L, Viewer, Recycle Bin, and App Lock — work completely without Google Drive credentials. Pass `--dart-define` when connecting Google Drive.)*

---

## Documentation
- **[GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md)** — Google Cloud Console setup, `drive.file` scope, 4-platform OAuth Client IDs, and the **7-Day Token Expiry fix** (*Publish App → In production*).
- **[CHANGELOG.md](CHANGELOG.md)** — Full version history (`v1.0.1` → `v1.0.5`) and open issue tracker.
