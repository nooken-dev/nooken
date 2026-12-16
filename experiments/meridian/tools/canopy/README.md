# Zelkova canopy

Instantiate `res://canopy/tree.gd` and set `variant` and `autumn` before adding the node to a scene. Variant 0 spreads from an upright trunk. Variant 1 leans toward local −X. The origin is the groundline at the trunk. Roots extend about 0.68 m below it. The world controller supplies collision.

The two GLBs store geometry and vertex attributes. Use the Godot wrapper to apply bark, pigments and wind. The `Silhouette` mesh is exclusively for shadows. Exclude it from ordinary renders if transferring the model to another engine. The mask in `sprays.png` stores tone in red, veins in green and cutout coverage in alpha. The visible sprays and branches share a wind phase in the vertex shader, with no per-tree CPU update.

Use `res://canopy/cypress.gd` for a 3.36 m tall cypress or `res://canopy/bracken.gd` for a 0.48 m tall fern cluster. Both provide `.new()` for individual placement and `.plant(parent, poses)` for a batch. Pass an `Array[Transform3D]` in the parent's local space. The latter call adds and returns a MultiMeshInstance3D. They share a pigment atlas and vertex shader, with one surface per species.

To rebuild or check the assets from `experiments/meridian`, use Python 3.10+ and Godot 4.8.

```sh
python3 tools/canopy/build.py
python3 -B tools/canopy/sprigs.py
./run.sh --prepare
godot --headless --path "$HOME/.cache/meridian-preview/runtime" --script "$PWD/tools/canopy/check.gd"
```

The generator validates geometry, normals and triangle counts. The runtime test verifies palette and mesh sharing across the four combinations, root and canopy bounds, and separation between visible and shadow geometry.
