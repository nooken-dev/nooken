# Start the Unreal game. The first launch prepares the project; use -Build to refresh it.
[CmdletBinding()]
param(
    [string]$EngineRoot = $env:UE_5_9_ROOT,
    [switch]$Build,
    [switch]$BuildOnly,
    [switch]$Package,
    [switch]$Shipping,
    [string]$PackagedGame,
    [switch]$PrepareSdk,
    [switch]$Offline,
    [switch]$EditorGame,
    [switch]$WindowsApps,
    [switch]$SetupWayland,
    [switch]$TestWayland,
    [switch]$SystemScheduling,
    [switch]$CopyIsland,
    [switch]$MediaTest,
    [switch]$DX11,
    [switch]$ResetWindows,
    [switch]$Verify,
    [switch]$Measure,
    [switch]$Stress,
    [ValidateRange(640, 8192)][int]$Width = 1600,
    [ValidateRange(480, 4320)][int]$Height = 960,
    [ValidateRange(-1, 15)][int]$Adapter = -1,
    [string]$Capture
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$repo = Split-Path -Parent (Split-Path -Parent $root)
$project = Join-Path $root 'PuffinBay.uproject'
$bin = Join-Path $root 'Binaries\Win64'
$bay = Join-Path $root 'Content\Bay'
$checks = $Verify -or $Measure -or $TestWayland
if ($TestWayland -and ($WindowsApps -or $Measure -or $Verify -or $BuildOnly)) { throw 'Use -TestWayland with its own play session.' }
if ($WindowsApps -and $SetupWayland) { throw 'Choose -WindowsApps or -SetupWayland.' }
if ($CopyIsland -and ($checks -or $BuildOnly -or $Package)) { throw 'Use -CopyIsland only when starting a normal play session.' }
if ($MediaTest -and !$Verify) { throw 'Use -MediaTest with -Verify.' }
$verifiedRun = Join-Path $root 'Saved\VerifiedWindows.txt'
# Prefer the last verified standalone game for a normal play session. A build,
# editor launch or benchmark must always use the target explicitly requested.
if (!$checks -and !$EditorGame -and !$Build -and !$BuildOnly -and !$PrepareSdk -and !$Package -and !$PackagedGame -and
    (Test-Path -LiteralPath $verifiedRun -PathType Leaf)) {
    $stamp = Get-Content -LiteralPath $verifiedRun -TotalCount 1
    if ($stamp -match '^\d{8}-\d{6}-\d{3}-\d+$') {
        $candidate = Join-Path $root "Saved\Runs\$stamp\Package\Windows\PuffinBay.exe"
        $module = Get-Item -LiteralPath "$bin\UnrealEditor-PuffinBay.dll" -ErrorAction SilentlyContinue
        $receipt = Get-Item -LiteralPath $verifiedRun
        if ((Test-Path -LiteralPath $candidate -PathType Leaf) -and (!$module -or $module.LastWriteTimeUtc -le $receipt.LastWriteTimeUtc)) {
            $PackagedGame = $candidate
        }
    }
}
if (($Verify -and $Measure) -or ($BuildOnly -and $checks)) {
    throw 'Choose at most one of -Verify, -Measure and -BuildOnly.'
}
if (($Capture -or $Stress) -and !$checks) { throw 'Use -Capture or -Stress with -Verify or -Measure.' }
if ($Shipping -and (!$Package -or $checks)) { throw 'Use -Shipping with -Package. Verification and measurement require a Development build.' }
if ($PackagedGame -and ($Build -or $BuildOnly -or $PrepareSdk -or $Package)) { throw 'Choose an existing -PackagedGame or request a build.' }
if (!$PackagedGame -and !$EngineRoot) {
    $registry = Get-ItemProperty -LiteralPath 'HKCU:\Software\Epic Games\Unreal Engine\Builds' -ErrorAction SilentlyContinue
    foreach ($candidate in $registry.'5.9', "$env:USERPROFILE\Epic Games\UE_5.9", "$env:ProgramFiles\Epic Games\UE_5.9") {
        if ($candidate -and (Test-Path -LiteralPath "$candidate\Engine\Binaries\Win64\UnrealEditor-Cmd.exe")) {
            $EngineRoot = $candidate
            break
        }
    }
}
if (!$PackagedGame) {
    if (!$EngineRoot -or !(Test-Path -LiteralPath "$EngineRoot\Engine\Binaries\Win64\UnrealEditor-Cmd.exe")) {
        throw 'Set UE_5_9_ROOT or pass -EngineRoot pointing to your Unreal Engine 5.9 installation.'
    }
    $engine = Join-Path (Resolve-Path -LiteralPath $EngineRoot).ProviderPath 'Engine'
    $editor = Join-Path $engine 'Binaries\Win64\UnrealEditor-Cmd.exe'
}
$run = Join-Path $root "Saved\Runs\$([DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff'))-$PID"
if ($checks) {
    if (!$Capture) { $Capture = Join-Path $run 'Island.png' }
    $Capture = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Capture)
    if ([IO.Path]::GetExtension($Capture) -ne '.png' -or (Test-Path -LiteralPath $Capture)) {
        throw 'Choose a new PNG for -Capture. Existing files are preserved.'
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Capture))
}

