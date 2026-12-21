@echo off
setlocal
cd /d "%~dp0..\..\.."
node scripts\build-native.mjs %*
if errorlevel 1 (
  echo GameOS setup stopped. See the error above.
  exit /b 1
)

