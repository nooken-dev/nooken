[CmdletBinding()]
param(
    [string]$EngineRoot = $env:UE_5_9_ROOT,
    [int]$Adapter = -1,
    [switch]$Build,
    [switch]$PrepareSdk
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $root "Saved\Calibration-$([DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff'))"
[void][IO.Directory]::CreateDirectory($dir)
$scene = Join-Path $dir 'calibration.mrd'
$writer = [IO.BinaryWriter]::new([IO.File]::Create($scene))
function Write-Mesh([float[]]$Points, [byte[]]$Rgb, [uint32[]]$Indices = @(0,1,2,0,2,3)) {
    $writer.Write([uint32]($Points.Count / 3))
    $writer.Write([uint32]$Indices.Count)
    for ($i = 0; $i -lt $Points.Count; $i += 3) {
        $writer.Write($Points[$i])
        $writer.Write($Points[$i+1])
        $writer.Write($Points[$i+2])
        $writer.Write($Rgb)
        $writer.Write([byte]255)
    }
    foreach ($index in $Indices) { $writer.Write($index) }
}
try {
    $writer.Write([Text.Encoding]::ASCII.GetBytes('MRD1'))
    foreach ($f in @(0,1.2,0,0,0,-1,60)) { $writer.Write([single]$f) }
    $writer.Write([uint32]6)
    Write-Mesh @(-100,100,-30, 100,100,-30, 100,-100,-30, -100,-100,-30) @(81,136,195)
    Write-Mesh @(-50,0,4, 50,0,4, 50,0,-28, -50,0,-28) @(110,162,102)
    Write-Mesh @(-15,0,-10, -5,6,-10, 2,0,-10) @(120,138,147) @(0,1,2)
    Write-Mesh @(-4,0,-12, 6,5.5,-12, 15,0,-12) @(72,90,111) @(2,1,0)
    Write-Mesh @(-1.4,0,-4, -1.4,2.4,-4, -0.6,2.4,-4, -0.6,0,-4) @(222,114,56)
    Write-Mesh @(0.6,0,-4, 0.6,2.4,-4, 1.4,2.4,-4, 1.4,0,-4) @(31,55,62) @(2,1,0,3,2,0)
} finally {
    $writer.Dispose()
}

$run = @{
    EngineRoot=$EngineRoot
    Adapter=$Adapter
    Offscreen=$true
    Width=1600
    Height=940
    Frames=500
}
$shot = & "$root\Run.ps1" @run -Scene $scene -Build:$Build -PrepareSdk:$PrepareSdk -Sweep -VerifyControls -Capture "$dir\calibration.png"
$log = Join-Path $root 'Saved\Logs\Meridian.log'
if (!(Select-String -LiteralPath $log -Quiet -SimpleMatch 'Meridian controls verified')) { throw 'Missing input checks.' }
Add-Type -AssemblyName System.Drawing
$frame = [Drawing.Bitmap]::new($shot)
function Test-Color([int]$x, [int]$y, [int]$r, [int]$g, [int]$b) {
    $c = $frame.GetPixel($x, $y)
    if ([Math]::Abs($c.R-$r) -gt 1 -or [Math]::Abs($c.G-$g) -gt 1 -or [Math]::Abs($c.B-$b) -gt 1) {
        throw "Expected RGB $r $g $b at ($x,$y), found $c"
    }
}
try {
    if ($frame.Width -ne 1600 -or $frame.Height -ne 940) { throw 'Incorrect viewport dimensions.' }
    Test-Color 800 40 81 136 195
    Test-Color 800 720 110 162 102
    Test-Color 392 410 120 138 147
    Test-Color 1208 410 72 90 111
    Test-Color 597 470 222 114 56
    Test-Color 1003 470 31 55 62
    # At 60 degrees vertical FOV, the left marker starts at x=515 and ends at x=678.
    $orange = @(0..799 | Where-Object { $frame.GetPixel($_,470).R -gt 195 })
    if ([Math]::Abs($orange[0]-515) -gt 2 -or [Math]::Abs($orange[-1]-678) -gt 2) {
        throw 'Camera or FOV mismatch.'
    }
} finally {
    $frame.Dispose()
}

$broken = Join-Path $dir 'bad-index.mrd'
$bytes = [IO.File]::ReadAllBytes($scene)
$bytes[$bytes.Length - 4] = 255
[IO.File]::WriteAllBytes($broken, $bytes)
$rejected = $false
try {
    & "$root\Run.ps1" @run -Scene $broken -Capture "$dir\bad-index.png"
} catch {
    $rejected = Select-String -LiteralPath $log -Quiet -SimpleMatch 'Meridian malformed mesh 5'
    if (!$rejected) { throw }
}
if (!$rejected) { throw 'Renderer accepted an invalid vertex index.' }
Write-Host "Verified camera, six colors, both windings, input, 500 viewport draws and invalid-index rejection. See $shot"
