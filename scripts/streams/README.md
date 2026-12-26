# Garden streams and wildflower beds

In Builder, open Garden and choose Stream or Meadow. Drag a channel across open ground or fill a larger area. Side-by-side and diagonal brush strokes join. To cross a channel, paint stepping stones or a timber section over its water. Timber E–W runs along the X axis. Timber N–S runs along Z. Continue an aligned garden path to the end of the crossing to join it flush. The water is also shallow enough to walk through directly.

The two exterior paint kinds use the normal island tile save and history. Each occupied cell stores one kind and one style. Painting a crossing replaces the pigment for that cell and inherits the colour of nearby water. The eraser clears that tile. Undo restores the earlier paint.

| Style | Water | Meadow |
| --- | --- | --- |
| 0 | Brook | Moss |
| 1 | Lagoon | Clover |
| 2 | Jade with occasional flowering lily pads | Daisies |
| 3 | Stepping stones | Buttercups |
| 4 | Timber E–W | Poppies |
| 5 | Timber N–S | Lavender |

## Rendering

The floor passes its merged outdoor tile map, including live brush previews, to `streams.rebuild`. The function returns the ordinary inlay tiles and keeps only the outdoor landscaping cells. Inside a house it removes the outdoor effects. The natural coast, the ground mesh and the build limits stay fixed.

`currents.gd` stores a connected flow field and pigment map in a 42×34 texture. Eight-way distances establish a deterministic current. Flow is an animated approximation, so a closed pool can also have moving surface ripples. The ground shader interpolates the four nearest painted cell centres, rounds corners and connects diagonals, adds gravel, foam, glints and wet banks, then blends adjacent colours. The ripple timer runs only after a wet footfall. Crossing height follows the small raised stone or board under the player.

The eleven Blender models share one material. The renderer groups repeated props in MultiMesh batches. Above 137 instances of one design, it divides that design into 8 m plots for view culling. Stone and deck contacts are shaded directly into the water surface.

## Rebuild and verify

The GLBs ship with the game. Edit the [Blender masters](../../assets/regions/README.md) and export the affected models from the repository root. The earlier procedural `bake.py` predates the artist edits and would overwrite them.

```powershell
$blender = "C:/Program Files/Blender Foundation/Blender 5.2/blender.exe"
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/regions/export.py -- deck steps
```

Replace `deck steps` with the names you edited. Use `-- --check` in place of the model list to verify every region and stream export without writing files. The fixture requires the Rust extension in `game/bin`.

```powershell
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$scratch = "target/streams/island"
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
& robocopy island $scratch /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP
if ($LASTEXITCODE -gt 7) { throw "Project copy failed with exit code $LASTEXITCODE" }
Copy-Item scripts/streams/check.gd $scratch
& $godot --path $scratch --headless --import
& $godot --path $scratch --position 4300,200 --audio-driver Dummy --resolution 1600x960 --disable-vsync --script res://check.gd -- gallery bench
```

The check creates a private profile in `target/streams`. It exercises the actual Stage, Rust validation, brush previews, undo/redo, travel, indoor floors, weather, footsteps, all 256 local adjacency combinations and save restoration. Use `gallery` for screenshots and `bench` for frame timings in `target/streams/timing.json`. With both options, the benchmark uses the same furnished cottage garden as the photographs, then fills all 1,140 buildable cells for each stress test. Every measurement includes 64 warm-up frames and 175 samples per pass, alternating off, on, on and off. The timings describe the rendered game world with the UI closed.
