# Pattern assets and checks

Previously customized decor stores its artwork in a `pattern` dictionary with exactly three strings. A name has 1–40 characters. The palette contains sixteen consecutive six-digit RGB hex colours. `pixels` holds 24 rows of 24 hex indices, from the top left. Both hex fields use lowercase. A pattern can travel with an item without the original photo or a library entry.

The three frames share the island’s six furniture stains. Each model has one static Blender mesh and one reusable print panel. The banner's cloth motion lives in the vertex shader. It has no CPU animation loop. The pocket icons use a small transparent atlas and an exact copy of the stitches, cached for up to 48 designs.

## Reproduce the assets

Use the [editable Blender masters and exporter](../../assets/garden/README.md) for changes. They supersede the procedural `bake.py` in this directory. Running the old baker can overwrite the edited models.

The instructions below use PowerShell from the repository root. The local Godot executable is the same one used for native island tests. Start with a built game. All renders and imports here use a copy under `target/patterns/island`.

```powershell
$project = Join-Path $PWD 'target/patterns/island'
$godot = Join-Path $env:LOCALAPPDATA 'GameOSTools/Godot_v4.8-stable_win64_console.exe'
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/garden/export.py -- --check
New-Item -ItemType Directory -Path $project -Force | Out-Null
robocopy game $project /E /R:2 /W:1 /XD .godot | Out-Null
if ($LASTEXITCODE -gt 7) { throw 'Scratch copy failed' }
Copy-Item scripts/patterns/*.gd $project -Force
& $godot --headless --path $project --import
& $godot --path $project --position 4300,200 --audio-driver Dummy --script res://frames.gd
& $godot --headless --path $project --import
& $godot --path $project --position 4300,200 --audio-driver Dummy --script res://frames.gd -- check
```

The Blender check compares all three collections. The frame renderer uses the aperture rectangles in `kit.gd`. A changed aperture needs a refreshed atlas. The check compares all pixels of 90 different prints after compositing and verifies the cache bound.

## Test the desktop game

```powershell
$native = @('--path', $project, '--position', '4300,200', '--audio-driver', 'Dummy', '--disable-vsync')
& $godot @native --resolution 1600x960 --script res://check.gd -- bench
& $godot @native --resolution 1600x960 --script res://qa/patterns_test.gd
& $godot @native --resolution 1000x654 --script res://qa/patterns_test.gd
```

The stage check renders all three models on a new island. The optional benchmark measures median and p95 over two passes per load at the chosen resolution and records `timing.json`. The compatibility check verifies saved designs and inventory thumbnails using an isolated profile. Captures and profiles stay under `target/patterns`.
