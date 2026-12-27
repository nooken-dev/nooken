# Garden, interiors and pattern frames

Edit the matching `.blend` in Blender 5.2.3 LTS. Each catalog entry has one game mesh, named vertex groups, a camera and two studio lights. The [garden](../../scripts/garden/catalog.json), [interiors](../../scripts/interiors/catalog.json) and [patterns](../../scripts/patterns/catalog.json) catalogs map asset names to `game/features/<collection>/<name>.glb`. Sizes are in metres, ordered by width, depth and height. Blender uses Z up. The game uses Y up and +Z forward.

## Edit

[`bramble_stool.blend`](bramble_stool.blend) is the portable perch for Bramble. Keep the back open for the moving tail. The 0.264 m cushion height supports the four paws when the stool unfolds at 0.812 scale. Export with `assets/garden/export.py -- bramble_stool`.

- Keep the object name, origin and single `BayPigment` surface. Apply transforms and modifiers, triangulate faces and keep split vertices at sharp normals, paint boundaries and motion seams.
- Paint linear point colors in `COLOR_0`. F12 renders the separate `Harbour preview` tint. Check runtime dyes, dates, pond effects and player prints in Godot.
- The exporter writes `Finish / 32` to U and `Motion` to V from the point attributes. The reference UV layer displays V as `1 - Motion`. Keep one finish per triangle and preserve fractional wind weights and effect phases.
- In the [garden shader](../../game/features/garden/garden_vertex.gdshaderinc), negative motion turns the sails. Finishes 24–26 drive the waterfall, spray and falling petals. In the [interiors shader](../../game/features/interiors/interiors.gdshader), motion values `-1` through `-3` rotate hands, `-4` and `-5` slide drawers, `-6` swivels the chair and `-7` through `-16` move the file tabs.

## Print panels

Edit the three fitted surfaces in `panels.blend`. Keep each object's name and local origin.
The scene offsets separate them for editing. F12 shows a 24 × 24 test pattern.

- The `Print` UVs align with the 1.64 m rug, 0.864 m flag and 0.84 m sign artwork.
  The flag reserves 3.8% on each side for the hem. Its top edge stays pinned behind
  the six straps. The sign bevel extends outside the printed square.
- `COLOR_0` stores the trim color in RGB and the weight of the live print in alpha.
  Keep compression and generated LODs off to preserve the UVs and folds.
- Export `panels` to update `game/features/patterns/panels.glb`. Check saved designs
  and flag motion with the [pattern checks](../../scripts/patterns/README.md).

## Export

Run from the repository root. The first command writes selected assets. Omit the names to export every catalog entry and the print panels. The second command compares all GLBs byte for byte without changing the project.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/garden/export.py -- rose_arch wall_clock
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/garden/export.py -- --check
```

Review the exported model in the [garden](../../scripts/garden/README.md), [interiors](../../scripts/interiors/README.md) or [patterns](../../scripts/patterns/README.md) checks. Keep the updated Blender file and GLB together.
