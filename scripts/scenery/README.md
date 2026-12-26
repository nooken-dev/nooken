# Landside exterior

The [25 editable Blender masters and exporter](../../assets/scenery/README.md)
supersede the procedural bakers in this folder. Running `bake.py` would overwrite
the current GLBs with the older generated models. Use the masters for all edits,
including the waterline. Godot loads the exported GLBs directly.

Edit the [island coast and spring](../../assets/coast/README.md) in Blender.
The meadow mesh supplies the height samples for walking and shore placement.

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
