@echo off
title PCInsight
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0PCInsight.ps1"
if errorlevel 1 (
  echo.
  echo PCInsight did not start correctly. Read the message above.
  pause
)
