# Region and stream models

Edit these compressed Blender 5.2 scenes to change the shipped meshes. The 14 files in [landmarks](landmarks/) supply [world/regions](../../game/world/regions/). The 11 files in [streams](streams/) supply [world/streams](../../game/world/streams/). Each scene has one editable mesh with named vertex groups. Its lights and camera stay in Blender.

From the repository root, check every export byte for byte without writing files.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/regions/export.py -- --check
```

Omit `-- --check` to export all models. Use `-- alpine alpine_foam` to export just that pair. The exporter reads the edited triangles and attributes directly. Reimport in Godot and [refresh the reflection atlas and selection cards](../../scripts/regions/README.md#refresh-reflected-scenery-and-selection-cards) after changing a landmark.

## Artist notes

- Work in metres at the existing pivot. Blender −Y faces Godot +Z. Apply transforms and modifiers, triangulate and split vertices at UV or hard shading seams. Keep the cable bearings, crossing heights and tile extents aligned with the game.
- Paint **Pigment** in linear RGBA on points. **BayNormal** stores the full precision shading normals in Blender coordinates. Blender rounds custom loop normals on save. After a shape edit, update BayNormal or remove it to use Blender's vertex normals.
- The UV layer holds raw game values with no V flip. For solids, U is the surface number divided by 32 and V is wind weight. Keep roots still and match movement at joins. Surface numbers used here are 0 for paint, 1–3 for timber grain, 7 for metal, 8 for glass, 9 for lamps, 11 for stone, 12 for foliage, 14 for petals, 15 for stems and 17 for wet rock.
- Keep each `_foam` strip flat at local Z zero and fit its inside edge against the matching coast. U tapers the strip ends and V follows the offshore distance in the [shorewash shader](../../game/world/scenery/shorewash.gdshader). Review at high and low water.
