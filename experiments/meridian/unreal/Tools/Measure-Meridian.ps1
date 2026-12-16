[CmdletBinding()]
param(
    [int[]]$Adapters = @(0),
    [ValidateRange(1, 20)][int]$Rounds = 3,
    [ValidateRange(1, 100000)][int]$Warmup = 360,
    [ValidateRange(60, 100000)][int]$Frames = 2400
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$results = Join-Path $root "Saved\Survey-$([DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff'))"
[void][IO.Directory]::CreateDirectory($results)
Write-Output "Results in $results"
$csv = Join-Path $results 'unreal.csv'
$log = Join-Path $root 'Saved\Logs\Meridian.log'
foreach ($round in 1..$Rounds) {
    foreach ($adapter in $Adapters) {
        if ($adapter -lt 0 -or $adapter -gt 15) { throw "Invalid graphics adapter $adapter" }
        foreach ($size in @('1600x940', '3840x1600')) {
            $width, $height = $size.Split('x')
            $stem = Join-Path $results "GPU$adapter-$size-$round"
            Write-Output "Round $round   GPU $adapter   $size"
            $params = @{
                Offscreen = $true
                Sweep = $true
                Width = [int]$width
                Height = [int]$height
                Adapter = $adapter
                Frames = $Frames
                Warmup = $Warmup
                Samples = 2
                Capture = "$stem.png"
            }
            & "$root\Run.ps1" @params | Out-Null
            Copy-Item -LiteralPath $log -Destination "$stem.log"
            $message = Select-String -LiteralPath $log -Pattern 'Chosen D3D11 Adapter:' -Context 0,1 | Select-Object -First 1
            $gpu = ($message.Context.PostContext[0] -split 'Description\s*:\s*', 2)[1].Trim()
            $match = Select-String -LiteralPath $log -Pattern 'Meridian measurement (.+)$' | Select-Object -Last 1
            if (!$match -or !$gpu) { throw "Missing measurement or adapter in $log" }
            $row = [ordered]@{round=$round;adapter=$adapter;gpu=$gpu;resolution=$size;warmup=$Warmup;samples=2}
            foreach ($pair in ($match.Matches[0].Groups[1].Value.Split(' '))) {
                if ($pair -match '^([a-z0-9_]+)=([0-9.]+)$') { $row[$Matches[1]] = $Matches[2] }
            }
            if ([int]$row.frames -ne $Frames -or [int]$row.draws -ne $Frames -or $row.sweep -ne '1') {
                throw "Incomplete camera sweep in $log"
            }
            [PSCustomObject]$row | Export-Csv -LiteralPath $csv -Encoding UTF8 -NoTypeInformation -Append
        }
    }
}
Write-Output "Measurements saved in $csv"
