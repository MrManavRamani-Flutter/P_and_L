#!/usr/bin/env bash
set -euo pipefail

# OM MAVTAR Stock & P&L — Release Build CLI
# Builds clean distributable packages for Windows, macOS, Android, and iOS.
# Usage:
#   ./scripts/build_release.sh macos
#   ./scripts/build_release.sh android
#   ./scripts/build_release.sh windows
#   ./scripts/build_release.sh ios
#   ./scripts/build_release.sh all

PLATFORM="${1:-macos}"
OUT_DIR="dist_releases"
mkdir -p "$OUT_DIR"

build_macos() {
  echo "▶ Building macOS Release..."
  flutter build macos --release
  rm -rf "$OUT_DIR/OM_MAVTAR_Stock_macOS.app" "$OUT_DIR/OM_MAVTAR_Stock_macOS.zip"
  cp -R "build/macos/Build/Products/Release/embroidery_pro.app" "$OUT_DIR/OM_MAVTAR_Stock_macOS.app"
  (cd "$OUT_DIR" && zip -r -q "OM_MAVTAR_Stock_macOS.zip" "OM_MAVTAR_Stock_macOS.app")
  echo "✓ macOS ready: $OUT_DIR/OM_MAVTAR_Stock_macOS.zip"
}

build_android() {
  echo "▶ Building Android APK Release..."
  flutter build apk --release
  cp "build/app/outputs/flutter-apk/app-release.apk" "$OUT_DIR/OM_MAVTAR_Stock_Android.apk"
  echo "✓ Android APK ready: $OUT_DIR/OM_MAVTAR_Stock_Android.apk"
}

build_windows() {
  echo "▶ Building Windows Release (run on Windows PC)..."
  flutter build windows --release
  echo "✓ Windows build ready at: build/windows/x64/runner/Release/"
}

build_ios() {
  echo "▶ Building iOS Release (no-codesign archive for signing/TestFlight)..."
  flutter build ios --release --no-codesign
  echo "✓ iOS build ready at: build/ios/iphoneos/Runner.app"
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
    echo "ℹ Note: Run './scripts/build_release.sh windows' on a Windows machine or use GitHub Actions."
    ;;
  *)
    echo "Usage: $0 {macos|android|windows|ios|all}"
    exit 1
    ;;
esac

