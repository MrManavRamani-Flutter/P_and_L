# OM MAVTAR Stock & P&L — Windows Release Build CLI
# Run on a Windows PC with Flutter + Visual Studio C++ Desktop Build Tools installed.
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\scripts\build_windows.ps1

$ErrorActionPreference = "Stop"

Write-Host "===============================================" -ForegroundColor Cyan
Write-Host "  OM MAVTAR Stock & P&L — Windows Build CLI" -ForegroundColor Cyan
Write-Host "===============================================" -ForegroundColor Cyan

# 1. Verify Flutter is available
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] Flutter SDK not found in PATH." -ForegroundColor Red
    Write-Host "Install Flutter for Windows: https://docs.flutter.dev/get-started/install/windows"
    exit 1
}

$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

Write-Host "`n[1/4] Fetching packages..." -ForegroundColor Yellow
flutter pub get

Write-Host "`n[2/4] Running analyzer & unit tests..." -ForegroundColor Yellow
flutter analyze --no-fatal-infos
flutter test

Write-Host "`n[3/4] Building Windows Release executable..." -ForegroundColor Yellow
flutter build windows --release

$BuildOut = Join-Path $RootDir "build\windows\x64\runner\Release"
if (-not (Test-Path $BuildOut)) {
    Write-Host "[ERROR] Build output folder not found at $BuildOut" -ForegroundColor Red
    exit 1
}

Write-Host "`n[4/4] Packaging ready-to-share ZIP..." -ForegroundColor Yellow
$DistDir = Join-Path $RootDir "dist_releases"
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

$ZipPath = Join-Path $DistDir "OM_MAVTAR_Stock_Windows.zip"
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}
Compress-Archive -Path "$BuildOut\*" -DestinationPath $ZipPath -CompressionLevel Optimal

Write-Host "`n[DONE] Windows package ready:" -ForegroundColor Green
Write-Host "  $ZipPath" -ForegroundColor White
Write-Host "`nShare this ZIP (or upload to GitHub Releases). Users just extract & run embroidery_pro.exe!" -ForegroundColor Gray

