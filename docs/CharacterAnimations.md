# Playable character animations

A [playable character ZIP](Plugins.md#playable-characters) can embed its entire animation set in the character GLB. Puffin Bay selects clips when the player walks, interacts with objects, changes poses, or travels. The game owns position, heading, collisions, interaction timing, and the camera. Use the [Harbor Robot model](../plugins/harbor-robot/harbor-robot.glb) as a reference. Its [builder](../plugins/harbor-robot/build.py) shows how to name and bake every clip and package the result without an editor.

## Required clips

Use these exact lowercase names in the GLB animation list. Each clip needs a transform track and a positive duration. Animated characters supply the entire required set. [Runtime clip list](../game/world/people/character_clips.gd)

| Clip | Playback | What to animate |
| --- | --- | --- |
| `idle` | Loop | Standing at rest. |
| `walk` | Gait cycle | One left and one right walking step. |
| `run` | Gait cycle | One left and one right running step. |
| `carry` | Loop | Standing with an object held in front. |
| `carry_walk` | Gait cycle | Two walking steps while holding an object. |
| `carry_run` | Gait cycle | Two running steps while holding an object. |
| `sit_down` | One shot | Standing to seated, timed to the chair transition. |
| `sit` | Loop | Resting on a seat with hands clear of the furniture. |
| `stand_up` | One shot | Seated to standing, timed to the chair transition. |
| `work` | Loop | Seated work at a desk, such as typing. |
| `phone` | Loop | Hold and use the handset. |
| `inspect_wrist` | Loop | Raise the left wrist to read the watch. |
| `pickup` | One shot | Reach down and lift an object. |
| `stow` | One shot | Put an item away in Pockets. |
| `tap` | One shot | Reach out to press a nearby control. |
| `place` | One shot | Set an object down. |
| `move` | One shot | Shift a piece of furniture. |
| `hang` | One shot | Reach up to hang a wall piece. |
| `build` | One shot | Assemble a Builder piece. |
| `message` | One shot | React to a delivered notification. |
| `greet` | One shot | Greet a nearby resident or visitor. |
| `wave` | Loop | The Wave pose used by the camera and Outfits. |
| `joy` | Loop | The Joy camera pose. |
| `thinking` | Loop | The Thinking camera pose. |
| `sleepy` | Loop | The Sleepy camera pose. |
| `travel` | One shot | Lift off at the start of map travel and return to standing at the end. The game handles the departure, arrival, and camera. |

`phone_sit`, `wave_sit`, `joy_sit`, `thinking_sit`, and `sleepy_sit` are optional seated loops. Puffin Bay uses the character’s `sit` clip if a seated variant is absent.

Keep the gait loops in place with the left foot landing near the start and the right foot landing around the midpoint. Puffin Bay samples the clip with its footstep cadence. For one-shot clips, pose the beginning and end so the game can return naturally to the next action. The host maps the clip’s full duration to the action’s timing. Keep the character’s horizontal position centered through each clip. You can animate vertical lift in `travel` and `joy`.

## Model and attachment markers

Model upright in metres with **+Y up** and **+Z forward**. Puffin Bay centers the resting bounds over the player's feet and scales the model down if it exceeds 1.6 m tall or a 0.5 m horizontal radius. Export the markers as actual glTF nodes, for example empties parented to the hand or head bone. Use each marker once and align it in the relevant clips.

| Optional node | What it drives |
| --- | --- |
| `CarrySocket` | The center and orientation of a carried item. Put it between the hands in all three carry clips. |
| `PhoneSocket` | The center of the handset, with its display facing local −Z. Key it with the hand in the phone clips. |
| `HeadSocket` | The anchor for a headset or head wearable. Place it at the base of the head with the character’s forward orientation. |
| `LeftWristSocket` and `RightWristSocket` | The forearm frames for wrist equipment. Match the sample orientation and check the watch during `inspect_wrist`. |
| `BodySocket` | The torso anchor for a pendant. |

When a marker is absent, the game uses its standard attachment point. Preview the character in Outfits, then check it while walking, carrying an item, seated at a desk, using the phone, checking the watch, and travelling. Pair authored motion with the game’s equipment and seat sizes during that check.

## Export and package

- Export one self-contained binary glTF 2.0 scene with embedded PNG textures and the actions baked as node or bone translation, rotation, and positive scale. Use linear or step interpolation. Rigid hierarchies and one skinned armature are supported. Use up to four weights per vertex in `JOINTS_0` and `WEIGHTS_0`. [glTF 2.0 specification](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)
- Animated GLBs keep the 8 MiB file, 24 mesh, 40 surface, 30,000 triangle, and [texture limits](Plugins.md#models-and-wearables). They allow up to 128 nodes, 96 skin joints, 4,096 tracks in total, 180,000 keys in total, and 12 seconds per clip. Export baked transforms with custom properties, external assets, extensions, cameras, and morph targets disabled.
- Use the playable contribution’s `asset` path to reference the GLB and include it in the ZIP. Install from **Settings → Integrations → Plugins** to get validation messages for missing or invalid clips. [Harbor Robot manifest](../plugins/harbor-robot/plugin.json) · [Installable ZIP](../game/assets/art/samples/addons/harbor-robot.zip)
- To regenerate the sample from source, run `python3 plugins/harbor-robot/build.py`. It writes the GLB and the sample ZIP. Change the manifest ID before publishing your own character.

## Static character references

A GLB with no animation clips uses the host rig. A single mesh moves with the torso. For articulated rigid artwork, use the names below on mesh nodes or groups. `L` is negative X, `R` is positive X, and the rest pivots line up with the host rig.

| Part | Node names | Rest pivots in metres |
| --- | --- | --- |
| Head | `Head` | 0.861 high, 0.010 forward |
| Arms | `ArmL`, `ArmR`, `ForearmL`, `ForearmR`, `HandL`, `HandR` | 0.166 either side. Shoulder 0.731 high, elbow 0.568, hand 0.451. |
| Legs | `ThighL`, `ThighR`, `CalfL`, `CalfR`, `FootL`, `FootR` | 0.098 either side. Hip 0.437 high, knee 0.260, ankle 0.104. |
