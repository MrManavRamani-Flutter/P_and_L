# OM MAVTAR Stock & P&L — Windows Release Build CLI
# Run on a Windows PC with Flutter + Visual Studio C++ Desktop Build Tools installed.
# Auto-injects Google Drive Desktop OAuth keys from env vars or ..\main_doc\client_secret_*.json
# (NEVER prints or commits secrets).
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

# Resolve Desktop Google OAuth keys (env first, then ..\main_doc\client_secret_*.json)
$ClientId = $env:GOOGLE_DESKTOP_CLIENT_ID
$ClientSecret = $env:GOOGLE_DESKTOP_CLIENT_SECRET
$DartDefines = @()

if (-not $ClientId -or -not $ClientSecret) {
    $MainDocDir = Join-Path (Split-Path -Parent $RootDir) "main_doc"
    if (Test-Path $MainDocDir) {
        $Candidates = Get-ChildItem -Path $MainDocDir -Filter "client_secret_*.json" -ErrorAction SilentlyContinue
        foreach ($File in $Candidates) {
            try {
                $Json = Get-Content -Path $File.FullName -Raw | ConvertFrom-Json
                if ($null -ne $Json.installed) {
                    $ClientId = $Json.installed.client_id
                    $ClientSecret = $Json.installed.client_secret
                    Write-Host "[OK] Desktop OAuth keys loaded from $($File.Name)" -ForegroundColor Green
                    break
                }
            } catch {
                # Skip invalid JSON files
            }
        }
    }
} else {
    Write-Host "[OK] Desktop OAuth keys loaded from environment variables" -ForegroundColor Green
}

if ($ClientId -and $ClientSecret) {
    $DartDefines = @(
        "--dart-define=GOOGLE_DESKTOP_CLIENT_ID=$ClientId",
        "--dart-define=GOOGLE_DESKTOP_CLIENT_SECRET=$ClientSecret"
    )
} else {
    Write-Host "[WARN] Desktop OAuth keys not found (env or ..\main_doc). Google Drive login will be disabled in this build." -ForegroundColor Yellow
}

Write-Host "`n[1/4] Fetching packages..." -ForegroundColor Yellow
flutter pub get

Write-Host "`n[2/4] Running analyzer & unit tests..." -ForegroundColor Yellow
flutter analyze --no-fatal-infos
flutter test

Write-Host "`n[3/4] Building Windows Release executable..." -ForegroundColor Yellow
if ($DartDefines.Count -gt 0) {
    flutter build windows --release @DartDefines
} else {
    flutter build windows --release
}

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
