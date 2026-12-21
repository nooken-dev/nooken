[CmdletBinding()]
param(
    [string]$Godot = (Join-Path $env:LOCALAPPDATA 'GameOSTools/Godot_v4.8-stable_win64_console.exe'),
    [switch]$Benchmark,
    [ValidatePattern('^\d+x\d+$')]
    [string]$Resolution = '1600x960'
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$source = Join-Path $project 'game'
$fixture = Join-Path $project 'target/scenery'
$assets = Join-Path $fixture 'world/scenery'
$config = Join-Path $fixture 'project.godot'

if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw "Pass -Godot with a path to the Godot 4.8 console executable."
}

New-Item -ItemType Directory -Force -Path $assets | Out-Null
if (-not (Test-Path -LiteralPath $config)) {
    $text = @"
config_version=5

[application]
config/name="Puffin Bay Scenery Check"
config/features=PackedStringArray("4.8", "Forward Plus")
config/use_custom_user_dir=true
config/custom_user_dir_name="GameOS/Scenery Test"
boot_splash/show_image=false

[display]
window/vsync/vsync_mode=0
window/dpi/allow_hidpi=true

[rendering]
renderer/rendering_method="forward_plus"
rendering_device/driver.windows="vulkan"
anti_aliasing/quality/msaa_3d=2
lights_and_shadows/directional_shadow/size=4096
lights_and_shadows/directional_shadow/soft_shadow_filter_quality=3
environment/ssao/quality=2
environment/ssao/half_size=true
"@
    [System.IO.File]::WriteAllText($config, $text, [System.Text.UTF8Encoding]::new($false))
}
# The terrain also shares regional palettes, garden materials and the weather
# surface include. Keep this small fixture independent of the native bridge.
foreach ($folder in 'world/scenery', 'world/regions', 'world/weather', 'features/garden') {
    $directory = Join-Path $source $folder
    $target = Join-Path $fixture $folder
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach ($asset in Get-ChildItem -LiteralPath $directory -File) {
        if ($folder -eq 'world/weather' -and $asset.Name -notlike 'surface.gdshaderinc*') { continue }
        if ($folder -eq 'features/garden' -and $asset.Name -notlike 'garden.gd*') { continue }
        $dest = Join-Path $target $asset.Name
        if (-not (Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).LastWriteTimeUtc -ne $asset.LastWriteTimeUtc) {
            Copy-Item -LiteralPath $asset.FullName -Destination $dest
        }
    }
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'check.gd') -Destination $fixture

$editorLog = Join-Path $fixture 'check-import.log'
& $Godot --path $fixture --headless --import --log-file $editorLog > $null
if ($LASTEXITCODE -ne 0) {
    throw "Scenery import failed. See $editorLog"
}

$options = @('--path', $fixture, '--log-file', (Join-Path $fixture 'check.log'), '--script', 'res://check.gd')
if ($Benchmark) {
    $options += @('--position', '4740,150', '--resolution', $Resolution, '--disable-vsync', '--audio-driver', 'Dummy', '--', 'benchmark')
} else {
    $options += '--headless'
}
& $Godot @options
if ($LASTEXITCODE -ne 0) {
    throw "Scenery checks exited with code $LASTEXITCODE."
}
