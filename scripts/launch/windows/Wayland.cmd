@echo off
setlocal
wsl.exe --distribution PuffinBay --cd /home/puffin/code/GameOS --exec /bin/bash scripts/launch/linux.sh %*
if errorlevel 1 (
  echo Linux launch stopped. See docs\Linux.md for setup and diagnostics.
  exit /b 1
)
