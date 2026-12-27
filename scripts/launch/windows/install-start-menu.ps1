# Per-user Windows shortcut for the Linux player.
[CmdletBinding()]
param(
    [ValidatePattern('^[\w.-]+$')][string]$Distribution = 'Nooken',
    [ValidatePattern('^[a-z_][a-z0-9_-]*$')][string]$LinuxUser,
    [ValidatePattern('^(~|/)[^"\r\n]+$')][string]$Project = '~/nooken'
)
$ErrorActionPreference = 'Stop'
$programs = [Environment]::GetFolderPath('Programs')
$link = Join-Path $programs 'Nooken.lnk'
$local = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Nooken\Linux'
$launcher = Join-Path $env:ProgramFiles 'WSL\wslg.exe'
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
    $launcher = (Get-Command wsl.exe).Source
}
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($link)
if ((Test-Path -LiteralPath $link) -and $shortcut.Arguments -notlike '*scripts/launch/play.sh*' -and
    $shortcut.Arguments -notlike '*linux/play.sh*') {
    throw "Another shortcut already exists at $link."
}
$userArgs = @()
if ($LinuxUser) {$userArgs = @('-u', $LinuxUser)}
$target = @('-d', $Distribution) + $userArgs + @('--cd', $Project, '--exec')
& wsl.exe @target /usr/bin/test -f scripts/launch/play.sh
if ($LASTEXITCODE) {throw 'Could not find scripts/launch/play.sh. Check the distribution, user and project directory.'}
[void][System.IO.Directory]::CreateDirectory($local)
$icon = Join-Path $local 'nooken.ico'
$draw = @"
import gi, os, sys
from pathlib import Path
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf
mark = Path('game/assets/art/nooken-mark.png')
if not mark.is_file():
    managed = Path(os.environ.get('NOOKEN_PLAYER_HOME', Path.home() / '.local/opt/nooken/player'))
    mark = managed / 'current' / mark
image = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(mark), 96, 96, True)
image.savev(sys.argv[1], 'ico', [], [])
"@
$destination = & wsl.exe @target /usr/bin/wslpath -a -u $icon
if ($LASTEXITCODE) {throw 'Could not resolve the icon path.'}
& wsl.exe @target /usr/bin/python3 -I -B -c $draw $destination
if ($LASTEXITCODE -or -not (Test-Path -LiteralPath $icon -PathType Leaf)) {throw 'Could not create the island icon.'}
$shortcut.TargetPath = $launcher
$shortcut.Arguments = "-d $Distribution $($userArgs -join ' ') --cd ""$Project"" -- /bin/bash scripts/launch/play.sh"
$shortcut.Description = 'Open Nooken on Linux with the local MCP connection'
$shortcut.WorkingDirectory = $local
$shortcut.IconLocation = "$icon,0"
if ($launcher -like '*\wsl.exe') {$shortcut.WindowStyle = 7}
$shortcut.Save()
Write-Output "Open Start and search for Nooken. Shortcut saved at $link"
