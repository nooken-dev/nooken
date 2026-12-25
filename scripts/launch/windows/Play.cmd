@echo off
setlocal
cd /d "%~dp0..\..\.."
if not exist "%CD%\dist\Landside.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
start "Landside" /d "%CD%\dist" "%CD%\dist\Landside.exe"
