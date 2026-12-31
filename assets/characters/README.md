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
| [RedCap.blend](RedCap.blend) | Editable quad character, skin, expressions and clothing corrections. The game build uses [its rig export](sources/RedCap.glb). |
| `Kitt.blend` | Island motion reference and `GoThere` action. The workshop writes [IslandMotion.glb](sources/IslandMotion.glb) for retargeting. |
| `Gaze.blend` | The `Portrait` scene bakes the eyelid patch into `courier_face.png`. Keep the original portrait, active bake node and scene name intact. `Iris left` and `Iris right` retain the packed paintings for reference. |
| [`Bramble.blend`](Bramble.blend) | Bramble’s fitted Tripo rig, continuous coat, packed 4K maps and three animation takes. Exports `game/world/people/bramble.glb`. |
| `axolotl`, `fox`, `otter`, `owl`, `auk`, `rabbit`, `red_panda` | Resident meshes under `game/world/people`. Preserve the independent eyes, eyelids and hand props. Check the head with alternate hats. |
| `ant`, `cricket`, `fritillary`, `hoverfly`, `ladybird`, `sanderling` | Wildlife under `game/world/ecology`. Each species uses one mesh. The shader reads paint and motion tags from UVs. `Shell preview` is for Blender shading only. |
| [messenger.blend](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/hermes/art/messenger.blend) | Hermes character under `plugins/plugins/hermes/messenger.glb`. The host poses the named parts. |

## Edit Kitt

Open `RedCap.blend` for the player. Preserve the bind pose, UVs, skin weights and the order of the 34 head controls. Check the elbows from behind, the rolled cuffs from below, and the hand and chin in profile. The shirt and bare arms share lift correctives. The runtime derives their values from the upper arms every frame.

The [player builder](../../scripts/people/README.md#kitt) uses the reviewed interchange file `sources/RedCap.glb`. Keep the 46-joint hierarchy, mesh order, textures and relative shape keys intact when updating that export. The builder recovers rest transforms from the inverse bind matrices, since the gym opens on a pose. Changes to the head triangles also require refreshing the cap and hair face labels in `tests/art-gym/tracks/red-cap-regions.bin`.

The shared island rig retains the original contact points for equipped items and installed characters. The Red Cap run uses [a phase-driven arm swing and shoe roll](../../game/world/people/kitt_run_motion.gd). The pose study follows the [Scottish Athletics acceleration sequence](https://www.scottishathletics.org.uk/wp-content/uploads/2014/04/JD-Accel-Scots-Ath-2016.pdf#page=10), adapted to the shorter legs and oversized sneakers. The ankles follow the terrain and the palms reach for live targets. After changing a pose, rebuild the player and refresh the [Gym recordings](../../tests/art-gym/README.md).

## Edit Bramble

Use the Action Editor on the Bramble armature to preview `Idle`, `Walk` and `Wave`. Keep the action names and the two strides in the walk. The [game rig](../../game/world/people/bramble_rig.gd) samples the arm movements in time with the island’s footsteps. It plants the paws on the terrain, reaches for the crew’s tools, and poses the spine and all four limbs for running and sitting.

The coat includes the limbs, tail, cheek tufts and crest in one closed mesh. Preserve the `Surface` UVs for the fur and the `Lids` UVs for blinking. Keep up to four normalized weights per vertex. Check both sides of the face with the `Cheek` and `Fringe` bones and the four `Tuft` joints.

Leave the 28 connected `Tail` joints straight in the bind pose. Blend the root into the pelvis and keep the leg weights clear of the moving tail. The game bends the chain into a standing curl, a running wave and a low sweep around the seated paws. The `Plant` shape key rounds the front paws as they take weight on the seat. Run the people test after changing the skin or taking new measurements for the paw contacts.

## Edit other meshes

Work on the basis in Edit Mode. Use `Color` for linear vertex paint. Edit `Surface` and `Fabric` in the UV editor, keeping all corners of each vertex together. The game also uses these layers for material, dye, occlusion and motion data. Preserve `Split normal` and the V attributes, which retain the original precision across Blender's normal packing and V flip.

The exporter reads the mesh in local space, including hidden parts. Object transforms and modifiers affect the preview only. The `export_file` and `export_node` properties identify each part. `export_indices` checks its face order. The scene's `export_bindings` stores the export layout, hierarchy and any skin weights, morph deltas and animation tracks. Keep these properties intact.

Topology, socket, animation and weight changes require a new binding. Check the assembled character in Godot after edits to the bindings.

## Check the island motion reference

In `Kitt.blend` the armature’s custom properties drive 17 keys on `Head` and a grip on each arm mesh. Duplicate or unlink the timeline action before keying a new take. Move a blink through `LidSweepL` or `LidSweepR` at half closure and fade the sweep down as the matching `Blink` or `SmileLid` key rises.

Edit keys relative to `Basis` with no vertex group mask. Keep the target names and order. Run the following from the repository root to check the reference bind, closed quad topology, weights, poses, and a reversible face and grip edit.

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_kitt_rig.py
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P tests/assets/check_character_shapes.py
```
