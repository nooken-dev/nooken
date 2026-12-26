# Exterior scenery

Each Blender 5.2 master exports to the file of the same name in
[`game/world/scenery/`](../../game/world/scenery/). The game only loads the GLBs.
Run these commands from the repository root.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/scenery/export.py -- --check
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/scenery/export.py -- house shop
```

The first command checks every model byte for byte without writing. The second
exports two edited models. Omit `-- house shop` to export all changed masters.

## Editing a master

Use the vertex groups to select parts. Keep one triangulated mesh with applied
transforms, split hard edges and at most 65,535 vertices. Work in metres with
Blender +Z up and −Y forward. The exporter converts to +Y up and +Z forward.
Keep origins, light positions and door hinges aligned with the game.

| Mesh attribute | Artist guidance |
| --- | --- |
| `COLOR_0` | Paint linear vertex colour here. The exporter packs it as normalized RGBA bytes. Material Preview uses a daylight tint. The camera, lights and `Preview tint` stay in Blender. |
| `Pigment` | Keep one material number per face. The exporter writes this number divided by 32 to U. See [the paint shader](../../game/world/scenery/form_paint.gdshaderinc). |
| `Flex` | Exports directly to V. Zero is rigid, positive values control wind or wing motion, and −1 moves the door and its hardware together. |
| `Paint normal` | Full-precision shading vectors in Blender coordinates preserve the painted bevels. After reshaping a surface, update these vectors or remove the attribute to export Blender vertex normals. |

The foam in `waterline.blend` uses the UV editor's `TEXCOORD_0` map in place of
the two tag attributes. Keep its shoreline boundary open. The exporter flips V for glTF.
Review the moving water and the two pear-tree resolutions in the game after editing.