function Invoke-BayProcess([string]$Label, [string]$File, [string]$Arguments, [string]$WorkingDirectory = $root) {
    [void][IO.Directory]::CreateDirectory($run)
    $stdout = Join-Path $run "$Label.log"
    $stderr = Join-Path $run "$Label.err.log"
    Write-Host "Running $Label. Logs in $run"
    $job = Start-Process -FilePath $File -ArgumentList $Arguments -WorkingDirectory $WorkingDirectory -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    # Start-Process -Wait also waits for WSL's long-lived service processes.
    # Only this executable owns the test/build exit code.
    $null = $job.Handle
    $job.WaitForExit()
    $problems = Select-String -LiteralPath $stdout,$stderr -Pattern '(^|\s)(?:\w+:\s+)?(?:SCRIPT |USER |SHADER )?(?:ERROR:|Fatal error:|Assertion failed:|Ensure condition failed:)|Failed to compile Material' | Select-Object -First 5
    if ($job.ExitCode -ne 0 -or $problems) {
        Get-Content -LiteralPath $stdout,$stderr -Tail 12 | Write-Host
        $problems | ForEach-Object { Write-Host $_.Line }
        throw "$Label failed (exit $($job.ExitCode)). See $run"
    }
}

function Build-BayContent {
    # The source import needs the Godot extension. The DLL loaded by Unreal is
    # built separately without that feature. Neither step opens a saved island.
    $offlineArg = if ($Offline) { ' --offline' } else { '' }
    $workbench = Join-Path $repo 'experiments\workbench'
    $installed = Get-Item -LiteralPath "$workbench\node_modules\.package-lock.json" -ErrorAction SilentlyContinue
    if (!$Offline -or !$installed -or $installed.LastWriteTimeUtc -lt (Get-Item -LiteralPath "$workbench\package-lock.json").LastWriteTimeUtc) {
        Invoke-BayProcess 'WorkbenchDependencies' $env:ComSpec "/D /C npm.cmd ci$offlineArg" $workbench
    }
    Invoke-BayProcess 'Workbench' 'node.exe' 'build.mjs' $workbench
    Invoke-BayProcess 'Import' 'node.exe' "scripts\build-native.mjs --dev$offlineArg" $repo
    Invoke-BayProcess 'Services' 'cargo.exe' "build --release --locked --no-default-features --manifest-path platform\bridge\Cargo.toml$offlineArg" $repo
    [void][IO.Directory]::CreateDirectory($bin)
    $targetDir = $env:CARGO_TARGET_DIR
    if (!$targetDir) { $targetDir = 'platform\bridge\target' }
    $services = Join-Path ([IO.Path]::Combine($repo, $targetDir)) 'release'
    Copy-Item -LiteralPath "$services\gameos_bridge.dll" -Destination "$bin\BayServices.dll" -Force
    Copy-Item -LiteralPath "$services\puffin_desk.exe" -Destination $bin -Force
    $godot = $env:GAMEOS_GODOT
    if (!$godot) { $godot = Join-Path $env:LOCALAPPDATA 'GameOSTools\Godot_v4.8-stable_win64_console.exe' }
    $stage = Join-Path $run 'Bay'
    $argsBake = '--headless --disable-crash-handler --path "{0}\game" --script "{1}\Tools\Bake.gd" -- "{2}" "{0}\platform\bridge\catalog.json"' -f $repo,$root,$stage
    Invoke-BayProcess 'Bake' $godot $argsBake
    $summary = Select-String -LiteralPath "$run\Bake.log" -Pattern '^BAY assets: '
    if (!$summary -or !(Test-Path -LiteralPath "$stage\Island.json")) { throw "Incomplete asset bake. See $run" }
    $summary.Line | Write-Host
    Get-ChildItem -LiteralPath "$repo\game\assets\art" -File -Filter 'miniatures*.png' | Copy-Item -Destination $stage
    $source = Join-Path $repo 'game'
    [void][IO.Directory]::CreateDirectory("$stage\audio\art")
    Get-ChildItem -LiteralPath "$source\audio\art" -File -Filter '*.png' | Copy-Item -Destination "$stage\audio\art"
    foreach ($audio in Get-ChildItem -LiteralPath "$source\audio" -File -Recurse -Filter '*.ogg') {
        $target = Join-Path $stage $audio.FullName.Substring($source.Length + 1)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        Copy-Item -LiteralPath $audio.FullName -Destination $target
    }
    # Publish only after a complete export. Retain no second copy of the large
    # binary assets in the logs directory on success.
    foreach ($file in $assets) {
        if (!(Test-Path -LiteralPath "$stage\$file" -PathType Leaf)) { throw "Missing baked asset $file in $stage" }
    }
    [void][IO.Directory]::CreateDirectory($bay)
    foreach ($item in Get-ChildItem -LiteralPath $stage -File -Recurse) {
        $target = Join-Path $bay $item.FullName.Substring($stage.Length + 1)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        Move-Item -LiteralPath $item.FullName -Destination $target -Force
    }
}

