@echo off
setlocal
cd /d "%~dp0..\..\.."
if not exist "%CD%\dist\Nooken.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
start "Nooked" /d "%CD%\dist" "%CD%\dist\Nooken.exe"
