#!/usr/bin/env bash
set -euo pipefail

# OM MAVTAR Stock & P&L — Release Build CLI (All 4 Platforms)
# Auto-injects Google Drive Desktop OAuth keys from env vars or ../main_doc/client_secret_*.json
# (NEVER prints or commits secrets).
# Usage:
#   ./scripts/build_release.sh macos
#   ./scripts/build_release.sh android
#   ./scripts/build_release.sh windows
#   ./scripts/build_release.sh ios
#   ./scripts/build_release.sh all

PLATFORM="${1:-macos}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

OUT_DIR="dist_releases"
mkdir -p "$OUT_DIR"

DART_DEFINES=()

load_desktop_oauth_defines() {
  local cid="${GOOGLE_DESKTOP_CLIENT_ID:-}"
  local csec="${GOOGLE_DESKTOP_CLIENT_SECRET:-}"

  if [[ -z "$cid" || -z "$csec" ]]; then
    local json_file=""
    for dir in "$ROOT_DIR/../main_doc" "$HOME/Downloads"; do
      if [[ -d "$dir" ]]; then
        for candidate in "$dir"/client_secret_*.json; do
          [[ -f "$candidate" ]] || continue
          if python3 -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if 'installed' in d else 1)" "$candidate" 2>/dev/null; then
            json_file="$candidate"
            break 2
          fi
        done
      fi
    done

    if [[ -n "$json_file" ]]; then
      cid="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['installed']['client_id'])" "$json_file")"
      csec="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['installed']['client_secret'])" "$json_file")"
      echo "✓ Desktop OAuth keys loaded from $(basename "$json_file")"
    else
      echo "⚠ Warning: Desktop OAuth keys not found (env or ../main_doc). Google Drive login will be disabled in this build."
      return 0
    fi
  else
    echo "✓ Desktop OAuth keys loaded from environment variables"
  fi

  DART_DEFINES=(
    "--dart-define=GOOGLE_DESKTOP_CLIENT_ID=$cid"
    "--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=$csec"
  )
}

build_macos() {
  echo "▶ Building macOS Release..."
  load_desktop_oauth_defines
  if [[ ${#DART_DEFINES[@]} -gt 0 ]]; then
    flutter build macos --release "${DART_DEFINES[@]}"
  else
    flutter build macos --release
  fi
  rm -rf "$OUT_DIR/OM_MAVTAR_Stock_macOS.app" "$OUT_DIR/OM_MAVTAR_Stock_macOS.zip"
  cp -R "build/macos/Build/Products/Release/embroidery_pro.app" "$OUT_DIR/OM_MAVTAR_Stock_macOS.app"
  (cd "$OUT_DIR" && zip -r -q "OM_MAVTAR_Stock_macOS.zip" "OM_MAVTAR_Stock_macOS.app")
  echo "✓ macOS ready: $OUT_DIR/OM_MAVTAR_Stock_macOS.zip"
}

build_android() {
  echo "▶ Building Android APK Release..."
  if [[ -f "$HOME/.android/debug.keystore" ]]; then
    echo "✓ Using local Android debug keystore (ensure its SHA-1 matches Google Cloud Console)"
  fi
  flutter build apk --release
  cp "build/app/outputs/flutter-apk/app-release.apk" "$OUT_DIR/OM_MAVTAR_Stock_Android.apk"
  echo "✓ Android APK ready: $OUT_DIR/OM_MAVTAR_Stock_Android.apk"
}

build_windows() {
  echo "▶ Building Windows Release (run on Windows PC)..."
  load_desktop_oauth_defines
  if [[ ${#DART_DEFINES[@]} -gt 0 ]]; then
    flutter build windows --release "${DART_DEFINES[@]}"
  else
    flutter build windows --release
  fi
  echo "✓ Windows build ready at: build/windows/x64/runner/Release/"
}

build_ios() {
  echo "▶ Building iOS Release (no-codesign archive for signing/TestFlight)..."
  flutter build ios --release --no-codesign
  rm -f "$OUT_DIR/OM_MAVTAR_Stock_iOS_unsigned.zip"
  (cd "build/ios/iphoneos" && zip -r -q "$ROOT_DIR/$OUT_DIR/OM_MAVTAR_Stock_iOS_unsigned.zip" "Runner.app")
  echo "✓ iOS archive ready: $OUT_DIR/OM_MAVTAR_Stock_iOS_unsigned.zip"
}

case "$PLATFORM" in
  macos)   build_macos ;;
  android) build_android ;;
  windows) build_windows ;;
  ios)     build_ios ;;
  all)
    build_macos
    build_android
    build_ios
    echo "ℹ Note: Run './scripts/build_windows.ps1' on a Windows PC or use GitHub Actions for OM_MAVTAR_Stock_Setup.exe."
    ;;
  *)
    echo "Usage: $0 {macos|android|windows|ios|all}"
    exit 1
    ;;
esac
