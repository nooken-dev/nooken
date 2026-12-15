@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0dist\GameOS.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
start "Puffin Bay" /d "%~dp0dist" "%~dp0dist\GameOS.exe"

