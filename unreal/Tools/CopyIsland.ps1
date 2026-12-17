# One-way copy of a closed island before the first Unreal play session.
# DataRoot is also used by the isolated regression test.
[CmdletBinding()]
param([string]$DataRoot = (Join-Path $env:APPDATA 'GameOS'))
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $DataRoot).ProviderPath
$source = Join-Path $root 'Puffin Bay'
$target = Join-Path $root 'Puffin Bay Unreal'
$stage = Join-Path $root ('.puffin-bay-copy-' + [guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $target) { throw "Existing Unreal island left intact at $target" }

function Assert-BayPlainPath([string]$Path) {
    $entry = Get-Item -Force -LiteralPath $Path
    if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to follow a link in the save at $Path"
    }
}

function Copy-BayObjects([string]$From, [string]$To) {
    Assert-BayPlainPath $From
    [void][IO.Directory]::CreateDirectory($To)
    foreach ($item in Get-ChildItem -LiteralPath $From -Force) {
        $out = Join-Path $To $item.Name
        if ($item.PSIsContainer) {
            Copy-BayObjects $item.FullName $out
        } else {
            Assert-BayPlainPath $item.FullName
            [IO.File]::Copy($item.FullName, $out, $false)
        }
    }
}

Assert-BayPlainPath $source
$transfer = $null
$play = $null
try {
    # Read-only exclusive handles block a concurrent play or restore. Never
    # create a missing lock in the source or use it as a staging directory.
    $guard = Join-Path $root '.puffinbay-transfer.lock'
    if (Test-Path -LiteralPath $guard) {
        Assert-BayPlainPath $guard
        $transfer = [IO.File]::Open($guard, 'Open', 'Read', 'None')
    }
    $guard = Join-Path $source '.gameos.lock'
    Assert-BayPlainPath $guard
    $play = [IO.File]::Open($guard, 'Open', 'Read', 'None')
    $index = Join-Path $source 'island.json'
    Assert-BayPlainPath $index
    $contents = [IO.File]::ReadAllText($index) | ConvertFrom-Json
    if ($contents.revision -lt 1 -or !$contents.objects -or !$contents.tiles) {
        throw 'The current island index is incomplete. Recover it in Godot before copying.'
    }
    [void][IO.Directory]::CreateDirectory($stage)
    foreach ($file in 'island.json','island.last.json','patterns.json','journal.json') {
        $path = Join-Path $source $file
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        Assert-BayPlainPath $path
        [IO.File]::Copy($path, (Join-Path $stage $file), $false)
    }
    $objects = Join-Path $source 'Objects'
    if (Test-Path -LiteralPath $objects) { Copy-BayObjects $objects (Join-Path $stage 'Objects') }
    $settings = Join-Path $source 'settings.json'
    if (Test-Path -LiteralPath $settings -PathType Leaf) {
        Assert-BayPlainPath $settings
        $origin = [IO.File]::ReadAllText($settings) | ConvertFrom-Json
        $allowed = 'where','hand','quick','view','pitch','zoom','station','weather','lighting','quality','vsync','music','ambience',
            'footsteps','effects','hair','skin','hat','style','outfit','shirt','model_looks','souvenirs',
            'watch','watch_band','visor','intro'
        $prefs = @{}
        foreach ($entry in $origin.PSObject.Properties) {
            if ($entry.Name -in $allowed) { $prefs[$entry.Name] = $entry.Value }
        }
        if ($origin.radio_paused -is [bool]) { $prefs.paused = $origin.radio_paused }
        # Only carry radio IDs, playheads and listening choices. A work corner
        # can contain unrelated local paths or credentials.
        if ($origin.song -is [string] -and $origin.song -match '^[a-z_]{1,32}$') {
            $prefs.song = $origin.song
            if ($origin.song_at -is [ValueType]) { $prefs.song_at = [Math]::Min(3600.0, [Math]::Max(0.0, [double]$origin.song_at)) }
        }
        foreach ($section in 'radio_corners','radio_desks') {
            $copy = @{}
            foreach ($entry in $origin.$section.PSObject.Properties) {
                if ($entry.Name -notmatch '^[a-zA-Z0-9_-]{1,80}$') { continue }
                $choice = $entry.Value
                if ($section -eq 'radio_desks') {
                    if ($choice -is [bool]) { $copy[$entry.Name] = $choice }
                } elseif ($choice -is [pscustomobject]) {
                    $station = @{}
                    foreach ($key in 'station','song') {
                        if ($choice.$key -is [string] -and $choice.$key -match '^[a-z_]{1,32}$') { $station[$key] = $choice.$key }
                    }
                    if ($choice.song_at -is [ValueType]) { $station.song_at = [Math]::Min(3600.0, [Math]::Max(0.0, [double]$choice.song_at)) }
                    $copy[$entry.Name] = $station
                }
            }
            if ($copy.Count) { $prefs[$section] = $copy }
        }
        [IO.File]::WriteAllText((Join-Path $stage 'settings.json'), ($prefs | ConvertTo-Json -Compress -Depth 50))
    }

    # Only publish the unique sibling staging directory, with no overwrite.
    foreach ($dir in $stage, $target) {
        if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($dir)) -ne $root) { throw 'Invalid copy destination.' }
    }
    [IO.Directory]::Move($stage, $target)
    Write-Host "Copied island revision $($contents.revision) to $target"
} catch {
    if (Test-Path -LiteralPath $stage) { Write-Warning "Incomplete private copy left at $stage" }
    throw
} finally {
    if ($play) { $play.Dispose() }
    if ($transfer) { $transfer.Dispose() }
}
