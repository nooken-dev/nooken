[CmdletBinding()]
param(
    [string]$EngineRoot = $env:UE_5_9_ROOT,
    [string]$Scene,
    [ValidateRange(320, 8192)][int]$Width = 1600,
    [ValidateRange(240, 4320)][int]$Height = 940,
    [switch]$Build,
    [switch]$PrepareSdk,
    [switch]$Offscreen,
    [switch]$Sweep,
    [switch]$VerifyControls,
    [switch]$UseMeshSky,
    [string]$Sky,
    [ValidateSet(1, 2, 4)][int]$Samples = 2,
    [ValidateRange(1, 1000000)][int]$Frames = 1200,
    [ValidateRange(1, 100000)][int]$Warmup = 300,
    [ValidateRange(-1, 15)][int]$Adapter = -1,
    [string]$Capture
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
if (!$Scene) { $Scene = Join-Path $root 'Content\Meridian\Landscape.mrd' }
$project = Join-Path $root 'Meridian.uproject'
$saved = Join-Path $root 'Saved'
[void][IO.Directory]::CreateDirectory($saved)
if (!$EngineRoot) {
    foreach ($base in $env:USERPROFILE, $env:ProgramFiles) {
        $candidate = Join-Path $base 'Epic Games\UE_5.9'
        if (Test-Path -LiteralPath "$candidate\Engine\Binaries\Win64\UnrealEditor-Cmd.exe") {
            $EngineRoot = $candidate
            break
        }
    }
}
if (!$EngineRoot -or !(Test-Path -LiteralPath "$EngineRoot\Engine\Binaries\Win64\UnrealEditor-Cmd.exe")) {
    throw 'Set UE_5_9_ROOT or pass -EngineRoot pointing to your UE_5.9 directory.'
}
if (!$Build -and !(Test-Path -LiteralPath $Scene -PathType Leaf)) {
    throw "Missing landscape at $Scene. Export the Meridian scene or pass -Scene with the path to an MRD1 file."
}

if ($Build -or !(Test-Path -LiteralPath "$root\Binaries\Win64\UnrealEditor-Meridian.dll")) {
    $sdkRoot = Join-Path $saved 'SDK'
    if ($PrepareSdk) {
        & "$root\Tools\PrepareSdk.ps1"
    }
    $buildBatch = Join-Path $EngineRoot 'Engine\Build\BatchFiles\Build.bat'
    $buildArgs = '/D /S /C ""{0}" MeridianEditor Win64 Development -Project="{1}" -WaitMutex -NoHotReloadFromIDE -NoUBA -MaxParallelActions=6"' -f $buildBatch, $project
    $previousSdkRoot = $env:UE_SDKS_ROOT
    try {
        if (Test-Path -LiteralPath "$sdkRoot\HostWin64\Win64\Windows Kits\NETFXSDK\4.6.2\Include\um\mscoree.h") {
            $env:UE_SDKS_ROOT = $sdkRoot
        }
        Write-Host "Building the Meridian editor module. See $saved\BuildLog.txt"
        $job = Start-Process -FilePath $env:ComSpec -ArgumentList $buildArgs -WorkingDirectory $root -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput "$saved\BuildLog.txt" -RedirectStandardError "$saved\BuildErr.txt"
        if ($job.ExitCode -ne 0) {
            Get-Content -LiteralPath "$saved\BuildLog.txt","$saved\BuildErr.txt" -Tail 16 | Write-Host
            throw "UnrealBuildTool exited with $($job.ExitCode). See README.md for prerequisites."
        }
    } finally {
        $env:UE_SDKS_ROOT = $previousSdkRoot
    }
    if ($Build -and !(Test-Path -LiteralPath $Scene -PathType Leaf)) {
        Write-Host 'Build complete. Export Content\Meridian\Landscape.mrd before launching.'
        return
    }
}
$scenePath = (Resolve-Path -LiteralPath $Scene).ProviderPath.Replace('\', '/')
$line = '"{0}" -game -dx11 -nosplash -nosound -NoLiveCoding -nop4 -ddc=Meridian -windowed -ResX={1} -ResY={2} -NoScreenMessages -trace=none -MeridianScene="{3}"' -f $project, $Width, $Height, $scenePath
if (!$UseMeshSky) {
    if (!$Sky -and [IO.Path]::GetFileName($scenePath) -eq 'Landscape.mrd') {
        $paint = Join-Path (Split-Path -Parent $scenePath) 'alpine.png'
        $shared = Join-Path $root '..\game\field\alpine.png'
        if (Test-Path -LiteralPath $paint) { $Sky = $paint }
        elseif (Test-Path -LiteralPath $shared) { $Sky = $shared }
    }
    if ($Sky) {
        $skyPath = (Resolve-Path -LiteralPath $Sky).ProviderPath.Replace('\', '/')
        $line += ' -MeridianSky="{0}"' -f $skyPath
    }
}
if ($Adapter -ge 0) {
    $line += " -graphicsadapter=$Adapter"
}
if ($Offscreen) {
    if (!$Capture) {
        $Capture = Join-Path $saved "Meridian-$Width-$Height-$([DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff')).png"
    }
    $shot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Capture).Replace('\', '/')
    if (![IO.Path]::GetExtension($shot).Equals('.png', [StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $shot)) {
        throw 'Use a new .png path for -Capture to avoid overwriting an existing file.'
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($shot))
    $line += ' -RenderOffscreen -forceres -unattended -NoCrashDialog -NoVSync -MeridianWarmup={0} -MeridianFrames={1} -MeridianShot="{2}"' -f $Warmup, $Frames, $shot
    if ($Sweep) { $line += ' -MeridianSweep' }
    if ($VerifyControls) { $line += ' -MeridianVerifyControls' }
    $line += ' -ExecCmds="r.MSAACount {0}"' -f $Samples
    $proc = Start-Process -FilePath "$EngineRoot\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" -ArgumentList $line -WorkingDirectory $root -WindowStyle Hidden -PassThru -Wait
    $log = Join-Path $saved 'Logs\Meridian.log'
    $adapterMatch = Select-String -LiteralPath $log -Pattern 'Chosen D3D11 Adapter:' -Context 0,1 | Select-Object -First 1
    if ($adapterMatch) { $adapterMatch.Context.PostContext | Write-Host }
    $summary = Select-String -LiteralPath $log -Pattern 'Meridian (loaded|measurement|capture|painted sky|controls verified)|LogTemp: Error:' | ForEach-Object { $_.Line }
    $summary | Write-Host
    if ($proc.ExitCode -ne 0 -or !(Test-Path -LiteralPath $shot) -or !($summary -match "Meridian measurement $($Width)x$Height frames=$Frames ")) {
        throw "Offscreen check failed (exit $($proc.ExitCode)). See $log"
    }
    Write-Output $shot
} else {
    $line += ' -ExecCmds="r.MSAACount {0},t.MaxFPS 160"' -f $Samples
    Write-Host 'Fly with WASD, rise with E, descend with Q, turn with arrows or right-drag. Home resets. Esc exits.'
    Start-Process -FilePath "$EngineRoot\Engine\Binaries\Win64\UnrealEditor.exe" -ArgumentList $line -WorkingDirectory $root
}
