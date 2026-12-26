# Landside art gym

Use the game's real models, material shaders and animation controllers beside a local reference image. The gym runs only in a QA project. It never enters an island or writes a player save.

## Open the gym

On Windows, run these commands from the repository root. The first command prepares the development build. You can skip it if the build is already available.

```powershell
.\scripts\launch\windows\Setup.cmd --dev
node scripts/gym.mjs
node scripts/gym.mjs --actor=player --face --clip=wink --frame=30
node scripts/gym.mjs --object=computer
```

Each launch refreshes the generated QA and plugin directories. Run the launcher separately from the Windows suite. For Linux, [prepare a QA project](../../README.md) and use a rendered Godot 4.8 session.

```sh
"$GODOT" --path "$PUFFIN_PLAYER_BUILD/island" --script res://qa/gym.gd
```

Use `--` before the extra options when invoking Godot directly. Use `--actor=otter`, `--clip=walk` or `--object=lamp_desk` to select a subject. The object picker includes optional collections when their plugins are staged. An object ID can also be the exact catalogue path and its assembly suffix.

## Inspect a take

- **Face and Full body** show the current pose at two scales. Change the pose collection to study blinks, gestures, movement or interactions. The thumbnails are rendered from a second independent instance.
- **Animation** shows key frames from the live motion. Space starts or stops playback. Left and Right step at 60 samples per second. Hold Shift to jump between markers. Home and End go to the ends of the take.
- **Rig** lets you frame individual landmarks. Kitt's separate eye, lip and grip controls override the corresponding channels. Follow clip restores one section. Selecting another take releases the edits. For the rest of the cast use the performance studies.
- **Objects** lets you filter by collection, name or filename. Pick a finish and use the transport to inspect an action or rotate one full turn.
- **Inspect** switches between the original paint, clay, wire edges, normals, a UV grid and a silhouette. Choose a visible component to isolate it. Counts describe source meshes with instance multiplicity, before runtime LOD selection. Meshes that use UVs for material selectors may have no mapped area. The grid does not certify a full unwrap.
- **Compare** takes a still or opens a local PNG, JPEG or WebP. Pair shows it beside the live stage. Wipe places a draggable divider over the same frame. Lock the camera before pinning to judge shape changes. D toggles drawing, Ctrl+Z undoes a stroke and Ctrl+S saves a PNG of the stage, including the guides. Escape dismisses the comparison.

Drag to orbit, right drag to pan, and scroll to zoom. Double-click or press F to frame the subject. R resets the take, lighting and inspection settings. A change in focal length dollies the camera to preserve framing. Shift focus to the eyes, mouth or palm and check the profile as well as the front. Turn on the skeleton for the joint centres or the line of action for a curve through each projected chain.

## Verify a change

```powershell
node scripts/gym.mjs --gym-check
```

This runs the rendered smoke test and saves PNGs to `target/godot/gym/`. Set `PUFFIN_GYM_OUT` for direct Godot launches. A headless invocation of the same script exercises navigation, deterministic sampling and channel overrides without verifying pixels. Use [the source checks](../../assets/README.md) separately to test geometry.
