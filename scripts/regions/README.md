# Island scenery and water

A single walkable coast serves all five landscapes. `res://world/scenery/bay.gd` owns the bay, and `set_region(id)` swaps the offshore architecture and foliage palette. The valid styles are `bay`, `coral`, `alpine`, `autumn` and `mist`. The weather node applies the current palette to the sky during relighting. In rooms, wildlife and weather are suspended.

`Region.landmark(id)` returns a standalone mesh, facing +Z, for an isolated 3D preview. The in-game island selector uses 420×260 native renders from `res://world/regions/previews/<id>.jpg`.

## Rebuild the scenery

The game loads the supplied GLB files directly. Edit the [Blender masters](../../assets/regions/README.md) and export the affected models from the repository root. The earlier procedural `bake.py` predates the artist edits and would overwrite them.

```powershell
$blender = "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe"
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/regions/export.py -- coral coral_cay coral_foam
```

Each main island has a separate foam mesh. Fit that strip to its waterline when changing the coast. Review the distant island variant alongside the landmark. Use `-- --check` in place of the model list to verify every region and stream export without writing files.

## Isolated captures and tests

Use a working copy with the Rust extension built and present in `game/bin`. The scripts keep profiles, screenshots and reports under `target/regions`. Run the following from the repository root in PowerShell.

```powershell
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$scratch = "target/regions/island"
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
& robocopy game $scratch /E /XD .godot /R:2 /W:1 /NFL /NDL /NJH /NJS /NP
if ($LASTEXITCODE -gt 7) { throw "Copy failed with exit code $LASTEXITCODE" }
Copy-Item -Path scripts/regions/*.gd -Destination $scratch
& $godot --path $scratch --headless --import
$render = @("--path", $scratch, "--position", "4300,200", "--audio-driver", "Dummy", "--disable-vsync")
& $godot @render --resolution 1120x672 --script res://check.gd -- gallery village gardens shore night snow rain travel
& $godot @render --resolution 960x576 --script res://water_test.gd -- gallery
& $godot @render --resolution 1600x960 --script res://water_test.gd -- bench
```

The first check samples the entire build area and shoreline, then travels through Rust-validated islands and rooms. It checks that habitat, weather shelter, path tiles, reflections and sky follow the active location. `water_test.gd` renders comparison pairs or measures the reflection branch. For each view, the benchmark alternates disabled, enabled, enabled and disabled passes. Each pass discards 84 warm-up frames and measures 270 frames. `target/regions/water_times.json` records viewport GPU time, frame intervals, draw calls and renderer details. The stage includes player props and wildlife. There are no desktop app windows in these measurements.

## Refresh reflected scenery and selection cards

The water shader projects a reflected camera ray into a small precomputed view of each landmark, jetty or boat. The atlas contains premultiplied colour, coverage, surface depth and lamp intensity. Waves, daylight, precipitation and camera position affect the result at runtime. This keeps the original ocean draw call. It approximates depth from one direction and fades at grazing angles. Moving characters, gondolas and user-placed objects are outside these projections.

After changing a reflected mesh, regenerate the atlas against the imported scratch copy, inspect the new renders and copy the reviewed assets into the project.

```powershell
& $godot --path $scratch --headless --script res://reflections.gd
Copy-Item target/regions/reflection_atlas.res "$scratch/world/regions/"
& $godot @render --resolution 960x576 --script res://water_test.gd -- gallery
& $godot @render --resolution 420x260 --script res://cards.gd
```

The atlas output is `target/regions/reflection_atlas.res`. Its game destination is `game/world/regions/reflection_atlas.res`. The five cards go from `target/regions/previews` to `game/world/regions/previews`. Each card uses a fresh profile with the player, placed objects, paths and interface hidden.
