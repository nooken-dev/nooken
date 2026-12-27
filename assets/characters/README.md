# Character workshop

Use Blender 5.2.3 LTS for matching mesh data and Cycles bakes. From the repository root, run

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/characters/export.py -- --check
```

This compares each export with its game or plugin file byte for byte. Drop `--check` to write changed files. Use `--out target/character-preview` to export a separate tree. Append master names after the final `--` to limit the export, for example `-- otter rabbit` or `-- Kitt Gaze`.

## Choose a master

| Blender file | Output and controls |
| --- | --- |
| [`sources/Kitt.blend`](sources/Kitt.blend) | The 52 textured parts from Tripo HD 3.5. Keep this high-resolution reference out of runtime exports. |
| `Kitt.blend` | The fitted boy, the original Mixamo skeleton, the projected maps and the `GoThere` take. Exports `kitt_portal.glb`, `kitt_albedo.jpg`, `kitt_normal.jpg`, `kitt_expression.png` and `kitt_eyes.png`. |
| `Gaze.blend` | The `Portrait` scene bakes the eyelid patch into `courier_face.png`. Keep the original portrait, active bake node and scene name intact. `Iris left` and `Iris right` retain the packed paintings for reference. |
| [`Bramble.blend`](Bramble.blend) | Bramble’s fitted Tripo rig, continuous coat, packed 4K maps and three animation takes. Exports `game/world/people/bramble.glb`. |
| `axolotl`, `fox`, `otter`, `owl`, `puffin`, `rabbit`, `red_panda` | Resident meshes under `game/world/people`. Preserve the independent eyes, eyelids and hand props. Check the head with alternate hats. |
| `ant`, `cricket`, `fritillary`, `hoverfly`, `ladybird`, `sanderling` | Wildlife under `game/world/ecology`. Each species uses one mesh. The shader reads paint and motion tags from UVs. `Shell preview` is for Blender shading only. |
| `messenger.blend` | Hermes character under `plugins/hermes/messenger.glb`. The host poses the named parts. |
| `harbor-robot.blend` | [Harbor Robot](../../plugins/harbor-robot/README.md) and its packed deck enamel. To repaint, rasterize [Breakwater.svg](Breakwater.svg) to a 768 × 768 PNG and replace the packed image named `Breakwater / deck enamel`. Run the plugin packager after export. |

## Edit Kitt

The first frame is the turnaround. The timeline markers lead to 36 island studies sampled at 30 fps, including carrying, sitting, typing and the seated gestures. Select the Kitt armature and switch to `GoThere` in the Action Editor for the flight and landing on frames 1–73. The action’s pose markers identify each beat. Collection 10 holds the imported FBX and original textures for comparison. Unhide the armature and enable Bones in Overlays for Pose Mode. The 65 joints retain the FBX hierarchy, pivots and roll. The runtime converts the namespace separator from `:` to `_`.

The four-view source has open boundaries at the cuts between objects. Use it for fitting and texture projection. The playable model has 24 editable mesh parts. Each uses closed quad geometry. The cap crown, visor and back strap form a removable accessory above a complete crown of hair and the perimeter curls. Both eyes have individual rounded cages. The packed eye map projects the original portrait’s iris, warm sclera and upper lash line onto each cage. Keep the eye shapes relative to Basis, and check both the soft blink and raised cheeks so the closed lids cover the eyes. Edit the cages in rest position.

Each sleeve has a rolled edge and an inner lining. The shirt stays on the torso as the sleeves turn with the upper arms. Check the space inside the cuff from below during Wave (frame 466) and Thinking (frame 612). The arms should meet the lining without coming through the outside. `tests/assets/check_kitt_rig.py` checks these contacts throughout the timeline.

The relaxed lip line belongs to the head’s basis shape. `Laugh` raises the corners and cheeks, while `JawOpen` opens the mouth independently. Compare At rest, Smile and Run in the Gym.

The thighs continue up inside both rolled shorts legs. Keep the `Cuff lining` point attribute on the interior surface only. Scrub Walk and Run from below, then check Sit and Work from the side. The thigh should meet the hidden lining and the sock should clear the back of the hem. In Weight Paint, check how the hips influence the front of the shorts and shirt as the knees rise. Each sneaker in collection 05 has separate canvas, rubber and lace meshes. Keep the two rounded bands in each lace mesh closed and separate. All three parts follow the same foot bone, and the sole supplies the ground contact. Adjust the ankle blend on the sock in collection 07.

Use one to four normalized weights per vertex. Preserve the `Surface` UVs when moving vertices. If you change the unwrap, reproject the packed color and normal maps before export. The head also uses `Portrait` for the projected eyelid and lip animation. Repack edited images in Blender.

The game and the portal draw these same layers. `player.glb` remains the island contact and equipment rig. Its targets drive the imported skeleton through [kitt_rig.gd](../../game/world/people/kitt_rig.gd). Kitt’s run uses the [Mixamo Run clip from the Three.js animation example](https://threejs.org/examples/webgl_animation_skinning_blending.html). The runtime samples its arm drive, chest turn, pelvis motion and swing arc against the island’s foot contacts. The Blender timeline records those fitted poses. After changing island motion, refresh the [Gym recordings](../../tests/art-gym/README.md).

For flight, edit the Mixamo rotation tracks and Hips location in `GoThere`. [The exporter](islander.py) samples those curves at the original glTF times and retains the portal, contact and expression tracks. The facial controls on this action preview the `Surprised` and `Worry` cues used by the game. Changes to the channel list, timing or bone hierarchy require updated bindings.

## Edit Bramble

Use the Action Editor on the Bramble armature to preview `Idle`, `Walk` and `Wave`. Keep the action names and the two strides in the walk. The [game rig](../../game/world/people/bramble_rig.gd) samples the arm movements in time with the island’s footsteps. It plants the paws on the terrain, reaches for the crew’s tools, and poses the spine and all four limbs for running and sitting.

The coat includes the limbs, tail, cheek tufts and crest in one closed mesh. Preserve the `Surface` UVs for the fur and the `Lids` UVs for blinking. Keep up to four normalized weights per vertex. Check both sides of the face with the `Cheek` and `Fringe` bones and the four `Tuft` joints.

Leave the 28 connected `Tail` joints straight in the bind pose. Blend the root into the pelvis and keep the leg weights clear of the moving tail. The game bends the chain into a standing curl, a running wave and a low sweep around the seated paws. The `Plant` shape key rounds the front paws as they take weight on the seat. Run the people test after changing the skin or taking new measurements for the paw contacts.

## Edit other meshes

Work on the basis in Edit Mode. Use `Color` for linear vertex paint. Edit `Surface` and `Fabric` in the UV editor, keeping all corners of each vertex together. The game also uses these layers for material, dye, occlusion and motion data. Preserve `Split normal` and the V attributes, which retain the original precision across Blender's normal packing and V flip.

The exporter reads the mesh in local space, including hidden parts. Object transforms and modifiers affect the preview only. The `landside_file` and `landside_node` properties identify each part. `landside_indices` checks its face order. The scene's `landside_bindings` stores the export layout, hierarchy and any skin weights, morph deltas and animation tracks. Keep these properties intact.

Topology, socket, animation and weight changes require a new binding. Check the assembled character in Godot after edits to the bindings.

## Pose Kitt’s face

The armature’s custom properties drive 17 keys on `Head` and a grip on each arm mesh. Duplicate or unlink the timeline action before keying a new take. Move a blink through `LidSweepL` or `LidSweepR` at half closure and fade the sweep down as the matching `Blink` or `SmileLid` key rises. The eye and mouth projections use the same weights in the game and the Gym.

Edit keys relative to `Basis` with no vertex group mask. Keep the target names and order. Run the following from the repository root to check the reference bind, closed quad topology, weights, eyelid coverage, clothing clearance and reversible edits to the face, grip and flight.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_kitt_rig.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_character_shapes.py
```
