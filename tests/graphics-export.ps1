# Export the same rendered QA driver with either staged Windows project.
# Keep imported assets and the QA-only main loop in a disposable output.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][string]$Output,
    [string]$Driver,
    [string]$Bridge,
    [string]$Godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64.exe"
)
$ErrorActionPreference = 'Stop'
$Project = (Resolve-Path -LiteralPath $Project).Path
$Godot = (Resolve-Path -LiteralPath $Godot).Path
if (!$Driver) { $Driver = "$PSScriptRoot/game/graphics_performance.gd" }
$Driver = (Resolve-Path -LiteralPath $Driver).Path
if (!$Bridge) {
    $target = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { "$Project/../target" }
    $Bridge = "$target/release/gameos_bridge.dll"
}
$Bridge = (Resolve-Path -LiteralPath $Bridge).Path
$suite = Split-Path -Parent $Driver
foreach ($file in "$Project/project.godot","$Project/bin/gameos_bridge.dll","$Project/nooken-tutorial.zip",
        "$suite/ui_test.gd","$suite/performance_stress.gd") {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing staged input: $file" }
}

$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
foreach ($tree in $Project,(Split-Path -Parent $PSScriptRoot)) {
    if (($Output + '\').StartsWith($tree + '\',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose an empty directory outside the project and this checkout.'
    }
}
if (Test-Path -LiteralPath $Output) {
    if (Get-ChildItem -Force -LiteralPath $Output) { throw 'The output must be empty.' }
} else { New-Item -ItemType Directory -Path $Output | Out-Null }

$stage = "$Output/project"
robocopy.exe $Project $stage /E /XJ /R:1 /W:1 /XD .godot .git qa /XF *.local.toml /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Failed to copy staged game ($LASTEXITCODE)" }
Copy-Item -LiteralPath $Bridge -Destination "$stage/bin/gameos_bridge.release.dll"
Copy-Item -LiteralPath "$stage/nooken-tutorial.zip" -Destination $Output
Copy-Item -LiteralPath "$stage/bin/nooken_desk.exe" -Destination $Output

# A named SceneTree runs the original QA script, including its normal lifecycle.
# Only these three test scripts enter the export. No game source is rewritten.
$utf8 = [Text.UTF8Encoding]::new($false)
New-Item -ItemType Directory -Path "$stage/qa" | Out-Null
Copy-Item -LiteralPath "$suite/ui_test.gd","$suite/performance_stress.gd" -Destination "$stage/qa"
[IO.File]::WriteAllText("$stage/qa/benchmark.gd","class_name GraphicsBenchmark`n" + [IO.File]::ReadAllText($Driver),$utf8)
[IO.File]::WriteAllText("$stage/qa/empty.tscn","[gd_scene format=3]`n[node name=`"Benchmark`" type=`"Node`"]`n",$utf8)
$projectFile = "$stage/project.godot"
$main = 'run/main_scene="res://world.tscn"'
$config = [IO.File]::ReadAllText($projectFile)
if (!$config.Contains($main)) { throw 'This is not a standard Nooken player project.' }
$config = $config.Replace($main, "run/main_loop_type=`"GraphicsBenchmark`"`nrun/main_scene=`"res://qa/empty.tscn`"")
[IO.File]::WriteAllText($projectFile,$config,$utf8)
$presets = "$stage/export_presets.cfg"
[IO.File]::WriteAllText($presets,[IO.File]::ReadAllText($presets).Replace('qa/*,',''),$utf8)

foreach ($step in 'import','export') {
    $log = "$Output/$step.log"
    $flags = "--headless --path `"$stage`" --log-file `"$log`""
    if ($step -eq 'import') { $flags += ' --import' }
    else { $flags += " --export-release `"Windows Desktop`" `"$Output/Nooken.exe`"" }
    $process = Start-Process -FilePath $Godot -ArgumentList $flags -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode -or (Select-String -LiteralPath $log -Pattern '^(SCRIPT |SHADER |USER )?ERROR:')) {
        throw "$step failed. See $log"
    }
}
Write-Output "Graphics benchmark exported to $Output/Nooken.exe"
