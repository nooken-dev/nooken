@echo off
setlocal EnableDelayedExpansion
if not defined NOOKEN_WSL_DISTRIBUTION set "NOOKEN_WSL_DISTRIBUTION=Nooken"
if not defined NOOKEN_WSL_PROJECT set "NOOKEN_WSL_PROJECT=~/src/nooken-hub/nooken"
set "WSL_UTF8=1"
rem WSL can treat quotes around a space-free distribution name literally.
set "distribution=!NOOKEN_WSL_DISTRIBUTION!"
if not "!distribution: =!"=="!distribution!" set distribution="!distribution!"
wsl.exe --distribution !distribution! --cd "!NOOKEN_WSL_PROJECT!" --exec /bin/bash scripts/launch/linux.sh --white-sandbox %*
exit /b %errorlevel%
