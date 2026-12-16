@echo off
setlocal
rem All project work, including Cargo and Godot import, happens on Linux ext4.
set "MERIDIAN_COMMAND=-d PuffinBay -u puffin --cd /home/puffin/code/GameOS/experiments/meridian --exec /bin/bash run.sh"
if /i "%~1"=="--prepare" goto prepare
if /i "%~1"=="--fps" set "MERIDIAN_COMMAND=%MERIDIAN_COMMAND% --print-fps"
powershell.exe -NoLogo -NoProfile -WindowStyle Hidden -Command "$log = Join-Path $env:TEMP ('Meridian-' + [DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff')); $p = Start-Process -WindowStyle Hidden -FilePath wsl.exe -ArgumentList $env:MERIDIAN_COMMAND -RedirectStandardOutput ($log+'.out') -RedirectStandardError ($log+'.err') -PassThru -Wait; if ($p.ExitCode -ne 0) { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show(('Check whether Meridian is open already. Launch details are in ' + $log + '.err and .out.'), 'Meridian'); exit 1 }"
exit /b %errorlevel%
:prepare
wsl.exe %MERIDIAN_COMMAND% --prepare
exit /b %errorlevel%
