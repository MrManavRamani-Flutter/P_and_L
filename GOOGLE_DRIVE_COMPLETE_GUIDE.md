# OM MAVTAR Stock & P&L — Complete Google Drive Backup Setup Guide

Yeh guide **Step-by-Step** batati hai ki naya Gmail account banane se lekar **4 platforms (Windows, macOS, Android, iOS)** ke OAuth setup, project code updates, GitHub Secrets, aur **2-hour Smart Auto-Backup** tak sab kuch kaise configure kiya gaya hai.

> **Security Rule (Bahut Important):**
> `Client Secret` aur downloaded `client_secret_*.json` files ko **kabhi bhi** GitHub repo, public chat, ya is doc mein paste/commit mat karna.

---

## Overview — Humne Kya Setup Kiya?

| Item | Value |
|---|---|
| **App Name** | OM MAVTAR Stock & P&L (`v1.3.1+11`) |
| **Supported Platforms** | Windows, macOS, Android, iOS (4 platforms only) |
| **Dedicated Gmail** | `ommavtar.backup@gmail.com` |
| **Google Cloud Project** | `OM-MAVTAR-Backup` (Project ID: `om-mavtar-backup`, Project #: `1090999806977`) |
| **Enabled API** | Google Drive API (`drive.googleapis.com`) |
| **OAuth Scope** | `https://www.googleapis.com/auth/drive.file` *(non-sensitive — sirf app ki banayi backup files access hoti hain)* |
| **Cloud Backend** | Google Drive ONLY (no Firebase, no Supabase) |

---

## Phase 1: Dedicated Gmail Account Banana

1. **accounts.google.com/signup** par jakar business backup ke liye ek alag Gmail account banaya:
   - Email: `ommavtar.backup@gmail.com`
2. **Account Security Settings** mein jaakar:
   - **Recovery Email** add aur verify kiya.
   - **Recovery Phone** add kiya.
   - **2-Step Verification (2FA)** enable karne ki instruction follow ki.
3. *Kyun alag Gmail?* Taaki backup account kisi personal email se mix na ho aur zaroorat padne par multiple office devices mein safely manage ho sake.

---

## Phase 2: Google Cloud Project Banana

1. **https://console.cloud.google.com** open karke `ommavtar.backup@gmail.com` se login kiya.
2. Top bar mein **Select a project → New Project** par click kiya.
3. Details bhare:
   - **Project name:** `OM-MAVTAR-Backup`
   - **Project ID:** `om-mavtar-backup`
   - **Project number:** `1090999806977`
4. **Create** par click karke project select kiya.

---

## Phase 3: Google Drive API Enable Karna

1. Left menu → **APIs & Services → Library** open kiya.
2. Search kiya: **`Google Drive API`** (`drive.googleapis.com`).
3. **Enable** button par click kiya.
4. Notification bell mein confirm hua: `Enable service: drive.googleapis.com (OM-MAVTAR-Backup)` ✅

---

## Phase 4: Google Auth Platform (OAuth Consent Screen)

1. Left menu → **Google Auth Platform** open kiya (agar pehli baar hai to **Get Started**).
2. **App Information (Branding):**
   - App name: `OM MAVTAR Stock & P&L`
   - User support email: `ommavtar.backup@gmail.com`
   - Developer contact email: `ommavtar.backup@gmail.com`
3. **Audience:**
   - User Type: **External**
   - **Test Users:** `ommavtar.backup@gmail.com` add kiya *(aur jin Gmail IDs se test karna ho unko bhi add kar sakte hain)*.
4. **Data Access (Scopes):**
   - Sirf ek safe non-sensitive scope add kiya:
     ```text
     https://www.googleapis.com/auth/drive.file
     ```
   - Iska matlab app user ke Drive ki doosri files nahi dekh sakti — sirf apna backup folder/files manage karti hai.
5. **Important Tip (7-Day Token Expiry Fix):**
   - Testing mode mein refresh token 7 din mein expire ho jata hai.
   - Permanent login rakhne ke liye: **Branding** page poora karke **Audience → Publish App** kar dein.

---

## Phase 5: 3 OAuth 2.0 Client IDs Banana (All 4 Platforms)

**Google Auth Platform → Clients → + Create client** se 3 clients banaye gaye:

### 1. Desktop App (Windows + macOS dono ke liye)
- **Application type:** `Desktop app`
- **Name:** `OM-MAVTAR-Desktop`
- **Client ID:** `1090999806977-b95ob8gfh3q5f340d1sj4vdh57tbvst6.apps.googleusercontent.com`
- **Client Secret:** *Popup se Download JSON karke securely `/Users/manavramani/Desktop/P_and_L/main_doc/` folder mein save kiya (Git repo ke bahar — kabhi Git/doc mein paste mat karein).*
- Local JSON filename:
  `client_secret_1090999806977-b95ob8gfh3q5f340d1sj4vdh57tbvst6.apps.googleusercontent.com.json`

### 2. Android App
- **Application type:** `Android`
- **Name:** `OM-MAVTAR-Android`
- **Package name:** `com.example.embroidery_pro`
- **SHA-1 certificate fingerprint (Debug):**
  ```text
  78:3E:B8:27:08:04:12:16:18:E2:BE:47:49:C1:27:48:60:12:95:B6
  ```
- *Dobara SHA-1 nikaalne ki command (macOS with Android Studio):*
  ```bash
  "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool" \
    -list -v -keystore ~/.android/debug.keystore \
    -alias androiddebugkey -storepass android -keypass android
  ```
- *(Note: Play Store / release keystore banate waqt uska release SHA-1 bhi ek aur Android client ya usi console section mein add karna hoga.)*

### 3. iOS App
- **Application type:** `iOS`
- **Name:** `OM-MAVTAR-iOS`
- **Bundle ID:** `com.example.embroideryPro`
- **Client ID:** `1090999806977-92f29l6gvrd1i1mam1cgni3dlgeptn3d.apps.googleusercontent.com`
- **Reversed URL Scheme:** `com.googleusercontent.apps.1090999806977-92f29l6gvrd1i1mam1cgni3dlgeptn3d`

> **Screen Verification (Clients Table):**
> `OM-MAVTAR-iOS` (`iOS`), `OM-MAVTAR-Android` (`Android`), aur `OM-MAVTAR-Desktop` (`Desktop`) — teeno green/enabled status ke saath `OM-MAVTAR-Backup` project mein dikhne chahiye.

---

## Phase 6: Project Code & Config Updates (Repo Mein Kya Change Kiya)

1. **`ios/Runner/Info.plist`** (commit `c6a4f2c`)
   - `GIDClientID` add kiya (`OM-MAVTAR-iOS` client ID).
   - `CFBundleURLSchemes` mein reversed client ID add kiya taaki Google Sign-In redirect wapas app mein aaye.
2. **`macos/Runner/Release.entitlements` & `macos/Runner/DebugProfile.entitlements`** (commit `c6a4f2c`)
   - `com.apple.security.network.client` (`true`) — Drive API calls ke liye.
   - `com.apple.security.network.server` (`true`) — Desktop OAuth loopback redirect (`http://127.0.0.1:...`) ke liye.
3. **`.github/workflows/build_releases.yml`** (commit `c6a4f2c`)
   - Windows & macOS release builds mein `--dart-define` inject kiya:
     - `--dart-define=GOOGLE_DESKTOP_CLIENT_ID=${{ secrets.GOOGLE_DESKTOP_CLIENT_ID }}`
     - `--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=${{ secrets.GOOGLE_DESKTOP_CLIENT_SECRET }}`
4. **`lib/services/backup/auto_backup_scheduler.dart`**
   - Har **2 ghante (2 hours)** mein smart auto-backup check (jab app open ho).
   - **Change-Detection Fingerprint:** Agar pichle backup ke baad koi data change nahi hua hai to **duplicate backup SKIP** hota hai.
   - **Remote Update Detection:** Agar kisi doosre device ne Drive par naya backup upload kiya hai to `remoteUpdateNotifier` banner show hota hai taaki data mismatch na ho.
5. **`lib/ui/screens/backup_sync_screen.dart`**
   - `2h Smart Auto-Backup ON` status badge.
   - Remote update notification banner (doosre device ka naya backup detect hone par).
   - `Simple 3-Step Flow` card + `Backup Now (If Changed)` button.
6. **`lib/services/import/excel_workbook_import_service.dart` & `lib/ui/screens/settings_screen.dart`**
   - Excel import ke dauran **Real-Time Progress Dialog** (`0% → 100%`, stage/sheet name, `Done / Total`, `Remaining` rows) aur smooth UI repainting.

---

## Phase 7: GitHub Actions Secrets Setup (CI Builds Ke Liye)

GitHub repo **`MrManavRamani-Flutter/P_and_L` → Settings → Secrets and variables → Actions → New repository secret** mein yeh 2 secrets add karein:

1. **`GOOGLE_DESKTOP_CLIENT_ID`**
   - Downloaded Desktop JSON file se `"client_id"` copy karke paste karein.
2. **`GOOGLE_DESKTOP_CLIENT_SECRET`**
   - Downloaded Desktop JSON file se `"client_secret"` copy karke paste karein.

Iske baad GitHub Actions Windows (`OM_MAVTAR_Stock_Setup.exe`) aur macOS builds automatically Google Drive login ke saath ready honge!

---

## Phase 8: Local macOS Build Command (Secrets Print Kiye Bina)

Local Mac par Desktop app build karte waqt keys JSON file se direct inject hoti hain (Git repo mein save nahi hoti):

```bash
python3 - <<'EOF'
import json, subprocess

path = "/Users/manavramani/Desktop/P_and_L/main_doc/client_secret_1090999806977-b95ob8gfh3q5f340d1sj4vdh57tbvst6.apps.googleusercontent.com.json"
data = json.load(open(path))["installed"]
cmd = [
    "/Users/manavramani/flutter/bin/flutter",
    "build", "macos", "--release",
    f"--dart-define=GOOGLE_DESKTOP_CLIENT_ID={data['client_id']}",
    f"--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET={data['client_secret']}",
]
subprocess.run(cmd, check=True)
EOF
```

---

## Phase 9: Daily Use — Multi-Device Safe Backup Flow

1. **Settings → Backup** mein jaakar `ommavtar.backup@gmail.com` se **Connect Google Drive** karein.
2. Jab app open rahegi, har **2 ghante** mein auto-backup chalega:
   - **Data badla hai?** → Naya backup Drive par upload hoga.
   - **Koi change nahi hai?** → Duplicate backup **SKIP** ho jayega.
3. **Doosre device se kaam karte waqt:**
   - App Drive par latest backup check karegi.
   - Agar naya backup milta hai, to upar **Remote Update Banner** dikhega — pehle sync/restore karke kaam continue karein taaki dono devices ka data mismatch na ho.
4. **Uninstall Safety:**
   - Local rolling backups `~/Documents/OM_MAVTAR_Backups/` mein safe rehte hain — app uninstall/reinstall karne par bhi delete nahi hote.

---

## Captured Setup Checkpoints (Reference Summary)

Aapke setup session ke dauran confirm kiye gaye key screens:

| Step | Screen / State | Status |
|---|---|---|
| 1 | Google Cloud Console → `Create OAuth client ID` (Application type dropdown) | ✅ |
| 2 | `Desktop app` → Name: `OM-MAVTAR-Desktop` | ✅ |
| 3 | `OAuth client created` (`OM-MAVTAR-Desktop`) → Downloaded JSON safely | ✅ |
| 4 | `Android` → Package `com.example.embroidery_pro` + Debug SHA-1 | ✅ |
| 5 | `OAuth client created` (`OM-MAVTAR-Android`) → Downloaded JSON safely | ✅ |
| 6 | `iOS` → Name: `OM-MAVTAR-iOS` + Bundle ID `com.example.embroideryPro` | ✅ |
| 7 | `OAuth client created` (`OM-MAVTAR-iOS`) → `GIDClientID` + URL scheme added to `Info.plist` | ✅ |
| 8 | `Clients` table showing all 3 clients (`OM-MAVTAR-iOS`, `OM-MAVTAR-Android`, `OM-MAVTAR-Desktop`) | ✅ |
| 9 | Notifications bell confirming `Enable service: drive.googleapis.com` & `Create Project: OM-MAVTAR-Backup` | ✅ |

---

## Saved Credential Files (`main_doc/` — Outside Git Repo)

Aapki saari downloaded Google backup aur OAuth files safely **`/Users/manavramani/Desktop/P_and_L/main_doc/`** folder mein stored hain (yeh folder Git repo `embroidery_pro/` ke bahar hai, isliye GitHub par push nahi hoga):

| # | File Name | Purpose |
|---|---|---|
| 1 | `Backup-codes-ommavtar.backup.txt` | `ommavtar.backup@gmail.com` 2FA Backup Recovery Codes *(Ultra Secret — safe offline backup rakhein)* |
| 2 | `client_secret_1090999806977-b95ob8gfh3q5f340d1sj4vdh57tbvst6.apps.googleusercontent.com.json` | **Desktop OAuth JSON** (`OM-MAVTAR-Desktop` — Windows & macOS builds ke liye) |
| 3 | `client_secret_1090999806977-h73ain6fudsog829el6ih6a17ir9mv36.apps.googleusercontent.com.json` | **Android OAuth JSON** (`OM-MAVTAR-Android` — `com.example.embroidery_pro`) |
| 4 | `client_1090999806977-92f29l6gvrd1i1mam1cgni3dlgeptn3d.apps.googleusercontent.com.plist` | **iOS OAuth Plist** (`OM-MAVTAR-iOS` — `com.example.embroideryPro`) |
| 5 | `GOOGLE_DRIVE_COMPLETE_GUIDE.md` | Yeh complete step-by-step setup guide |

> **Reminder:** In 4 credential files ko **kabhi bhi** `embroidery_pro/` Git folder ke andar move ya commit mat karna.


