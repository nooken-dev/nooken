@echo off
setlocal
if not defined NOOKEN_WSL_DISTRIBUTION set "NOOKEN_WSL_DISTRIBUTION=Nooked"
if not defined NOOKEN_WSL_PROJECT set "NOOKEN_WSL_PROJECT=~/nooken"
wsl.exe --distribution "%NOOKEN_WSL_DISTRIBUTION%" --cd "%NOOKEN_WSL_PROJECT%" --exec /bin/bash scripts/launch/linux.sh %*
if errorlevel 1 (
  echo Linux launch stopped. See docs\Linux.md for setup and diagnostics.
  exit /b 1
)
