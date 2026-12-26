# Interiors collection

The ten Blender sources produce wall fittings and studio furniture for Landside. All six styles use the same colour swatches as the original studio pieces. Each piece uses a single imported mesh and draw surface. The calendar also has one shared surface for the date. Every mesh is measured in metres with +Y up and +Z facing the room.

## Placement

- Merge the contents of `catalog.json` into the native catalog and route `Interiors.IDS` through `Interiors.make(kind, style)`. The script is `res://features/interiors/interiors.gd`.
- The five entries in `Interiors.WALL_IDS` hang on the existing wall panels. Their mounting origin is at local z = ±0.131 m in panel space. Orient toward the viewer on the chosen side. The solid mounts reach back to the plaster. For selection, set `box.position.z = -0.076` in the prop’s own local coordinates and keep the catalog dimensions. Mounted pairs on opposite sides or at disjoint heights can coexist.
- Use the usual seat pose for `desk_chair`, facing +Z at local (0, 0.15, 0.07). The desktop and table top are clear all the way across at y = 0.86 m and 0.49 m respectively. Use the regular surface mounting and floor shadows.
- `workbench`, `tea_table` and `book_divider` have independent storage capacities. Each has one animated drawer and a visible tab for each of the first five stored items. Keep the normal storage page as the complete list.

## Hooks

- `Interiors.set_time(night)` takes the island lighting fraction. `Interiors.tick()` once a second uses local system time, independent of the lighting preference. All clocks share the angles computed for that tick. The date sheet uses the game’s Nunito font. Its atlas is created on the first calendar, and the quads are rebuilt only on a date change. No additional viewport is needed.
- `Interiors.set_lit(node, enabled)` changes both the luminous glass and local point light. The sconce defaults to on.
- `Interiors.set_open(node, amount)` slides the drawer from 0 to 1 for any kind in `Interiors.DRAWERS`. `Interiors.set_contents(node, db.inside(id).size())` controls its tabs. Empty drawers start with no tabs.
- `Interiors.set_swivel(node, radians)` turns the chair’s upper assembly relative to its stationary castors. The ordinary seat pose uses angle 0.
- These hooks accept the exact node returned from `make`. They still work after the stage renames it.

## Asset check

Use the [editable Blender masters and exporter](../../assets/garden/README.md) for changes. They supersede the procedural `bake.py` in this directory. Running the old baker can overwrite the edited models.

Run from the repository root with Blender 5.2.3 and Godot 4.8. The Blender check compares all three collections. This isolated copy keeps the live Rust library available to the game.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python assets/garden/export.py -- --check
$godot = "$env:LOCALAPPDATA/GameOSTools/Godot_v4.8-stable_win64_console.exe"
$test = 'target/interiors/island'
New-Item -ItemType Directory -Path $test -Force | Out-Null
robocopy game $test /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP /XD .godot
if ($LASTEXITCODE -gt 7) { throw "Copy failed" }
Copy-Item scripts/interiors/check.gd "$test/check.gd"
Copy-Item scripts/interiors/catalog.json "$test/interiors_catalog.json"
& $godot --path $test --headless --import
& $godot --path $test --position 4300,200 --audio-driver Dummy --resolution 1600x960 --script res://check.gd -- all studio
```

For quick checks, run `--headless --script res://check.gd` without image arguments. This verifies the six styles, bounds, tabletop heights, chair intersections in sit/work poses, drawer slots, lighting and calendar text. To capture a single prop, pass its id instead of `all studio`. The complete run also compares empty and loaded drawers, the sconce switch, and a clock and calendar date change across leap day. Captures land in `target/interiors`.
