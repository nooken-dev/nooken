@echo off
setlocal
wsl.exe --distribution PuffinBay --cd /home/puffin/code/GameOS --exec /bin/bash linux/run.sh --high-refresh %*
exit /b %errorlevel%
