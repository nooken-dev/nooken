# Per-user Windows shortcut for the Linux player.
[CmdletBinding()]
param(
    [ValidatePattern('^[\w.-]+$')][string]$Distribution = 'PuffinBay',
    [ValidatePattern('^[a-z_][a-z0-9_-]*$')][string]$LinuxUser = 'puffin',
    [ValidatePattern('^/[^"\r\n]+$')][string]$Project = '/home/puffin/code/GameOS'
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
$target = @('-d', $Distribution, '-u', $LinuxUser, '--cd', $Project, '--exec')
& wsl.exe @target /usr/bin/test -f scripts/launch/play.sh
if ($LASTEXITCODE) {throw 'Could not find scripts/launch/play.sh. Check the distribution, user and project directory.'}
[void][System.IO.Directory]::CreateDirectory($local)
$icon = Join-Path $local 'nooken.ico'
$draw = @"
import gi, sys
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import GdkPixbuf
image = GdkPixbuf.Pixbuf.new_from_file_at_scale('game/assets/art/nooken-mark.png', 96, 96, True)
image.savev(sys.argv[1], 'ico', [], [])
"@
$destination = & wsl.exe @target /usr/bin/wslpath -a -u $icon
if ($LASTEXITCODE) {throw 'Could not resolve the icon path.'}
& wsl.exe @target /usr/bin/python3 -I -B -c $draw $destination
if ($LASTEXITCODE -or -not (Test-Path -LiteralPath $icon -PathType Leaf)) {throw 'Could not create the island icon.'}
$shortcut.TargetPath = $launcher
$shortcut.Arguments = "-d $Distribution -u $LinuxUser --cd ""$Project"" -- /bin/bash scripts/launch/play.sh"
$shortcut.Description = 'Open Nooken on Linux with the local MCP connection'
$shortcut.WorkingDirectory = $local
$shortcut.IconLocation = "$icon,0"
if ($launcher -like '*\wsl.exe') {$shortcut.WindowStyle = 7}
$shortcut.Save()
foreach ($previousName in @('Landside.lnk', 'Puffin Bay.lnk')) {
    $previousLink = Join-Path $programs $previousName
    if (Test-Path -LiteralPath $previousLink -PathType Leaf) {
        $previous = $shell.CreateShortcut($previousLink)
        if ($previous.TargetPath -eq $shortcut.TargetPath -and $previous.Arguments -eq $shortcut.Arguments) {
            Remove-Item -LiteralPath $previousLink
        }
    }
}
Write-Output "Open Start and search for Nooken. Shortcut saved at $link"
