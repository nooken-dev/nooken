# Islander workshop

The three glTF characters in `island/people` are original models generated with Blender. Node names and joint pivots form the contract with `actor.gd`. All modelling coordinates are metres, with +Y up and +Z forward.

## Rebuild

From the repository root, run Blender 5.2 in a fresh background process. The script starts from an empty scene and writes the GLBs and the generated palette script to `island/people`.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --factory-startup --background --disable-autoexec --python-exit-code 1 --python tools/people/craft.py
```

Append `-- player`, `-- otter` or `-- puffin` for a single model. Appending `fast` after the separator skips the vertex occlusion bake for development. Reimport the GLBs in Godot after rebuilding.

The mesh workshop batches each rigid segment into one surface. The primary UV set follows each shape. The secondary UV set packs a palette coordinate and a baked shade. Vertex colors preserve the default outfit in other glTF viewers. Keep lightmap baking off for these moving models.

## Kitt, Puffin Bay’s courier

The default player wears Citrus Post. In `player.py`, `post_cap()` fits the paper-plane badge, swept feather and flight stripes to the same tilted crown. The forelock has two fits. `Locks` sits under both brims and `LocksFree` keeps its volume for the other hairstyles. The scarf and sling ride on `Body`, while the sealed satchel moves on the existing `Bag` pivot.

When changing the silhouette, check both directions at the island camera's 31° pitch. The badge and loose curl should stay clear of the eyes from the front. The feather, forked scarf and envelope flap should remain distinct from behind. Check the visor and raised arms in motion, and keep the shoe soles aligned with the gait samples.

## Runtime

Instantiate `preload("res://people/actor.gd").new()`, attach it to a Node3D, and call `setup("player", 0)`. Other supported residents are `otter` and `puffin`. Every character gets an independent palette, blink clock, step cycle and hand targets.

The controller owns heading, position, collisions and whether the character has taken a seat. Set the world transform before posing. Call `pose(speed, action, delta, seated)` once per frame with actual travel speed in metres per second. The final argument defaults to false.

```gdscript
actor.floor_height = altitude  # Callable(Vector2(x, z)) -> world height in metres
actor.set_interest(target.global_position)
actor.pose(speed, action, delta, seated)
if actor.footfall:
    sound.step(surface)
```

The gait fits a plane to the terrain under each foot. It uses the toe and heel of the imported shoe to keep the sole in contact through the weight-bearing portion of each step. If there is no terrain sampler, the actor stands on a horizontal plane at its origin. Set `floor_height = Callable()` in a turntable preview.

| Action | Behaviour |
| --- | --- |
| Empty string | Idle, walk or run according to movement speed. |
| `sit` | Sit with hands resting on the lap. For the player, put the origin 0.36 m below the cushion top, about 0.09 m behind its front edge. |
| `work` | Type at a fitted desk or reach toward `set_interest` in a standalone preview. A roaming otter takes notes in a field book. Pass `seated = true` to have the otter type instead. |
| `phone` | Raise the handset and tap the display. Keep `seated = true` when checking a phone from a chair. |
| `carry` | Position both hands around the bounds of the attached prop. |
| `wave`, `joy`, `thinking`, `sleepy` | Hold a portrait pose from `Actor.PHOTO_POSES`. A camera in front of the actor can be the point of interest. |

Pass a world point to `set_interest(point)` to guide the eyes and head. Call `set_interest()` to release it. Points behind the character fade out. After an interaction succeeds, call `gesture(name, world_point)` once for `pickup`, `place`, `stow`, `tap` or one of the portrait poses. The point is optional. Gestures are visual feedback only and never change inventory or wait for the motion to finish.

The outfit and appearance selectors come from `STYLE_NAMES`, `HAIR_NAMES`, `SKIN_NAMES` and `HAT_NAMES`. Pass the corresponding indexes to `set_style(index)` and `set_features(hair, skin, hat)`. Auto follows the outfit.

Set `held_size` to the final width, height and depth of the prop in metres, scaled to a maximum edge of 0.49 m. Center the prop on `hand_socket`. If the model origin sits at the base, offset the model by `-held_size.y * .5` on its local Y axis. For a custom handset, call `show_phone_model(false)` and attach the replacement to `phone_socket` with the display facing local −Z.

## Working at a desk

When the player takes a seat near a keyboard, call `actor.fit_desk(chair, keyboard, swivel, computer)` after mounting all four nodes in the scene. Pass true for `swivel` on the desk chair. The display is optional. A failed fit returns false and leaves the player free to use the normal `sit` pose.

During a successful fit, the actor owns its visual transform. Use `pose(.0, "work", delta, true)` to type, and keep the seated argument true for phone or photo poses. The player follows the keyboard's orientation, taps the letter keys and looks between them and the linked display. A temporary drawing of the chair moves with the hips. The original furniture and its picking and movement bounds stay in place. Call `actor.leave_desk()` before returning to locomotion or replacing the chair or keyboard. When standing, the controller resumes setting the actor's transform.

## Verification

From the repository root, run the following in an imported Godot 4.8 project.

```powershell
godot --headless --path island --script ../tools/people/check.gd
godot --headless --path island --script res://qa/people_test.gd
godot --headless --path island --script ../tools/people/desk_test.gd
```

The workshop check reports visible mesh bounds, outfit selection, blink and attachment behaviour, plus CPU time per pose. The regression test moves all three rigs across level and sloped ground, samples sole positions, tests hand and face clearance, and checks seat transitions, typing and the otter's pencil grip. It also exercises uncapped animation at a simulated 1,000 Hz to catch accumulated joint scale drift.

The desk check needs the built IslandBridge extension for the prop catalogue. It reconstructs all three furnished workstations in memory without opening a save. It uses the imported triangles to check keyboard contact, lift, clearance from the desk, chair and equipment, and correct cushion height. It also verifies monitor gaze, interruptions, chair restoration and joint stability. The same script checks sitting down on both chair designs, the sofa and the bed.
