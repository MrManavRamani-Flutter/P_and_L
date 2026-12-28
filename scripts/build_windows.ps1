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

Write-Host "`n[4/4] Building single Windows Setup (.exe)..." -ForegroundColor Yellow
$DistDir = Join-Path $RootDir "dist_releases"
New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

$IsccPath = $null
if (Get-Command ISCC.exe -ErrorAction SilentlyContinue) {
    $IsccPath = "ISCC.exe"
} elseif (Test-Path "C:\Program Files (x86)\Inno Setup 6\ISCC.exe") {
    $IsccPath = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
}

if ($IsccPath) {
    & $IsccPath (Join-Path $RootDir "scripts\windows_installer.iss")
    Write-Host "`n[DONE] Single Windows Setup EXE ready:" -ForegroundColor Green
    Write-Host "  $(Join-Path $DistDir 'OM_MAVTAR_Stock_Setup.exe')" -ForegroundColor White
} else {
    Write-Host "[INFO] Inno Setup 6 not found locally. Install from https://jrsoftware.org/isinfo.php for single Setup.exe." -ForegroundColor Yellow
    $ZipPath = Join-Path $DistDir "OM_MAVTAR_Stock_Windows.zip"
    if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
    Compress-Archive -Path "$BuildOut\*" -DestinationPath $ZipPath -CompressionLevel Optimal
    Write-Host "`n[DONE] Portable ZIP ready: $ZipPath" -ForegroundColor Green
}

