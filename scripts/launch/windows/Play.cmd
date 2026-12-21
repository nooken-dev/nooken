@echo off
setlocal
cd /d "%~dp0..\..\.."
if not exist "%CD%\dist\GameOS.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
start "Puffin Bay" /d "%CD%\dist" "%CD%\dist\GameOS.exe"
