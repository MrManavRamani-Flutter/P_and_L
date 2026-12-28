# Google Drive + Live SQLite Database Integration Guide

*(Single User • 4 Platforms: Windows, macOS, Android, iOS • NO Firebase / NO Supabase)*

## Architecture Overview: How Google Drive & Live DB Work Together Safely

You **never** put the live `.db` file directly inside a synced folder like Google Drive Desktop while the app is open (that causes SQLite lock corruption!).

Instead, this project uses a **2-Layer Safe Architecture**:

```text
[Live App on Device]
   │  (100% offline-first, fast, crash-safe)
   ▼
Local SQLite Live DB (WAL mode, stored in App Support Dir)
   │  PRAGMA wal_checkpoint(TRUNCATE) + VACUUM INTO (.tmp -> verify -> rename)
   ▼
Verified Snapshot (.db) + manifest.json (SHA-256 checksum)
   │  Google Drive API v3 (scope: drive.file)
   ▼
Google Drive Root: EmbroideryProductionBackups/
├── DeviceSync/
│   ├── WINDOWS_PC/      → never overwritten by mobile/mac!
│   ├── MACOS_PC/        → never overwritten by windows/mobile!
│   ├── ANDROID_MOBILE/  → never overwritten by pc!
│   └── IPHONE_IOS/      → never overwritten by pc!
├── Daily/YYYY/MM/       → daily full verified snapshot
├── Weekly/YYYY/         → non-destructive weekly archive DB
├── Monthly/YYYY/        → non-destructive monthly archive DB
├── Yearly/              → permanent yearly / FY archive DB
└── ConflictArchive/     → old version saved if same UUID edited on 2 devices
```

### Daily Automatic Flow
1. **All day (offline):** Add/edit production entries, expenses, and payments normally. Every record has a permanent `record_uuid`, `device_id`, `updated_at`, and `is_deleted` (soft delete).
2. **8:00 PM / App Close / Manual Button:** `AutoBackupScheduler` creates a safe `VACUUM INTO` snapshot, verifies `PRAGMA integrity_check` + SHA-256, and uploads to both:
   - `Daily/YYYY/MM/`
   - `DeviceSync/<THIS_DEVICE>/`
3. **If internet is offline:** Backup is saved in `PendingUpload/` and automatically retried when internet returns.
4. **Next day / App open:** `AutoBackupScheduler.runStartupCatchUp()` downloads the other devices' latest `.db` from `DeviceSync/`, creates a `pre_merge` safety copy, and runs **idempotent UUID + `updated_at` merge**.
5. **Result:** All 4 devices show the **exact same data & P&L totals** with **zero overwrites and zero duplicates**.

---

## Step-by-Step Google Cloud Console Setup (One-Time, Free)

1. **Create a Dedicated Normal `@gmail.com` Account** (e.g., `myfactory.backup@gmail.com`).
   - Turn ON **2-Step Verification (2FA)** and add a recovery phone number.
2. Open [Google Cloud Console](https://console.cloud.google.com/) and create a new project (e.g., `EmbroideryProBackup`).
3. Go to **APIs & Services → Library** → search **Google Drive API** → click **Enable**.
4. Go to **APIs & Services → OAuth consent screen**:
   - Choose **External** (for normal `@gmail.com`).
   - Add scope: `https://www.googleapis.com/auth/drive.file`
   - **CRITICAL (7-Day Token Expiry Fix):** Once tested, click **Publish App** to move status from *Testing* to *In Production*. Otherwise Google expires refresh tokens every **7 days**!
5. Go to **APIs & Services → Credentials → Create Credentials → OAuth client ID** and create Client IDs for your 4 platforms in the **same project**:
   - **Desktop app** (covers both **Windows** & **macOS**) → Copy Client ID & Client Secret, pass via `--dart-define`.
   - **Android** → Enter Android package name + debug/release SHA-1 fingerprint.
   - **iOS** → Enter iOS Bundle ID (`com.yourcompany.embroideryPro`) and add the reversed client ID URL scheme into `ios/Runner/Info.plist` after running `flutter create`.

## Security Checklist
- Never commit `credentials.json`, client secrets, or `.db` backups to Git (already blocked by `.gitignore`).
- Desktop refresh tokens are stored in **Windows Credential Manager / macOS Keychain** via `flutter_secure_storage`.
- Keep the Google Drive folder **private** (do not share publicly).
- Follow **3-2-1 backup habit**: Live local DB + periodic copy to external USB/D: drive + Google Drive.

