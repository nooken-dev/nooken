# Playable character animations

A playable character ZIP embeds its animation set in the character GLB. Nooken selects clips when the player walks, interacts with objects, changes poses, or travels. The game owns position, heading, collisions, interaction timing, and the camera. The Harbor Robot builder shows how to name and bake every clip and package the result without an editor. [ZIP format](Plugins.md#playable-characters) · [Harbor Robot model](https://github.com/nooken-dev/nooken-plugins/tree/main/harbor-robot/harbor-robot.glb) · [Builder source](https://github.com/nooken-dev/nooken-plugins/tree/main/harbor-robot/build.py)

## Required clips

Use the exact lowercase names in the clip-by-clip authoring guide. It explains each action's starting pose, timing, contacts, and finish, including how to assemble gait cycles, one-shots, and the five optional seated loops. Give the same guide to an authoring agent. Installed agents can find it through `nooken_authoring`. [Clip-by-clip authoring guide](../platform/linux/mcp/skills/nooken/references/playable-character-clips.md) · [Runtime clip list](../game/world/people/character_clips.gd)

Every new or replacement playable character ZIP requires all 26 named clips in each playable GLB. Each clip must decode with a transform track and a positive duration. Settings and agent inspection identify the GLB and list missing required clips before installation. If a seated variant is absent, Nooken uses the model’s `sit` clip for that action.

## Model and attachment markers

Model upright in metres with **+Y up** and **+Z forward**. Nooken centers the resting bounds over the player's feet and scales the model down if it exceeds 1.6 m tall or a 0.5 m horizontal radius. Export the markers as actual glTF nodes, for example empties parented to the hand or head bone. Use each marker once and align it in the relevant clips.

| Optional node | What it drives |
| --- | --- |
| `CarrySocket` | The center and orientation of a carried item. Put it between the hands in all three carry clips. |
| `PhoneSocket` | The center of the handset, with its display facing local −Z. Key it with the hand in the phone clips. |
| `HeadSocket` | The anchor for a headset or head wearable. Place it at the base of the head with the character’s forward orientation. |
| `LeftWristSocket` and `RightWristSocket` | The forearm frames for wrist equipment. Match the sample orientation and check the watch during `inspect_wrist`. |
| `BodySocket` | The torso anchor for body accessories. |

When a marker is absent, the game uses its standard attachment point. Preview the character from its entry in **Settings → Integrations → Plugins**, then check it while walking, carrying an item, seated at a desk, using the phone, checking the watch, and travelling. Pair authored motion with the game’s equipment and seat sizes during that check.

## Export and package

- Export one self-contained binary glTF 2.0 scene with embedded PNG textures and the actions baked as node or bone translation, rotation, and positive scale. Use linear or step interpolation. Rigid hierarchies and one skinned armature are supported. Use up to four weights per vertex in `JOINTS_0` and `WEIGHTS_0`. [glTF 2.0 specification](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)
- Animated GLBs keep the 8 MiB file, 24 mesh, 40 surface, 30,000 triangle, and [texture limits](Plugins.md#models-and-wearables). They allow up to 128 nodes, 96 skin joints, 4,096 tracks in total, 180,000 keys in total, and 12 seconds per clip. Export baked transforms with custom properties, external assets, extensions, cameras, and morph targets disabled.
- Use the playable contribution’s `asset` path to reference the GLB and include it in the ZIP. Install from **Settings → Integrations → Plugins** to get validation messages for missing or invalid clips. [Harbor Robot manifest](https://github.com/nooken-dev/nooken-plugins/tree/main/harbor-robot/plugin.json) · [Installable ZIP](https://github.com/nooken-dev/nooken-plugins/releases/download/harbor-robot-v1.1.3/harbor-robot.zip)
- To regenerate the sample from source, run `python3 plugins/harbor-robot/build.py`. It writes the sample ZIP in `plugins/samples/`. Change the manifest ID before publishing your own character.

## Previously installed static characters

Previously installed static playable characters still use the host rig. A single mesh moves with the torso, and articulated artwork binds to the parts below. Use the `characters` contribution for new static figures in Builder. `L` is negative X, `R` is positive X, and the rest pivots line up with the host rig.

| Part | Node names | Rest pivots in metres |
| --- | --- | --- |
| Head | `Head` | 0.861 high, 0.010 forward |
| Arms | `ArmL`, `ArmR`, `ForearmL`, `ForearmR`, `HandL`, `HandR` | 0.166 either side. Shoulder 0.731 high, elbow 0.568, hand 0.451. |
| Legs | `ThighL`, `ThighR`, `CalfL`, `CalfR`, `FootL`, `FootR` | 0.098 either side. Hip 0.437 high, knee 0.260, ankle 0.104. |
