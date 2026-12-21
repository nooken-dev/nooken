# Puffin Bay exterior

The island uses 24 original binary glTF meshes. The Godot project loads the baked assets directly. Blender is only needed to change or regenerate them.

## Regenerating the models

Run the baker from the repository root in a fresh background Blender process.

```powershell
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python scripts/scenery/bake.py
```

Append `-- house shop` to bake just those models. Append `-- --list` for all available targets. The headland also produces the foam mesh by ray casting its shoreline at tide height. Each model has its own random seed. A bake leaves unchanged binary files untouched.

The generator uses metres with +Y up and +Z facing the front. Blender rounds edges, triangulates the surfaces and bakes short-range ambient occlusion into linear vertex colors. Each object uses one draw surface. The first UV coordinate carries the material number divided by 32. Positive values in the second coordinate describe wind flex. A negative value marks the entrance door and all hardware that moves with it.

## Runtime contract

- Add an instance of `res://world/scenery/bay.gd` at the world origin and call `setup()` once. The parent owns the camera, sky and general lighting. Use `set_time(night)` with a value between zero and one to fade from day to night.
- The buildable area extends from (−19, −15) to (19, 15) on the XZ plane at Y = 0. The permanent landscape places no tall obstacles in that area.
- Pass world XZ coordinates to `can_walk(point)` and `ground_height(point)`. The walkable area includes the curved shore and south jetty. The central path continues along +Z to 28.63 m. The tide lies at Y = −0.83 m. The deck at Y = −0.377 m sits 0.453 m above it. The movement margin accounts for a player radius of 0.366 m.
- `res://world/scenery/pieces.gd` provides `make(kind, style)` for the house, shop, pear tree, fir, bush, flower patch, rock, fence, lamp and mailbox. The returned mesh shares its material with other objects of that style. Six palettes are available.
- Use `Pieces.set_open(node, amount)` for the house or shop. A value of zero closes the leaf. One rotates it 84 degrees into the recessed entrance. Pass either the returned mesh or its parent. The game owns the transition to the interior and all collision with placed items.
- The lighthouse island, boats, gulls and other offshore objects provide scenery. The walkable south jetty ends at the mooring.

## Isolated checks

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts/scenery/check.ps1
powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts/scenery/check.ps1 -Benchmark -Resolution 1600x960
```

The check copies the assets into an isolated Godot project under `target/scenery`. Use `-Godot` to override the path to the Godot 4.8 console executable. It checks the dry rectangle, shore heights against the rendered triangle mesh, pier clearances, palettes, door masks, boat positions and lantern switching.

The optional Vulkan test moves a camera around 185 placed objects with 4× MSAA. It records viewport GPU timings and CPU wall time over 330 rendered frames after 90 warmup frames. Measurements describe the exterior workload on the current machine. The full game adds its actors, UI, integrations and gameplay systems.
