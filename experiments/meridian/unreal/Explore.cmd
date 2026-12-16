@echo off
setlocal
pushd "%~dp0" || exit /b 1
powershell.exe -NoLogo -File ".\Run.ps1" %*
set "result=%errorlevel%"
popd
if not "%result%"=="0" pause
exit /b %result%
