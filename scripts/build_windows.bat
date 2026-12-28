@echo off
title OM MAVTAR Stock & P&L - Windows Release Builder
echo Starting Windows Release Build CLI...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_windows.ps1"
if %ERRORLEVEL% NEQ 0 (
  echo.
  echo Build failed with exit code %ERRORLEVEL%.
  pause
  exit /b %ERRORLEVEL%
)
echo.
pause

