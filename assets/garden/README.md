# Garden, interiors and pattern frames

Edit the matching `.blend` in Blender 5.2.3 LTS. Each scene has one game mesh, named vertex groups, a camera and two studio lights. The [garden](../../scripts/garden/catalog.json), [interiors](../../scripts/interiors/catalog.json) and [patterns](../../scripts/patterns/catalog.json) catalogs map asset names to `game/features/<collection>/<name>.glb`. Sizes are in metres, ordered by width, depth and height. Blender uses Z up. The game uses Y up and +Z forward.

## Edit

- Keep the object name, origin and single `BayPigment` surface. Apply transforms and modifiers, triangulate faces and keep split vertices at sharp normals, paint boundaries and motion seams.
- Paint linear point colors in `COLOR_0`. F12 renders the separate `Harbour preview` tint. Check runtime dyes, dates, pond effects and player prints in Godot.
- The exporter writes `Finish / 32` to U and `Motion` to V from the point attributes. The reference UV layer displays V as `1 - Motion`. Keep one finish per triangle and preserve fractional wind weights and effect phases.
- In the [garden shader](../../game/features/garden/garden_vertex.gdshaderinc), negative motion turns the sails. Finishes 24–26 drive the waterfall, spray and falling petals. In the [interiors shader](../../game/features/interiors/interiors.gdshader), motion values `-1` through `-3` rotate hands, `-4` and `-5` slide drawers, `-6` swivels the chair and `-7` through `-16` move the file tabs.

## Export

Run from the repository root. The first command writes selected assets. Omit the names to export every catalog entry. The second command compares all GLBs byte for byte without writing them.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/garden/export.py -- rose_arch wall_clock
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/garden/export.py -- --check
```

Review the exported model in the [garden](../../scripts/garden/README.md), [interiors](../../scripts/interiors/README.md) or [patterns](../../scripts/patterns/README.md) checks. Keep the updated Blender file and GLB together.
