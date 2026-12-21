# Only synthetic data under the project's ignored QA directory.
$ErrorActionPreference = 'Stop'
$root = Join-Path (Split-Path -Parent $PSScriptRoot) "Saved\QA\Copy-$([guid]::NewGuid().ToString('N'))"
$source = Join-Path $root 'Puffin Bay'
$target = Join-Path $root 'Puffin Bay Unreal'
$copy = Join-Path $PSScriptRoot 'CopyIsland.ps1'
[void][IO.Directory]::CreateDirectory("$source\Objects\item\Versions")
[IO.File]::WriteAllText("$source\.gameos.lock",'')
[IO.File]::WriteAllText("$source\island.json",'{"revision":7,"objects":{},"tiles":{}}')
[IO.File]::WriteAllText("$source\Objects\item\Versions\first.rev",'original')
$settings = @{
    quality = 2; where = @('bay',0,1,2); zoom = 9.5; other = 'exclude'
    watch = $true; watch_band = 2; visor = $true; intro = $true
    radio_paused = $true; song = 'sprout'; song_at = 33.5
    radio_corners = @{
        studio = @{ station = 'jazz'; song = 'docklights'; song_at = 15.75; other = 'exclude' }
        paper = @{ station = '../invalid'; song_at = -18 }
        'invalid/folder' = @{ song = 'sprout' }
    }
    radio_desks = @{ studio = $true; paper = 'exclude' }
}
[IO.File]::WriteAllText("$source\settings.json",($settings | ConvertTo-Json -Depth 6))
[IO.File]::WriteAllText("$source\devices.json",'{}')
$busy = [IO.File]::OpenRead("$source\.gameos.lock")
try {
    $blocked = $false
    try { & $copy -DataRoot $root } catch { $blocked = $true }
    if (!$blocked -or (Test-Path -LiteralPath $target)) { throw 'Copied an open profile' }
} finally {
    $busy.Dispose()
}
& $copy -DataRoot $root
$prefs = [IO.File]::ReadAllText("$target\settings.json") | ConvertFrom-Json
if ($prefs.quality -ne 2 -or $prefs.where[2] -ne 1 -or !$prefs.paused -or $prefs.zoom -ne 9.5 -or
    $prefs.other -or (Test-Path -LiteralPath "$target\devices.json")) {
    throw 'Preference filter failed'
}
if (!$prefs.watch -or $prefs.watch_band -ne 2 -or !$prefs.visor -or !$prefs.intro -or
    $prefs.song -ne 'sprout' -or $prefs.song_at -ne 33.5 -or
    $prefs.radio_corners.studio.song -ne 'docklights' -or $prefs.radio_corners.studio.song_at -ne 15.75 -or
    $prefs.radio_corners.studio.station -ne 'jazz' -or !$prefs.radio_desks.studio -or
    $prefs.radio_corners.studio.other -or $prefs.radio_corners.paper.station -or
    $prefs.radio_corners.paper.song_at -ne 0 -or $prefs.radio_desks.paper -or $prefs.radio_corners.'invalid/folder') {
    throw 'Wearable and radio preference migration failed'
}
if ([IO.File]::ReadAllText("$target\Objects\item\Versions\first.rev") -ne 'original') { throw 'Missing managed file' }
[IO.File]::WriteAllText("$target\island.json",'independent')
$blocked = $false
try { & $copy -DataRoot $root } catch { $blocked = $true }
if (!$blocked -or [IO.File]::ReadAllText("$target\island.json") -ne 'independent' -or
    ([IO.File]::ReadAllText("$source\island.json") | ConvertFrom-Json).revision -ne 7) {
    throw 'Expected independent saves and no overwrite'
}
Write-Host 'Island copy passed. Lock, versions, preference filter, original and existing saves checked.'
