# Meridian field surveyor

Run the following from `experiments/meridian` with Python 3.10 or later and the Godot 4.8 binary on your path.

```sh
python3 tools/surveyor/build.py
./run.sh --prepare
godot --headless --path "$HOME/.cache/meridian-preview/runtime" --script "$PWD/tools/surveyor/check.gd"
```

The generator builds the entire model from curves, lofts, skin weights and linear vertex colors. It needs no external packages or textures. The checked-in GLB can be imported directly. It contains one skinned primitive and 33 joints. Its relaxed bind pose stands 1.78 m tall with Y up, feet at the origin and the face toward −Z. Preserve vertex colors and double-sided fabric when importing in another engine.

Instantiate `res://surveyor/surveyor.gd` on a Node3D. The movement controller owns translation and heading. Call `move_pose(speed, delta, grounded)` once per tick with speed in metres per second. Pausing these calls also pauses the cloth and breathing. Pose generation happens at runtime in Godot. The GLB has no animation clips.

The test checks the imported surface, flat-ground foot placement and joint transforms over changes in speed, frame duration and airborne state. The character uses a procedural gait on a local ground plane. A controller is responsible for terrain height and collision.