function Get-BaySdkRoot {
    if (!$PrepareSdk -and $env:UE_SDKS_ROOT) { return $env:UE_SDKS_ROOT }
    $helper = Join-Path $repo 'experiments\meridian\unreal'
    $sdk = Join-Path $helper 'Saved\SDK'
    $kit = Join-Path $sdk 'HostWin64\Win64\Windows Kits\NETFXSDK\4.6.2'
    if ((Test-Path -LiteralPath "$kit\Include\um\mscoree.h") -and (Test-Path -LiteralPath "$kit\lib\um\x64\mscoree.lib")) {
        return $sdk
    }
    if (!$PrepareSdk) {
        # Match UnrealBuildTool's system and per-user SDK lookup.
        foreach ($key in 'HKLM:\SOFTWARE','HKLM:\SOFTWARE\Wow6432Node','HKCU:\SOFTWARE','HKCU:\SOFTWARE\Wow6432Node') {
            $installed = Get-ItemProperty -Path "$key\Microsoft\Microsoft SDKs\NETFXSDK\*" -Name KitsInstallationFolder -ErrorAction SilentlyContinue
            if ($installed) { return }
        }
    }
    $cab = Join-Path $helper 'Saved\NetFX\sdk_tools462.cab'
    if (!(Test-Path -LiteralPath $cab)) {
        # A previous installation may already have the Microsoft cabinet.
        # PrepareSdk verifies its pinned hash and signature before extracting.
        $local = Join-Path $env:LOCALAPPDATA 'GameOSTools\sdk_tools462.cab'
        $meridian = Join-Path (Split-Path -Parent $repo) 'Meridian\unreal\Saved\NetFX\sdk_tools462.cab'
        foreach ($cached in $local,$meridian) {
            if (!(Test-Path -LiteralPath $cached -PathType Leaf)) { continue }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($cab))
            Copy-Item -LiteralPath $cached -Destination $cab
            break
        }
        if ($Offline -and !(Test-Path -LiteralPath $cab)) {
            throw 'Missing .NET Framework SDK. Set UE_SDKS_ROOT or run -PrepareSdk once without -Offline.'
        }
    }
    & "$helper\Tools\PrepareSdk.ps1" | Out-Host
    return $sdk
}

