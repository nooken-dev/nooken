@echo off
setlocal
wsl.exe --distribution PuffinBay --cd /home/puffin/code/GameOS --exec /bin/bash scripts/launch/linux.sh --high-refresh %*
exit /b %errorlevel%
