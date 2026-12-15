@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0dist\GameOS.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
set ELECTRON_RUN_AS_NODE=
start "Puffin Bay - Desktop screens" /d "%~dp0dist" "%~dp0dist\GameOS.exe" --rendering-driver d3d12 -- --desktop-lab
