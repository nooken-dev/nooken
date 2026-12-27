@echo off
setlocal DisableDelayedExpansion
set "helper=%~dp0NookenBackup.exe"
if not exist "%helper%" set "helper=%~dp0..\..\..\dist\NookenBackup.exe"
if not exist "%helper%" (
  echo Nooked's backup tool is missing. Run scripts/launch/windows/Setup.cmd first.
  pause
  exit /b 1
)
"%helper%" restore
exit /b %errorlevel%
