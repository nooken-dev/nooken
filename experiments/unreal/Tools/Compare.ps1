# From the repository root, run scripts/launch/windows/Setup.cmd and scripts/launch/windows/Unreal.cmd -BuildOnly first.
# powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\experiments\unreal\Tools\Compare.ps1 -Rounds 3
# Pass -PackagedGame pointing to the top-level Development PuffinBay.exe to
# measure the standalone game. Without it the Unreal editor runs in game mode.
[CmdletBinding()]
param(
    [ValidateRange(1, 20)][int]$Rounds = 3,
    [ValidatePattern('^\d{3,4}x\d{3,4}$')][string[]]$Sizes = @('1600x960','3840x1600'),
    [string]$EngineRoot = $env:UE_5_9_ROOT,
    [string]$PackagedGame,
    [ValidateRange(-1, 15)][int]$Adapter = -1,
    [switch]$RequireParity
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Results.ps1"
$root = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent (Split-Path -Parent $root)
$dist = Join-Path $repo 'dist'
$game = Join-Path $dist 'GameOS.exe'
if (!(Test-Path -LiteralPath $game -PathType Leaf)) { throw 'Build the Godot release with scripts/launch/windows/Setup.cmd first.' }
$output = Join-Path $root "Saved\Comparisons\$([DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff'))-$PID"
[void][IO.Directory]::CreateDirectory($output)
Write-Host "Writing paired walks and captures in $output"

function Get-BayMedian([double[]]$Values) {
    $values = $Values | Sort-Object
    $i = [int][math]::Floor($Values.Count / 2)
    if ($Values.Count % 2) { return $Values[$i] }
    return ($Values[$i - 1] + $Values[$i]) / 2
}

$summaries = foreach ($size in $Sizes) {
    foreach ($stress in $false,$true) {
        $mode = if ($stress) { 'stress' } else { 'clear' }
        $pairs = foreach ($round in 1..$Rounds) {
            $prefix = Join-Path $output "$size-$mode-$round"
            Write-Host "Godot $size $mode, round $round of $Rounds"
            $argsGodot = '--log-file "{0}.log" --disable-crash-handler --position 4300,200 --resolution {1} --audio-driver Dummy -- --verify-island --measure' -f $prefix,$size
            if ($stress) { $argsGodot += ' --stress' }
            $process = Start-Process -FilePath $game -ArgumentList $argsGodot -WorkingDirectory $dist -WindowStyle Hidden -PassThru -Wait
            if ($process.ExitCode -ne 0) { throw "Godot exited with $($process.ExitCode). See $prefix.log" }
            $g = Read-BayGodotResult "$prefix.log" $stress

            # Windows can constrain the client area. Render exactly the size
            # reported by the Godot viewport, even when the request was larger.
            Write-Host "Unreal $($g.Size) $mode, round $round of $Rounds"
            $u = & "$root\Run.ps1" -Measure -Width $g.Width -Height $g.Height -Stress:$stress -Capture "$prefix.png" -EngineRoot $EngineRoot -Adapter $Adapter -PackagedGame $PackagedGame
            if ($g.GPU -ne $u.GPU -or [math]::Abs($g.walked_m - $u.walked_m) -gt 0.5) {
                throw "Different GPU or route length. See $($g.Log) and $($u.Log)"
            }
            $row = [ordered]@{ Requested = $size; Size = $g.Size; GPU = $g.GPU; Mode = $mode; Round = $round }
            $row.Unreal = if ($PackagedGame) { $PackagedGame } else { 'Development Editor' }
            foreach ($metric in 'Frames','fps','median_ms','p95_ms','p99_ms','max_ms','walked_m','Log') {
                $row["Godot_$metric"] = $g.$metric
                $row["Unreal_$metric"] = $u.$metric
            }
            $row.Capture = $u.Capture
            [pscustomobject]$row | Export-Csv -LiteralPath "$output\walks.csv" -Append -NoTypeInformation -Encoding UTF8
            [pscustomobject]$row
        }
        if (@($pairs | Group-Object Size,GPU).Count -ne 1) { throw "Resolution or GPU changed during $size $mode." }
        $summary = [ordered]@{ Size = $pairs[0].Size; Mode = $mode; Rounds = $Rounds }
        foreach ($key in 'Godot_fps','Unreal_fps','Godot_median_ms','Unreal_median_ms','Godot_p95_ms','Unreal_p95_ms','Godot_p99_ms','Unreal_p99_ms') {
            $summary[$key] = Get-BayMedian $pairs.$key
        }
        $summary.Parity = $summary.Unreal_fps -ge $summary.Godot_fps -and
            $summary.Unreal_median_ms -le $summary.Godot_median_ms -and
            $summary.Unreal_p95_ms -le $summary.Godot_p95_ms -and
            $summary.Unreal_p99_ms -le $summary.Godot_p99_ms
        [pscustomobject]$summary
    }
}
$summaries | Export-Csv -LiteralPath "$output\medians.csv" -NoTypeInformation -Encoding UTF8
$summaries | Format-Table -AutoSize
if ($RequireParity -and ($summaries | Where-Object { !$_.Parity })) {
    throw "Unreal trailed Godot in FPS or frame times. See $output\medians.csv"
}
