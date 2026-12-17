@echo off
setlocal
cd /d "%~dp0"
title Android Doctor
where powershell >nul 2>nul
if errorlevel 1 (
  echo.
  echo   Windows PowerShell was not found on this machine.
  echo   This tool needs the PowerShell that ships with Windows 10/11.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1"
if errorlevel 1 (
  echo.
  echo   The server stopped with an error. Read the message above.
  echo.
  pause
)
