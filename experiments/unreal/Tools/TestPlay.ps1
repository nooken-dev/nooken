# Load an actual Godot diagnostic profile twice through the normal play path.
# No BayVerify switch is used. APPDATA is isolated for the duration of each launch.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$GodotLog,
    [Parameter(Mandatory)][string]$PackagedGame
)
$ErrorActionPreference = 'Stop'
$entry = Select-String -LiteralPath $GodotLog -Pattern '^Diagnostic profile (.+)$' | Select-Object -First 1
if (!$entry) { throw 'A completed Godot diagnostic is required.' }
$profile = (Resolve-Path -LiteralPath $entry.Matches[0].Groups[1].Value).ProviderPath
$checks = (Resolve-Path -LiteralPath "$env:TEMP\PuffinBayChecks").ProviderPath
if ([IO.Path]::GetDirectoryName($profile) -ne $checks -or (Split-Path -Leaf $profile) -notmatch '^[0-9.]+-\d+$') {
    throw 'Expected a disposable profile under PuffinBayChecks.'
}
$report = [IO.File]::ReadAllText("$profile\diagnostics.json") | ConvertFrom-Json
if ($report.checks -lt 44 -or $report.problems.Count) { throw 'The Godot diagnostic did not pass.' }
$windows = Split-Path -Parent (Resolve-Path -LiteralPath $PackagedGame).ProviderPath
$exe = Join-Path $windows 'PuffinBay\Binaries\Win64\PuffinBay.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Expected a Development package.' }
$work = Join-Path (Split-Path -Parent $PSScriptRoot) "Saved\QA\Play-$([guid]::NewGuid().ToString('N'))"
$settings = "$work\AppData\GameOS"
$source = "$settings\Puffin Bay"
$target = "$settings\Puffin Bay Unreal"
[void][IO.Directory]::CreateDirectory($source)
foreach ($name in '.gameos.lock','island.json','island.last.json','settings.json','journal.json','patterns.json','Objects') {
    $path = Join-Path $profile $name
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination $source -Recurse -Force }
}
$hash = (Get-FileHash -LiteralPath "$source\island.json").Hash
& "$PSScriptRoot\CopyIsland.ps1" -DataRoot $settings
foreach ($run in 1,2) {
    $log = "$work\play-$run.log"
    $before = (Get-Item -LiteralPath "$target\settings.json").LastWriteTimeUtc
    $original = $env:APPDATA
    try {
        $env:APPDATA = "$work\AppData"
        $options = '-game -dx12 -sm5 -nosplash -nop4 -windowed -ResX=1600 -ResY=960 -RenderOffscreen -forceres -unattended -NoCrashDialog -nosound -stdout -FullStdOutLogOutput -trace=none -seconds=3'
        $game = Start-Process -FilePath $exe -ArgumentList $options -WorkingDirectory (Split-Path -Parent $exe) -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $log -RedirectStandardError "$work\play-$run.err.log"
    } finally {
        $env:APPDATA = $original
    }
    if ($game.ExitCode -ne 0 -or !(Select-String -LiteralPath $log -SimpleMatch 'Bay ready:' -Quiet) -or
        (Select-String -LiteralPath $log -Pattern 'Error:|Fatal error:|Ensure condition failed:' -Quiet) -or
        (Get-Item -LiteralPath "$target\settings.json").LastWriteTimeUtc -le $before -or
        (Get-FileHash -LiteralPath "$source\island.json").Hash -ne $hash -or
        (Get-FileHash -LiteralPath "$target\island.json").Hash -ne $hash) {
        throw "Play session $run failed or changed the layout. Inspect $log"
    }
    $prefs = [IO.File]::ReadAllText("$target\settings.json") | ConvertFrom-Json
    if ($prefs.where.Count -ne 4 -or !$prefs.corner) { throw 'Play settings were not saved.' }
    Write-Host "Play session $run loaded the copied island and saved preferences. See $log"
}
