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
if (-not (Test-Path -LiteralPath $config) -or -not (Select-String -LiteralPath $config -Pattern '^nooken_wind_heading=' -Quiet)) {
    $text = @"
config_version=5

[application]
config/name="Nooken Scenery Check"
config/features=PackedStringArray("4.8", "Forward Plus")
config/use_custom_user_dir=true
config/custom_user_dir_name="GameOS/Scenery Test"
boot_splash/show_image=false

[display]
window/vsync/vsync_mode=0
window/dpi/allow_hidpi=true

[shader_globals]
nooken_bloom_emission={"type": "float", "value": 0.0}
nooken_wind_heading={"type": "vec2", "value": Vector2(1, 0)}
nooken_vertex_wind={"type": "float", "value": 1.0}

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
# Include the authored coast and mist, shared shaders and the region script's
# localization and configuration dependencies. Keep native bridges out of QA.
$files = @(
    'world/scenery/*', 'world/scenery/coast/*', 'world/scenery/effects/*',
    'world/regions/*', 'world/ecology/flight_path.gd*', 'world/weather/surface.gdshaderinc*',
    'features/garden/garden.gd*', 'features/garden/garden_vertex.gdshaderinc*',
    'assets/shaders/scenery_lighting.gdshaderinc*', 'assets/shaders/paint_noise.gdshaderinc*',
    'assets/shaders/material_effects.gdshaderinc*', 'assets/shaders/ground_detail.gdshaderinc*',
    'assets/shaders/paint_material.gd*',
    'config/game_config.gd*',
    'config/palette_names.gd*', 'desktop/platform.gd*', 'plugins/host/startup_choices.gd*',
    'localization/*', 'assets/art/fonts/NotoSansSC.woff2*', 'config.d/*.toml'
)
Copy-Item -LiteralPath (Join-Path $source 'game.toml') -Destination $fixture
foreach ($pattern in $files) {
    $folder = Split-Path -Parent $pattern
    $filter = Split-Path -Leaf $pattern
    $directory = Join-Path $source $folder
    $target = Join-Path $fixture $folder
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach ($asset in Get-ChildItem -LiteralPath $directory -File -Filter $filter) {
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

$coastTest = Join-Path $project 'tests/game/grass_coast_test.gd'
& $Godot --path $fixture --headless --log-file (Join-Path $fixture 'grass-coast.log') --script $coastTest
if ($LASTEXITCODE -ne 0) {
    throw "Grass coast checks exited with code $LASTEXITCODE."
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
