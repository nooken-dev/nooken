@echo off
setlocal
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%~dp0Sandbox.ps1" %*
exit /b %errorlevel%
