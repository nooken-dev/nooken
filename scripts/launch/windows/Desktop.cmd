@echo off
setlocal
cd /d "%~dp0..\..\.."
if not exist "%CD%\dist\Landside.exe" (
  call "%~dp0Setup.cmd"
  if errorlevel 1 exit /b 1
)
set ELECTRON_RUN_AS_NODE=
start "Landside - Desktop screens" /d "%CD%\dist" "%CD%\dist\Landside.exe" --rendering-driver d3d12 -- --desktop-lab
