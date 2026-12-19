# Christmas in Puffin Bay

The Blender source for the 24 pieces lives here. The bundled plugin uses the baked meshes and portraits in `island/plugins/christmas`. Playing the game needs no Blender installation.

From the project root, use Blender 5.2 to bake the full collection or supply catalog IDs after `--` for a partial bake.

```sh
blender --background --factory-startup --python tools/christmas/bake.py
blender --background --factory-startup --python tools/christmas/bake.py -- gingerbread holiday_cocoa
```

Coordinates are Y-up in island metres. Each GLB batches the geometry into a single surface. Vertex colors include contact shading. The first UV component carries the surface tag and the second carries the joint, animation phase or peppermint stripe position. Keep the shared vertex animation in sync with the camera depth pass. Glass, smoke and lights are added by the game.

Use a game checkout with the native bridge built from the current catalog. Rebuild the portraits on a graphical display, then run the collection test with a disposable QA profile.

```sh
godot --headless --path island --import
godot --path island --script res://qa/miniatures.gd -- --christmas
godot --headless --path island --import
godot --headless --path island --resolution 1920x1080 --script res://qa/christmas_test.gd
```

Keep portrait IDs in the same order in `kit.gd`. The six finishes each use three rows of nine cells, including the three arrangements.
