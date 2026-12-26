# Character workshop

Use Blender 5.2.3 LTS for matching mesh data and Cycles bakes. From the repository root, run

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/characters/export.py -- --check
```

This compares each export with its game or plugin file byte for byte. Drop `--check` to write changed files. Use `--out target/character-preview` to export a separate tree. Append master names after the final `--` to limit the export, for example `-- otter rabbit` or `-- Kitt Gaze`.

## Choose a master

| Blender file | Output and controls |
| --- | --- |
| `Kitt.blend` | `player.glb` and `kitt_portal.glb` together. The head, hats and shoes share the weighted body's joint layout. Keep the two neck rims aligned. Hidden collision parts and accessories also export. |
| `Gaze.blend` | The `Portrait` scene bakes the eyelid patch into `courier_face.png`. Keep the original portrait, active bake node and scene name intact. `Iris left` and `Iris right` retain the packed paintings for reference. |
| `axolotl`, `fox`, `otter`, `owl`, `puffin`, `rabbit`, `red_panda` | Resident meshes under `game/world/people`. Preserve the independent eyes, eyelids and hand props. Check the head with alternate hats. |
| `ant`, `cricket`, `fritillary`, `hoverfly`, `ladybird`, `sanderling` | Wildlife under `game/world/ecology`. Each species uses one mesh. The shader reads paint and motion tags from UVs. `Shell preview` is for Blender shading only. |
| `messenger.blend` | Hermes character under `plugins/hermes/godot/character`. The host poses the named parts. |
| `harbor-robot.blend` | [Harbor Robot](../../plugins/harbor-robot/README.md) and its packed deck enamel. To repaint, rasterize [Breakwater.svg](Breakwater.svg) to a 768 × 768 PNG and replace the packed image named `Breakwater / deck enamel`. Run the plugin packager after export. |

## Edit a mesh

Work on the basis in Edit Mode. Use `Color` for linear vertex paint. Edit `Surface` and `Fabric` in the UV editor, keeping all corners of each vertex together. The game also uses these layers for material, dye, occlusion and motion data. Preserve `Split normal` and the V attributes, which retain the original precision across Blender's normal packing and V flip.

The exporter reads the mesh in local space, including hidden parts. Object transforms and modifiers affect the preview only. The `landside_file` and `landside_node` properties identify each part. `landside_indices` checks its face order. The scene's `landside_bindings` stores the export layout, hierarchy and any skin weights, morph deltas and animation tracks. Keep these properties intact.

Topology, socket, animation and weight changes require a new binding. The [original studio rigs](../../scripts/people/README.md) provide the motion controls for Kitt. Check the assembled character in Godot after any edit, especially blinks, hand contact and the portal transition.

## Pose Kitt’s face

Use the `Head` shape keys in `Kitt.blend`. Start at `Basis`. The previous twelve channels keep their order and the added controls follow `Worry`.

- `Laugh` shapes the lip corners and raises the upper lip. `Ooh` rounds the lips, and `Focus` and `Worry` narrow or lower the corners. Keep their total at or below one when mixing poses.
- `JawOpen` lowers the chin, rolls the lower lip and moves the tongue. The upper teeth stay fixed. Try `Laugh` at 0.81 and `JawOpen` at 0.46 for a welcome, or `Ooh` at 1 and `JawOpen` at 0.31 for surprise. Check the profile as the jaw opens.
- To preview one blink, move from `Basis` through `LidSweepL` and `LidSweepR` at half closure, then fade those keys to zero as `BlinkL` and `BlinkR` reach one. Use `SmileLidL` and `SmileLidR` for the closed smile. Keep each eyelid’s combined weight at or below one.
- The iris and pupil are painted on curved meshes. Their Blender materials read `Color`. Keep the eye UVs aligned with the corneal reflections in `courier.gdshader` and check the result in motion in Godot.

## Edit Kitt’s expressions and grips

Select a named shape key on `Head` or `Courier` and edit its vertices. `Basis` sets the rest pose. The exporter reads each key relative to its reference, independent of the preview sliders. It preserves untouched deltas and adjusts the authored normals around moved vertices. Adding, removing or renaming keys requires a matching `landside_bindings` update. Each target needs its own packed or sparse float vectors. Leave vertex group masks empty.

Run this check to exercise a face and grip edit in a temporary copy and verify byte-exact rollback.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_character_shapes.py
```
