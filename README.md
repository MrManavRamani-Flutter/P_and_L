# Embroidery Production Pro (Flutter)

Offline-first **Embroidery Production, Profit & Loss (P&L), 4-Tier Safe Backup & Merge, and Google Drive Two-Way Sync** app.

## Allowed Platforms ONLY
- **Windows Desktop**
- **macOS Desktop**
- **Android Mobile**
- **iOS (iPhone)**

*(NO Web and NO Linux platforms are added or supported.)*

## How to Generate Native Runners & Run

Because Flutter SDK was not found in the workspace shell, generate the **4 allowed native folders only** once Flutter is installed:

```bash
cd embroidery_pro
flutter create --platforms=windows,ios,android,macos .
flutter pub get
```

Verify only those 4 platforms exist (`windows/`, `macos/`, `android/`, `ios/` — **no `web/`**, **no `linux/`**).

### Run Commands (Pass Google Desktop OAuth Credentials Safely)

**Windows / macOS:**
```bash
flutter run -d macos \
  --dart-define=GOOGLE_DESKTOP_CLIENT_ID=YOUR_ID.apps.googleusercontent.com \
  --dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=YOUR_SECRET
```
*(Replace `-d macos` with `-d windows` on Windows PC.)*

**Android / iOS:**
```bash
flutter run -d android
flutter run -d ios
```

See [GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md) for step-by-step Google Cloud Console setup & how Google Drive combines with the live SQLite database.

## Folder Structure
- `lib/core/` — Config, theme, integer-paise math (`money_utils.dart`), FY/CY dates, SHA-256 hash utils
- `lib/data/` — SQLite WAL database (`app_database.dart`), 10-table schema, models, repositories
- `lib/services/drive/` — Platform-aware OAuth 2.0 + Google Drive API v3 service
- `lib/services/backup/` — Safe snapshot (`VACUUM INTO`), idempotent UUID merge engine, 8-step safe restore, daily scheduler + app-close hook
- `lib/ui/` — Responsive Desktop (`NavigationRail`) / Mobile (`NavigationBar`) screens

