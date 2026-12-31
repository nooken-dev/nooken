# Nooken art gym

This is a standalone Three.js debugging tool for the art team. Its source lives outside the game, plugin and Godot QA trees. The build writes one local HTML file to the ignored `target/art-gym/` directory. It never installs a plugin, opens a save, starts Godot or contacts a server.

## Open the viewer

From the repository root, use a current Node.js with npm (tested on Node 26).

```sh
npm ci --prefix tests/art-gym
npm run build --prefix tests/art-gym
```

Open **`target/art-gym/index.html`** in a browser with WebGL 2. The dependency install needs npm access or a populated cache. The HTML includes Three.js, the models, artwork, typeface and recorded motion, so it works offline from disk. Rebuild after changing the art.

Append a fragment to the file URL to start at a specific subject. For example, use `#object=computer&style=1&clip=turn&frame=36` or `#actor=player&view=face&clip=wink&frame=30`. Styles and frames start at zero. The address bar tracks the current subject, style and clip. Add a frame manually to share an exact moment.

## Review a model

- **Face** and **Full body** show the nine actors and their available poses. In **Rig**, isolate eye, brow, mouth and jaw movements, inspect a hand or check the feet. Use **Follow clip** to release the overrides in one section. Kitt opens in **At rest** in both views. Select **Smile**, **Wave** or **Joy** to compare his reactions. He also has grip and hair controls. Use **Isolate mesh** for any of the nine meshes, including the combined head, shirt, limbs and each sneaker. Use **Skin weights** for joint influence and **Skeleton** for the imported Red Cap rig. The Walk and Run heel markers come from the player’s recorded footfalls. **Check wrist** shows the Watch in its fitted position.
- **Animation** plays recorded poses at 60 samples per second. Step through the key poses, toggle camera tracking, and check the skeleton and line of action. The displayed frame rate describes the recording.
- **Objects** searches 254 catalog entries by label, group or source. Inspect the finishes, select an action where available or use Turntable. The catalog contains 1,140 object and finish combinations, with 113 motion previews. Select **Kitt · courier** to inspect Travel. The 144-frame timeline follows the catch, alternating reaches, slipping grip, feet-first pull and landing. Use `#object=kitt_portal&clip=action&frame=38` for a direct view.
- **Inspect** isolates individual visible meshes. Switch between paint, clay, edges, normals, UV grid and silhouette. Gray in the UV view means no triangle has measurable UV area. Some shaders use these coordinates for metadata. Counts include visible instances and size is the loaded bounding box in metres. This view cannot certify UV quality, depth separation or draw cost.
- **Lighting** changes the direction, exposure and studio lighting preset. **Compare** pins a frame or opens a local image for side-by-side and wipe views. Draw over the stage and save a PNG. References and annotations last only for the current session.

Drag to orbit, right-drag or Shift-drag to pan, and scroll to zoom. Choose a lens or orthographic projection. Double-click the stage or press **F** to reframe. **Space** toggles playback, arrows step a frame, **Shift + arrows** jump between keys, and **Home** and **End** seek to the endpoints. **D** toggles drawing. **Ctrl + Z** undoes a stroke, **Ctrl + S** saves a still, **Esc** leaves comparison and pauses, and **R** resets the selection.

## Limits and maintenance

The viewer uses the shipped meshes and local artwork. Three.js approximates Godot lighting, water, refraction, atmospheric effects, displays and game-driven actions. Recorded poses do not respond to terrain, live inputs or gameplay targets. Confirm contact, expressions, shadows and frame times in the game. Use the [asset tests](../assets/README.md) for mesh and assembly checks.

```sh
npm test --prefix tests/art-gym
python tests/art-gym/check.py
```

Run the second command after building. It uses the repository's Chromium harness with an isolated, offline profile and saves screenshots in `target/art-gym/checks/`. Use Python 3.11+ and a local Chromium or Chrome installation. Keep Chrome or Chromium on `PATH` when using a nonstandard install location.

To refresh the recorded poses after changing a rig, use a private, prepared Godot 4.8 QA project with Hermes enabled. The optional sampler loads its scripts from this test directory and writes the clip table and compressed channels here. It does not add a viewer or a script to the game project.

```sh
node tests/art-gym/actors-sample.mjs /path/to/qa/build/island /path/to/godot
npm run build --prefix tests/art-gym
```

Review changes to `actors-clips.mjs` and `tracks/actors.bin` together. The build embeds source assets for local inspection. Keep the generated file out of game releases and the public website.