function Build-BayModule([string]$SdkRoot) {
    $original = $env:UE_SDKS_ROOT
    try {
        if ($SdkRoot) { $env:UE_SDKS_ROOT = $SdkRoot }
        $batch = Join-Path $engine 'Build\BatchFiles\Build.bat'
        $buildArgs = '/D /S /C ""{0}" PuffinBayEditor Win64 Development -Project="{1}" -WaitMutex -NoHotReloadFromIDE -NoUBA -MaxParallelActions=9"' -f $batch,$project
        Invoke-BayProcess 'Build' $env:ComSpec $buildArgs
    } finally {
        $env:UE_SDKS_ROOT = $original
    }
    $paintArgs = '"{0}" -run=BayPaint -unattended -nop4 -nosplash -NoLiveCoding -nullrhi -ddc=PuffinBay -NoCrashDialog -stdout -FullStdOutLogOutput' -f $project
    Invoke-BayProcess 'Paint' $editor $paintArgs
    if (!(Select-String -LiteralPath "$run\Paint.log" -Pattern 'Success - 0 error' -Quiet)) {
        throw "Material export did not finish. See $run\Paint.log"
    }
}

function Build-BayPackage([string]$SdkRoot) {
    $archive = Join-Path $run 'Package'
    $config = if ($Shipping) { 'Shipping' } else { 'Development' }
    $uat = Join-Path $engine 'Build\BatchFiles\RunUAT.bat'
    $uatArgs = '/D /S /C ""{0}" BuildCookRun -project="{1}" -target=PuffinBay -platform=Win64 -clientconfig={2} -nop4 -unattended -utf8output -skipbuildeditor -ddc=PuffinBay -ubtargs="-NoUBA -MaxParallelActions=9" -build -cook -map=/Engine/Maps/Entry -stage -pak -package -nodebuginfo -archive -archivedirectory="{3}""' -f $uat,$project,$config,$archive
    $original = $env:UE_SDKS_ROOT
    try {
        if ($SdkRoot) { $env:UE_SDKS_ROOT = $SdkRoot }
        Invoke-BayProcess 'Package' $env:ComSpec $uatArgs
    } finally {
        $env:UE_SDKS_ROOT = $original
    }
    $windows = Join-Path $archive 'Windows'
    $app = Join-Path $windows 'PuffinBay.exe'
    $runtime = Join-Path $windows 'PuffinBay\Binaries\Win64'
    $binary = if ($Shipping) { 'PuffinBay-Win64-Shipping.exe' } else { 'PuffinBay.exe' }
    foreach ($file in $app,"$runtime\$binary","$runtime\BayServices.dll","$runtime\puffin_desk.exe") {
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing packaged file $file" }
    }
    if (!(Get-ChildItem -LiteralPath "$windows\PuffinBay\Content\Paks" -File -Filter '*.pak')) {
        throw "No packaged content in $windows"
    }
    return $app
}

$assets = @(
    'Meshes.bin','Coast.bin','Island.json','Interface.png','catalog.json','Welcome\Tidepool.ogg',
    'Welcome\North Point.jpg','Welcome\South pier.jpg','Welcome\Welcome to Puffin Bay.mp4',
    'audio\songs\sprout.ogg','audio\art\sprout.png'
) + (0..5 | ForEach-Object { "miniatures$_.png" })
$required = @(
    "$bin\BayServices.dll", "$bin\puffin_desk.exe", "$bin\UnrealEditor-PuffinBay.dll", "$bin\UnrealEditor.modules",
    "$root\Content\Paint\Island.uasset", "$root\Content\Paint\Screen.uasset"
) + ($assets | ForEach-Object { Join-Path $bay $_ })
$refresh = !$PackagedGame -and ($Build -or $BuildOnly -or $PrepareSdk -or ($required | Where-Object { !(Test-Path -LiteralPath $_ -PathType Leaf) }))
if ($refresh -or $Package) { $sdkRoot = Get-BaySdkRoot }
if ($refresh) {
    Build-BayContent
    Build-BayModule $sdkRoot
    foreach ($file in $required) {
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing build product $file" }
    }
}
if (!$WindowsApps -and ($SetupWayland -or $refresh -or $Package)) {
    Invoke-BayProcess 'Wayland' 'node.exe' 'experiments\unreal\Tools\SetupWayland.mjs' $repo
}
if (($BuildOnly -or $SetupWayland) -and !$Package -and !$checks) { return }
if ($Package) {
    $PackagedGame = Build-BayPackage $sdkRoot
    if (!$checks) { return $PackagedGame }
    Write-Host "Standalone game at $PackagedGame"
}

