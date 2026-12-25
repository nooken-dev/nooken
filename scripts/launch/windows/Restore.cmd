@echo off
setlocal DisableDelayedExpansion
set "helper=%~dp0LandsideBackup.exe"
if not exist "%helper%" set "helper=%~dp0..\..\..\dist\LandsideBackup.exe"
if not exist "%helper%" (
  echo Landside's backup tool is missing. Run scripts/launch/windows/Setup.cmd first.
  pause
  exit /b 1
)
"%helper%" restore
exit /b %errorlevel%
