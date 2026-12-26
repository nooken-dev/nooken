# Garden collection

The twelve source meshes are original Blender builds. Each model imports as a single surface. All copies share the same mesh and one of six palette materials. Vertex colors carry lighting and pigment. The shader reads the material tag from UV.x and the motion mask from UV.y. It animates the three koi, ripples, waterfall, splashes, petals, foliage and sails without a script per prop.

## Integration

- Merge `catalog.json` into `platform/bridge/catalog.json`. The patch uses metres with sizes in width, depth, height order. Coordinates are Y up and the front is +Z.
- Use `const Garden = preload("res://features/garden/garden.gd")` and `Garden.make(kind, style)` for `kind in Garden.IDS`. The returned `MeshInstance3D` owns its `Contact` shadows and optional `Light`. Include these ids in `Props.OUTDOOR` to suppress duplicate shadows.
- Call `Garden.set_time(night)` on a lighting change. It accepts 0 at noon through 1 at night. Use `Garden.night(node, fraction)` for an isolated preview and `Garden.night(node, -1.)` to rejoin the island.
- Treat `rose_arch` like `arch` in Rust, with two posts at x = ±0.849 m. The central opening is clear. `hedge` and `rose_arch` align to the two-metre wall grid. `stepping_stones` is a narrow walking path along Z. `tulips` and `sunflowers` are walkable.
- Use an enlarged pick box for the `cherry_tree` and `parasol` canopies. Only the trunk and parasol stem obstruct movement. Keep the usual seat transform for `garden_bench` at (0, 0.15, 0.07) in bench space. The seat faces +Z. The pond and windmill are animated scenery.

## Rebuild and check

Use the [editable Blender masters and exporter](../../assets/garden/README.md) for changes. They supersede the procedural `bake.py` in this directory. Running the old baker can overwrite the edited models.

Run the following PowerShell commands from the repository root with Blender 5.2.3 and the local Godot 4.8 console binary. The Blender check compares all three collections. The rendering check uses a disposable copy.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/garden/export.py -- --check
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$test = 'target/garden/island'
New-Item -ItemType Directory -Path $test -Force | Out-Null
robocopy game $test /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP /XD .godot
if ($LASTEXITCODE -gt 7) { throw "Copy failed" }
Copy-Item scripts/garden/check.gd "$test/check.gd"
Copy-Item scripts/garden/catalog.json "$test/garden_catalog.json"
& $godot --path $test --headless --import
& $godot --path $test --position 4300,200 --audio-driver Dummy --resolution 1600x960 --script res://check.gd -- gallery all
```

Pass individual ids instead of `all` to capture selected models, or use `--headless --script res://check.gd` without capture arguments for the geometry, pose and materials checks alone. Full rendering saves the gallery and detail images in `target/garden`.