$rhi = if ($DX11) { '-dx11' } else { '-dx12 -sm5' }
$line = '-game {2} -nosplash -NoLiveCoding -nop4 -ddc=PuffinBay -windowed -ResX={0} -ResY={1} -NoScreenMessages -trace=none' -f $Width,$Height,$rhi
$workingDirectory = $root
if ($PackagedGame) {
    $executable = (Resolve-Path -LiteralPath $PackagedGame).ProviderPath
    $workingDirectory = Split-Path -Parent $executable
    # This dual-CCD CPU was measured with one hardware thread per physical
    # core on the first CCD. Leave other CPUs and constrained processes alone.
    if (!$SystemScheduling -and [Environment]::ProcessorCount -eq 32) {
        $processor = Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -Name ProcessorNameString -ErrorAction SilentlyContinue
        if ($processor.ProcessorNameString -match '\bAMD Ryzen 9 9950X3D\b' -and
            [Diagnostics.Process]::GetCurrentProcess().ProcessorAffinity.ToInt64() -eq 4294967295) {
            $line += ' -processaffinityphysical=8'
        }
    }
    if ($checks) {
        # Capture stdout and the exit status from the game itself, bypassing
        # the Windows prerequisites launcher in the archive root.
        $executable = Join-Path $workingDirectory 'PuffinBay\Binaries\Win64\PuffinBay.exe'
        if (!(Test-Path -LiteralPath $executable -PathType Leaf)) { throw 'Pass the top-level PuffinBay.exe from a Development archive.' }
        $workingDirectory = Split-Path -Parent $executable
    }
} else {
    $executable = if ($checks) { $editor } else { "$engine\Binaries\Win64\UnrealEditor.exe" }
    $line = '"{0}" {1}' -f $project,$line
}
if ($Adapter -ge 0) { $line += " -graphicsadapter=$Adapter" }
if ($WindowsApps) { $line += ' -WindowsApps' }
if ($ResetWindows) { $line += ' --reset-windows' }
if (!$checks) {
    if ($CopyIsland) { & "$root\Tools\CopyIsland.ps1" }
    Start-Process -FilePath $executable -ArgumentList $line -WorkingDirectory $workingDirectory
    return
}
$line += ' -RenderOffscreen -forceres -unattended -NoCrashDialog -NoVSync -nosound -stdout -FullStdOutLogOutput -BayCapture="{0}"' -f $Capture
if ($TestWayland) {
    # Unreal requires an active seat to focus a private client. Benchmark
    # mode gives the offscreen viewport focus without claiming the OS mouse.
    $line += ' -benchmark -BayWaylandTest'
    Invoke-BayProcess 'WaylandGame' $executable $line $workingDirectory
    if (!(Select-String -LiteralPath "$run\WaylandGame.log" -SimpleMatch 'BAY WAYLAND PASS' -Quiet)) {
        throw "The desktop test didn't reach the final close check. See $run"
    }
    Write-Host "Wayland launcher, typing and window checks passed. Captures in $(Split-Path -Parent $Capture)"
    return
}
if ($Measure) { $line += ' -BayMeasure' } else { $line += ' -BayVerify' }
if ($Stress) { $line += ' -BayStress' }
if ($MediaTest) { $line += ' -BayMediaTest' }
Invoke-BayProcess 'Game' $executable $line $workingDirectory
. "$root\Tools\Results.ps1"
Read-BayUnrealResult "$run\Game.log" $Capture $Width $Height $Measure $Stress
if ($Package -and $Verify) {
    Set-Content -LiteralPath $verifiedRun -Value (Split-Path -Leaf $run) -Encoding Ascii
}
