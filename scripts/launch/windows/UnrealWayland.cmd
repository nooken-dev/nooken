@echo off
setlocal
if /i "%~1"=="--setup" (
  node.exe "%~dp0..\..\..\experiments\unreal\Tools\SetupWayland.mjs" --native
  if errorlevel 1 exit /b 1
  exit /b 0
)
if /i "%~1"=="--test-window" (
  powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0..\..\..\experiments\unreal\Tools\TestWaylandWindow.ps1"
  if errorlevel 1 exit /b 1
  exit /b 0
)
wsl.exe --distribution PuffinBay --user puffin --cd ~ --exec /bin/bash .cache/puffin/unreal/source/experiments/unreal/RunLinux.sh %*
exit /b %errorlevel%
