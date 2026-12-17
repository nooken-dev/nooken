@echo off
setlocal
pushd "%~dp0" || exit /b 1
powershell.exe -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File ".\unreal\Run.ps1" %*
set "result=%errorlevel%"
popd
exit /b %result%
