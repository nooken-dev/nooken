@echo off
setlocal
if /i "%~1"=="--setup" (
  node.exe "%~dp0unreal\Tools\SetupWayland.mjs" --native
  if errorlevel 1 exit /b 1
  exit /b 0
)
wsl.exe --distribution PuffinBay --user puffin --cd ~ --exec /bin/bash .cache/puffin/unreal/source/unreal/RunLinux.sh %*
exit /b %errorlevel%
