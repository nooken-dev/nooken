# Islander workshop

The game uses metres, with +Y up and +Z forward. Part names, joint pivots and the second UV channel are shared with `actor.gd`.

Use the [character workshop](../../assets/characters/README.md) to edit and export the current game meshes. Verify them from the repository root with

```sh
blender -b --factory-startup --disable-autoexec --python-exit-code 1 -P assets/characters/export.py -- --check Kitt Gaze otter auk fox red_panda rabbit owl axolotl
```

## Kitt

The [workshop](../../assets/characters/README.md#edit-kitt) holds the editable Red Cap player. The visible skin, embedded materials, six attachment markers and all 31 animation clips ship in `game/world/people/kitt_portal.glb`. The game runs its own poses for live terrain and interactions. It plays the bundled `travel` clip during a trip. [The departure poses](drag.py) are solved in the floor plane. One heel stays down through the lunge, then the hands alternate before letting go. The knee arcs operate only between the shorts and socks. Check both hand plants and the final release in the Gym at frames 19, 26, 33 and 45. The game adds contact shadows and pushes the grass aside. Its camera tracks the portal as he slips.

* `player.glb` supplies hidden contact targets, the phone and equipment. Installed characters retain their own scale and animation inputs.
* `gait.gd` handles the stride and terrain contacts. `kitt_rig.gd` fits each shoe, solves the knees and reaches for the actual palm targets. `courier.gd` drives expressions and paired sleeve corrections.
* To check desk work, select **Type at desk** in the Gym. The chair and keyboard use the shore layout. The monitor is omitted so you can orbit the hands. Check the wrist height and finger curl from the side. The island desk test checks both the visible fingertips and the equipment targets on all three layouts.
* The shorts and shirt share hip weights at the waist. Each front corner of the hem folds in response to the angle of the thigh relative to the pelvis. Check the high knee and the seated pose from underneath after changing the bind mesh.
* [The resting sequence](../../game/world/people/kitt_idle.gd) runs for 13.5 seconds. It gives way to movement, assigned actions and attention targets. In the Gym, check the glance at 136, the stretch at 385 and the shoe check at 632. Use the side view to check the runner’s forward lean, trailing heel and elbow swing.
* [The run cycle](../../game/world/people/kitt_run_motion.gd) uses the same footprint and cadence as gameplay. Check the low passing pose and the opposite knee and wrist leading in flight. The side silhouette follows the proportions in [Mahmud Fajar Rosyadi’s six running poses](https://www.behance.net/gallery/30141961/Blue-Shirt-Boy-Game-Sprites). The chest, head and hands settle at different times. The visible soles have their own clearance test in `visible_stride` because the hidden contact targets stay closer to the ground.
* [Travel expressions](expressions.py) add `Gasp` and `TrackGate` after the 34 workshop controls. The idle glance uses a fraction of the same lip opening with the pucker and jaw at rest. The lip loops and eye ranges depend on the exported vertex order. Inspect the UV seams, eyelid clearance and tongue after any mesh change.
* Six more shapes move the side locks, fringe and nape. Keep `tests/art-gym/tracks/red-cap-regions.bin` in sync with the exported triangle order. The builder weights the curls by distance from the hairline along the welded surface. Check the tips against the collar at full speed and watch the hair settle when the player stops.
* `assets/characters/sources/RedCap.glb` supplies the skin and face controls. The Blender workshop command above refreshes the separate `IslandMotion.glb` input from the original portal action.

To rebuild from the repository root, use a prepared QA checkout, Godot 4.8 and Python 3.11+ with NumPy and SciPy. Start with the committed game GLB imported. Save intermediate motion outside the checkout.

```sh
godot --headless --path game --script ../scripts/people/record_red_cap.gd -- /tmp/red-cap.json
python3 scripts/people/fit_red_cap.py /tmp/red-cap.json
godot --headless --path game --import
node tests/art-gym/actors-sample.mjs game godot
npm run build --prefix tests/art-gym
```

Use an absolute temporary path appropriate to the host. The builder accepts `--output` for byte comparisons. Run the people and gust suites, then check the hand, face, foot and sleeve contacts in the Gym. The built-in asset uses facial morphs and follows the game's own import settings. External character packages still use their published limits.

Run `bash scripts/launch/linux.sh --test-gust` for a real-time trip, including an indoor destination and an Escape interruption. Add `--record-gust` for a separate 48 FPS capture in the printed disposable test folder.

## Neighbors

Use the workshop command above with `-- otter` for Pip or `-- owl axolotl` for the compass owl and radio axolotl. The legacy procedural baker [craft.py](craft.py) recreates earlier geometry and the palette script. Running it over production GLBs discards the painted occlusion and mesh edits.

## Runtime

Instantiate `preload("res://world/people/actor.gd").new()`, attach it to a Node3D, and call `setup("player", 0)`. Other supported residents are `otter`, `auk`, `fox`, `red_panda`, `rabbit`, `owl` and `axolotl`. Every character gets an independent palette, blink clock, step cycle and hand targets.

The controller owns heading, position, collisions and whether the character has taken a seat. Set the world transform before posing. Call `pose(speed, action, delta, seated)` once per frame with actual travel speed in metres per second. The final argument defaults to false.

```gdscript
actor.floor_height = altitude  # Callable(Vector2(x, z)) -> world height in metres
actor.set_interest(target.global_position)
actor.pose(speed, action, delta, seated)
if actor.footfall:
    sound.step(surface)
```

The gait fits a plane to the terrain under each foot. It uses the toe and heel of the imported shoe to keep the sole in contact through the weight-bearing portion of each step. The hip and swinging ankle share a reach limit that keeps the knee slightly bent at heel strike. Kitt's running arms sample the same stride phase even as the amount of shoulder sway changes. If there is no terrain sampler, the actor stands on a horizontal plane at its origin. Set `floor_height = Callable()` in a turntable preview.

| Action | Behaviour |
| --- | --- |
| Empty string | Idle, walk or run according to movement speed. |
| `sit` | Sit with hands resting on the lap. For the player, put the origin 0.36 m below the cushion top, about 0.09 m behind its front edge. |
| `work` | Type at a fitted desk or reach toward `set_interest` in a standalone preview. A roaming otter takes notes in a field book. Pass `seated = true` to have the otter type instead. |
| `phone` | Raise the handset and tap the display. Keep `seated = true` when checking a phone from a chair. |
| `carry` | Position both hands around the bounds of the attached prop. |
| `wave`, `joy`, `thinking`, `sleepy` | Hold a portrait pose from `Actor.PHOTO_POSES`. A camera in front of the actor can be the point of interest. |

Pass a world point to `set_interest(point)` to guide the eyes and head. Call `set_interest()` to release it. Points behind the character fade out. After an interaction succeeds, call `gesture(name, world_point)` once for `pickup`, `place`, `stow`, `tap` or one of the portrait poses. The point is optional. Gestures are visual feedback only and never change inventory or wait for the motion to finish.

Kitt wears the red cap and textured outfit from the fitted master. Resident models use `set_style(index)` for their palette variant.

Set `held_size` to the final width, height and depth of the prop in metres, scaled to a maximum edge of 0.49 m. Center the prop on `hand_socket`. If the model origin sits at the base, offset the model by `-held_size.y * .5` on its local Y axis. For a custom handset, call `show_phone_model(false)` and attach the replacement to `phone_socket` with the display facing local −Z.

## Working at a desk

When the player takes a seat near a keyboard, call `actor.fit_desk(chair, keyboard, swivel, computer)` after mounting all four nodes in the scene. Pass true for `swivel` on the desk chair. The display is optional. A failed fit returns false and leaves the player free to use the normal `sit` pose.

During a successful fit, the actor owns its visual transform. Use `pose(.0, "work", delta, true)` to type, and keep the seated argument true for phone or photo poses. The player follows the keyboard's orientation, taps the letter keys and looks between them and the linked display. A temporary drawing of the chair moves with the hips. The original furniture and its picking and movement bounds stay in place. Call `actor.leave_desk()` before returning to locomotion or replacing the chair or keyboard. When standing, the controller resumes setting the actor's transform.

## Verification

From the repository root, run the following in an imported Godot 4.8 project.

```powershell
godot --headless --path game --script ../scripts/people/check.gd
godot --headless --path game --script res://qa/people_test.gd
godot --headless --path game --script res://qa/crew_cast_test.gd
godot --headless --path game --script ../scripts/people/desk_test.gd
godot --headless --path game --script ../scripts/people/gestures/check.gd
```

The workshop check reports visible mesh bounds, blink and attachment behaviour, plus CPU time per pose. The regression test exercises the rigs across level and sloped ground, samples sole positions, tests hand and face clearance, and checks seat transitions, typing and pencil grip. It verifies imported skin weights and samples both knees, head movement and shoe clearance at 144 Hz while walking and running. It also exercises uncapped animation at a simulated 1,000 Hz to catch accumulated joint scale drift. On Linux the crew test checks window assignments, duplicate instances and worker retirement alongside Pip.

The desk check needs the built IslandBridge extension for the prop catalogue. It reconstructs all three furnished workstations in memory without opening a save. It uses the imported triangles to check keyboard contact, lift, clearance from the desk, chair and equipment, and correct cushion height. It also verifies monitor gaze, interruptions, chair restoration and joint stability. The same script checks sitting down on both chair designs, the sofa and the bed.
