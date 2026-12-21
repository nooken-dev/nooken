# Puffin Bay weather

The Stage owns one weather node. Add it after Stage construction, call setup(stage), and call relight() after the normal light pass on time changes. set_weather() accepts Clear, Rain, or Snow. The selected weather survives entering rooms. Clear and rooms stop audio, stop processing, remove fog and colour changes, and hide both instanced fields.

The rendering code uses a 48 m wide, 256 × 256 world-space coverage texture. Red encodes obstacle height, green controls dry ground, blue suppresses impacts, and alpha identifies cutaway roof tiles. Uncovered cells must be transparent black. Godot’s named transparent colour has white RGB. The layout raster only refreshes when a shelter or obstacle has changed. A hidden joined roof still intercepts precipitation. The camera follows a 34 m field, with wrapping confined to its faded boundary. Rain and snow are depth-tested world geometry. Each ground splash uses the same seed and time as an actual raindrop.

The two Ogg loops are original, procedurally synthesized stereo recordings. Regenerate with the existing audio environment using `target/audio/env/Scripts/python.exe -B scripts/weather/showers.py`. The sources use the audio tools in this repository. The in-game Ambience level controls both loops.

## Isolated render tests

Use a copied project with an imported Godot asset cache and the Rust bridge DLL. From the repository root in PowerShell, run

```powershell
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
New-Item -ItemType Directory -Force target/weather/island | Out-Null
robocopy island target/weather/island /E /R:2 /W:1 /XD .godot/editor | Out-Null
if ($LASTEXITCODE -gt 7) { throw "Project copy failed" }
Copy-Item scripts/weather/check.gd target/weather/island/check.gd -Force
& $godot --path target/weather/island --headless --import
& $godot --path target/weather/island --position 4300,200 --audio-driver Dummy --disable-vsync --resolution 1600x960 --script res://check.gd -- bench gallery check
& $godot --path target/weather/island --position 4300,200 --audio-driver Dummy --resolution 1120x672 --script res://check.gd -- restore check
```

The runner refuses to use a project outside target/weather. It creates independent profiles and only drives game APIs. Tests include Rust-validated construction of a 3 × 3 roof, render hash comparisons over a neutral plane while the roof is cut away and after removing it, moving particles, canvas isolation, room changes, and restored weather settings. The uncapped benchmark measures the real seeded Stage alone without application menus. Each mode gets two 180-frame passes after 78 warmup frames per pass. Timing output is hardware- and workload-dependent. Add q0 or q3 to select the other end of the quality range.
