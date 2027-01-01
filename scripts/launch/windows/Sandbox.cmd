@echo off
setlocal
cd /d "%~dp0..\..\.."
if not defined GAMEOS_GODOT set "GAMEOS_GODOT=%LOCALAPPDATA%\GameOSTools\Godot_v4.8-stable_win64.exe"
if not exist "game\bin\gameos_bridge.dll" (
  call "%~dp0Setup.cmd" --dev
  if errorlevel 1 exit /b 1
)
start "Nooken - White Sandbox" "%GAMEOS_GODOT%" --path game -- --white-sandbox
