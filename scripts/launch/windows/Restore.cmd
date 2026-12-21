@echo off
setlocal DisableDelayedExpansion
set "helper=%~dp0PuffinBayBackup.exe"
if not exist "%helper%" set "helper=%~dp0..\..\..\dist\PuffinBayBackup.exe"
if not exist "%helper%" (
  echo Puffin Bay's backup tool is missing. Run scripts/launch/windows/Setup.cmd first.
  pause
  exit /b 1
)
"%helper%" restore
exit /b %errorlevel%
