# Animate a playable character for Puffin Bay

Build all 26 required clips on one character rig. Use the exact lowercase names below for the animations **inside the GLB**. Each clip needs a transform track and a positive duration. The five seated variants are optional. Use the [Harbor Robot builder](https://github.com/milewski/puffin-bay/blob/main/plugins/harbor-robot/build.py) as a reference for a rigid rig, separate actions, attachment markers, and a reproducible export.

## Set up the rig and actions

1. Author in metres with +Y up and +Z forward in the exported GLB. Stand the character on the ground with a centered origin. Puffin Bay grounds and centers the resting mesh and scales it down to fit 1.6 m in height and a 0.5 m horizontal radius.
2. Create a neutral standing pose, a seated pose with grounded feet, and a two-handed carry pose before making the clips. Reuse those poses to align entrances and exits. Use chair, desk, phone, watch, and box proxies to lay out contacts. Exclude those proxies from the export so the player sees the game's equipment.
3. Keep X/Z motion and heading centered on the rig. Animate moves with the limbs, hips, torso, and head while the game moves and turns the player, supplies the furniture and props, and sets the camera and action timing. Use vertical movement for weight shifts, sitting, and lift-off.
4. Make one separate action or exported NLA strip per clip. Bake constraints and IK to node or bone translation, rotation, and positive scale. Use linear or step interpolation, begin each clip at time zero, and key the final pose. For loops, match the first and last pose and keep the motion moving in the same direction across the seam. For one-shots, use the full clip for one action and settle before the end. Percentages below are suggested poses within a clip. The game maps the full clip to its current gait or action progress.

## Standing and moving

| Required clip | Playback | Pose and timing |
| --- | --- | --- |
| `idle` | Loop | Plant both feet in a relaxed standing pose. Breathe through the chest and shoulders and add a small weight shift or glance. Return to the starting stance without a foot slide. |
| `walk` | Gait | Key left touchdown at 0%, the right leg passing at 25%, right touchdown at 50%, and the mirrored pass at 75%. Roll the planted foot heel to toe. Counter-swing the arms and repeat the left touchdown at 100%. |
| `run` | Gait | Keep the same left and right contact phases as `walk`. Lean forward, shorten foot contact, drive the knees and add a brief flight phase after each push-off. Match the left landing at the seam. |
| `carry` | Loop | Put both palms around an imaginary box in front of the torso with elbows bent. Keep the grip width and height steady through a small breathing motion. Match the grip at both ends. |
| `carry_walk` | Gait | Use the `walk` contact phases and the `carry` grip. Cancel most shoulder swing in the arms and move both hands and the carry marker together through the small walking bounce. |
| `carry_run` | Gait | Use the `run` contacts with the same hand spacing as `carry`. Flex the elbows to absorb the larger bounce and keep the box level. Match the loaded grip and left landing at the seam. |

## Sitting and using equipment

| Required clip | Playback | Pose and timing |
| --- | --- | --- |
| `sit_down` | One shot | Start in the neutral standing pose. Bend the hips and knees, tip the torso forward for balance, then lower the pelvis toward the seat. Land softly and finish in the opening pose of `sit`. |
| `sit` | Loop | Rest the pelvis on the seat and plant the feet. Keep the hands on the lap or clear of the seat and desk. Use gentle breathing or a small glance without lifting or shifting the pelvis off the chair. |
| `stand_up` | One shot | Start in the `sit` pose. Tip forward over the feet, push up by extending the knees and hips, and settle into the opening stance of `idle`. |
| `work` | Loop | Keep the seated base. Lean toward the desk with forearms raised to the work surface. Alternate short presses or typing motions with eyes down. End with the hands and gaze in the same working pose. |
| `phone` | Loop | Hold the handset in front of the chest where the character can read it. Support it with one hand and use a thumb or the other hand for a small tap or scroll. Keep the phone marker aligned to the grip and return to the reading pose. |
| `inspect_wrist` | Loop | Hold the left wrist in view. Turn the forearm so the watch face points toward the eyes, lower the gaze to the display, and give a small reading nod. Keep the wrist raised through the loop seam. |

## Object interactions

| Required clip | Playback | Pose and timing |
| --- | --- | --- |
| `pickup` | One shot | Look toward the item, hinge at the hips and bend the knees. Reach low around the middle of the clip, close the grip and straighten with the item. Finish with the hands close to the loaded `carry` pose. |
| `stow` | One shot | Start with the item in hand. Guide that hand toward a waist pocket or satchel, tuck and release at mid-clip, then withdraw the empty hand and relax it. |
| `tap` | One shot | From standing, aim one hand at a control in front. Make a short reach, a quick contact near the middle, and a visible recoil. Return the hand to the neutral pose. |
| `place` | One shot | Start with both hands ready to hold an object. Reach forward and lower toward a surface, briefly open the grip at contact, and draw the empty hands back. Let the head follow the object's lowering path. |
| `move` | One shot | Brace the stance and lean into a piece of furniture with both hands. Shift the torso and hands laterally together in a short push through the middle half, then straighten as the hands release. |
| `hang` | One shot | Lift the hands from chest height toward a point on the wall above the shoulders. Pause as the piece seats, make a small leveling adjustment, then retract the hands and lower the gaze. |
| `build` | One shot | Brace the piece with one hand. Use the other to press or fasten it twice, around 35% and 65%, with a visible release between presses. Look at the work, then let both arms relax. |

## Reactions, poses, and travel

| Required clip | Playback | Pose and timing |
| --- | --- | --- |
| `message` | One shot | Respond to a notification with a quick head lift and turn early in the clip. Add a small nod or hand lift as the character acknowledges it, then ease back to rest. |
| `greet` | One shot | From standing, look at the person and lift an open palm. Give one or two compact wrist waves at shoulder height, then lower the hand and return to standing. |
| `wave` | Loop | Start with an open palm already raised for the camera. Rock the wrist or forearm in a full wave with a slight head tilt. Keep the elbow raised at the seam so the gesture repeats smoothly. |
| `joy` | Loop | Open or raise both arms and lift the head. Add a brief knee dip and buoyant rise or small hop with a soft landing. Return to the same celebratory pose at the seam. |
| `thinking` | Loop | Bring a hand near the chin or temple and put the weight on one leg. Let the gaze drift upward with a small head tilt, then return to the opening thoughtful pose. |
| `sleepy` | Loop | Relax the shoulders, tuck the chin and make a slow head nod or rub one eye. Use heavy easing and finish in the same relaxed posture. |
| `travel` | One shot | Start standing, compress the knees, and lift the body vertically between roughly 20% and 45%. Keep a coherent airborne silhouette around 50% as the game switches from departure to arrival. Descend, cushion the landing and settle into `idle` by the end. |

## Optional seated variants

Give every seated loop the same base as `sit`, with the hips supported and feet grounded. When a variant is absent, Puffin Bay plays the model's `sit` clip for that action.

| Optional clip | Pose and timing |
| --- | --- |
| `phone_sit` | Bring the handset above the lap, read and tap it with the same grip as `phone`, then return to the reading pose. |
| `wave_sit` | Keep one hand on the lap and repeat the raised-palm wave with the other. Clear the armrest and keep the pelvis still. |
| `joy_sit` | Lift the arms and chest with a small upper-body bounce. Keep the feet on the floor and the hips on the seat. |
| `thinking_sit` | Support one elbow near the lap or torso. Bring the hand near the chin and loop a small head tilt or glance. |
| `sleepy_sit` | Let the head and shoulders droop, nod slowly and recover to the starting slouch. Keep the hands clear of the furniture. |

## Attachments and export

- Export each attachment marker once as a real glTF node parented to the animated part. Place `CarrySocket` at the center of the item between the hands and align its frame across all three carry clips. Place `PhoneSocket` at the handset center with the screen facing the marker's local −Z.
- Place `HeadSocket` at the base of the head facing forward, `BodySocket` on the torso for the pendant, and `LeftWristSocket` and `RightWristSocket` on their forearms. Use Harbor Robot's orientations as a reference and check the left watch face in `inspect_wrist`. The game supplies its standard attachment point wherever a marker is absent.
- Export one self-contained binary glTF 2.0 scene with embedded PNG textures, using a rigid hierarchy or one skin. Keep the file within 8 MiB, 128 nodes, 96 skin joints with up to four weights per vertex, 24 meshes, 40 surfaces, 30,000 triangles, and 90,000 vertices. Each PNG can be up to 1,024 pixels per side, with 2,097,152 pixels total. The animation budget is 4,096 tracks, 180,000 keys in total, and 12 seconds per clip. Exclude external files, extensions, custom properties, cameras, and morph targets.
- Open the exported GLB and scrub the exact animation names, contact poses, loop seams, and attachment orientations. Add its path as the `asset` in a `playable_characters` entry, then place `plugin.json` and the GLB in the ZIP.
- Stage the ZIP in the Incoming directory returned by `puffin_authoring`. Call `puffin_install_plugin` with the filename to inspect it. If validation reports missing clips, fix the named GLB and re-export the ZIP before asking for installation. Install with the returned digest, enable the package, then choose the character in **Pockets → Add-ons → Preview** and exercise the actions in game.
