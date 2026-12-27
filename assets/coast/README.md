# Island coast and spring

Edit the three Blender 5.2 masters here. Each contains one smooth, triangulated
mesh in metres. Use the named vertex groups to select areas. Keep the object
transform applied, Blender +Z up and −Y toward the pier. The exporter converts
to Godot +Y up and +Z south and writes [the runtime GLBs](../../game/world/scenery/coast/).

Run from the repository root. The first command exports changed models.
The second checks all three byte for byte without writing.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/coast/export.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/coast/export.py -- --check
```

The solid viewport uses the saved `Noon proof` colours. Select the point colour
layer `COLOR_0` to paint the meadow or spring. Material Preview shows the tint.
The exporter reads `TEXCOORD_0`, flips V for glTF and splits UV seams while
preserving the welded mesh's smooth normals. The UV coordinates below refer to
the exported values.

| Master | Editing guidance |
| --- | --- |
| `meadow.blend` | Keep the build pad level at zero and its separate UV island below U = −5. On the bank, U measures metres from the surf, V follows the coast, RGB tints the terrain with 0.8 as neutral and alpha blends turf into sand. |
| `tide.blend` | Keep the mean tide at −0.83 m and its shore loop aligned with the meadow. U controls the spacing of foam and the transition to deep water. V runs around the shore. Leave the inner edge under the beach at maximum wave height. |
| `spring.blend` | Coordinates are local to the lighthouse headland. U spans the stream and V measures travel over the lip. RGB shades the channels and alpha accents faster water. Keep the source inside the rock bed and the bottom below the lowest wave trough at −0.952 m. |

[Bay](../../game/world/scenery/bay.gd) reads the bank directly for walking,
placement and the map. Slide bank points along their existing radial lines.
Keep all 288 stations, contour heights and diagonals. The −0.136 m contour
anchors the verge and beach width. The walking guide slices the −0.592 m to
−0.83 m strip. Keep automatic Godot LODs and vertex compression disabled.
After changing the meadow, [rebake the grass shoreline](../../scripts/scenery/README.md#grass-shoreline).
Run the [isolated scenery check](../../scripts/scenery/README.md#isolated-checks)
after edits and review the moving surf, pier and spring in Godot.
