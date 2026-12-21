# Build a throwaway GDExtension with the production GPU bridge and a
# synthetic source, without loading the island or capturing any windows.
param(
    [string] $Godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64.exe",
    [ValidateRange(0, 31)] [int] $GpuIndex = 0
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").Path
$lab = Join-Path $root "target/gpu-lab"
$project = Join-Path $lab "probe"
$Godot = (Resolve-Path -LiteralPath $Godot).Path
New-Item -ItemType Directory -Force -Path "$project/.godot" | Out-Null
@'
[package]
name = "gameos_gpu_lab"
version = "0.0.0"
edition = "2024"

[lib]
path = "../../scripts/desktop/gpu-probe/lib.rs"
crate-type = ["cdylib"]

[dependencies]
godot = {version="=0.5.6",default-features=false,features=["api-4-7"]}
windows = {version="=0.62.2",features=["Win32_Foundation","Win32_Security","Win32_Graphics_Direct3D11","Win32_Graphics_Direct3D12","Win32_Graphics_Dxgi_Common","Win32_Graphics_Dxgi","Win32_Graphics_Direct3D","Win32_Graphics_Direct3D_Fxc"]}

[profile.dev]
debug=0
'@ | Set-Content -LiteralPath "$lab/Cargo.toml" -Encoding ASCII

cargo build --manifest-path "$lab/Cargo.toml" --target-dir "$lab/target"
if ($LASTEXITCODE -ne 0) { throw "GPU probe build failed" }
Copy-Item -LiteralPath "$lab/target/debug/gameos_gpu_lab.dll" -Destination $project -Force
Copy-Item -LiteralPath "$PSScriptRoot/check.gd" -Destination $project -Force

@'
config_version=5
[application]
config/name="GameOSGPUProbe"
config/features=PackedStringArray("4.8", "Forward Plus")
boot_splash/show_image=false
[display]
window/size/viewport_width=192
window/size/viewport_height=128
window/size/always_on_top=false
window/size/no_focus=true
window/vsync/vsync_mode=0
[rendering]
renderer/rendering_method="forward_plus"
'@ | Set-Content -LiteralPath "$project/project.godot" -Encoding ASCII
@'
[configuration]
entry_symbol="gdext_rust_init"
compatibility_minimum="4.7"
reloadable=false
[libraries]
windows.x86_64 = "res://gameos_gpu_lab.dll"
'@ | Set-Content -LiteralPath "$project/gameos_gpu_lab.gdextension" -Encoding ASCII
"res://gameos_gpu_lab.gdextension" | Set-Content -LiteralPath "$project/.godot/extension_list.cfg" -Encoding ASCII

foreach ($driver in "d3d12", "vulkan") {
    $log = "$lab/gpu-$driver-$GpuIndex"
    $options = "--audio-driver Dummy --rendering-driver $driver --script check.gd --position -3000,-2000 --resolution 192x128 --quit-after 1500"
    $expected = "GPU_PROBE_PASS"
    if ($driver -eq "vulkan") {
        $options += " -- --reject"
        $expected = "GPU_PROBE_REJECTED"
    } else {
        $options += " --gpu-index $GpuIndex"
    }
    $proc = Start-Process -FilePath $Godot -WindowStyle Hidden -WorkingDirectory $project -PassThru `
        -ArgumentList $options -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err"
    # Open the handle before exit so Windows PowerShell can retrieve the code.
    $null = $proc.Handle
    if (-not $proc.WaitForExit(90000)) {
        $proc.Kill()
        throw "GPU probe timed out"
    }
    $proc.WaitForExit()
    Get-Content -LiteralPath "$log.out", "$log.err"
    if ($proc.ExitCode -ne 0 -or
        (Select-String -LiteralPath "$log.err" -Pattern "ERROR|leaked|panicked") -or
        -not (Select-String -LiteralPath "$log.out" -Pattern $expected)) {
        throw "GPU probe failed ($driver)"
    }
}
