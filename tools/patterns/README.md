# Pattern assets and checks

Player instructions live in [Patterns.md](../../docs/Patterns.md). The editor owns local drafts and a library in the profile's `patterns.json`. An object carries its own `pattern` dictionary with exactly three strings. A name has 1–40 characters. The palette contains sixteen consecutive six-digit RGB hex colours. `pixels` holds 24 rows of 24 hex indices, from the top left. Both hex fields use lowercase. A pattern can travel with an item without the original photo or a library entry.

The three frames share the island’s six furniture stains. Each model has one static Blender mesh and one reusable print panel. The banner's cloth motion lives in the vertex shader. It has no CPU animation loop. The 3D editor preview redraws the rug and sign only on changes. The pocket icons use a small transparent atlas and an exact copy of the stitches, cached for up to 48 designs.

## Reproduce the assets

The instructions below use PowerShell from the repository root. The local Godot executable is the same one used for native island tests. Start with a built game. All renders and imports here use a copy under `target/patterns/island`.

```powershell
$project = Join-Path $PWD 'target/patterns/island'
$godot = Join-Path $env:LOCALAPPDATA 'GameOSTools/Godot_v4.8-stable_win64_console.exe'
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
New-Item -ItemType Directory -Path $project -Force | Out-Null
robocopy island $project /E /XO /R:2 /W:1 /XD .godot/editor | Out-Null
if ($LASTEXITCODE -gt 7) { throw 'Scratch copy failed' }
Copy-Item tools/patterns/*.gd $project -Force
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/patterns/bake.py -- --scratch
& $godot --headless --path $project --import
& $godot --path $project --position 4300,200 --audio-driver Dummy --script res://frames.gd
& $godot --headless --path $project --import
& $godot --path $project --position 4300,200 --audio-driver Dummy --script res://frames.gd -- check
```

The Blender script accepts optional names after `--scratch` to rebuild individual pieces. Without that flag it writes directly into `island/patterns`. The frame renderer uses the aperture rectangles in `kit.gd`. A changed aperture needs a refreshed atlas. The check compares all pixels of 90 different prints after compositing and verifies the cache bound.

## Test the desktop game

```powershell
$native = @('--path', $project, '--position', '4300,200', '--audio-driver', 'Dummy', '--disable-vsync')
& $godot @native --resolution 1600x960 --script res://check.gd -- bench
& $godot --path $project --headless --script res://photo_bench.gd
& $godot @native --resolution 1600x960 --script res://qa/patterns_test.gd
& $godot @native --resolution 1600x960 --script res://qa/patterns_test.gd -- restore
& $godot @native --resolution 1000x654 --script res://qa/patterns_test.gd -- compact
& $godot @native --resolution 1000x654 --script res://qa/patterns_test.gd -- compact restore
```

The stage check renders all three models on a new island. The optional benchmark measures median and p95 over two passes per load at the chosen resolution and records `timing.json`. The image benchmark only uses the shipped North Point photo. The editor checks exercise the actual app, the Rust bridge and PNG delivery. Each first pass creates its own profile, then the matching restore pass opens that exact profile. Captures and profiles stay under `target/patterns`.
