# Nooken art gym

This is a standalone Three.js debugging tool for the art team. Its source lives outside the game, plugin and Godot QA trees. The build writes one local HTML file to the ignored `target/art-gym/` directory. It never installs a plugin, opens a save, starts Godot or contacts a server.

## Open the viewer

From the repository root, use a current Node.js with npm (tested on Node 26).

```sh
npm ci --prefix tests/art-gym
npm run build --prefix tests/art-gym
```

Open **`target/art-gym/index.html`** in a browser with WebGL 2. The Gym opens with Rabbit. In **Inspect**, isolate her body, sweater, trousers or shoes and open the matching texture atlas. Use **Subject** to choose the other six animals, Hermes or Kitt. The HTML includes Three.js, the models, artwork, typeface and recorded motion, so it works offline from disk. Rebuild after changing the art.

Append a fragment to the file URL to start at a specific subject. For example, use `#object=computer&style=1&clip=turn&frame=36` or `#actor=player&view=face&clip=wink&frame=30`. Styles and frames start at zero. The address bar tracks the current subject, style and clip. Add a frame manually to share an exact moment.

## Review a model

- **Face** and **Full body** show each actor and its available poses. For the Tripo agents, **Rig** shows the crew skeleton, lets you rotate a selected bone, and has separate sliders for both lids, smile and jaw. **Follow clip** releases the overrides in its section. Kitt has eye direction, brows, grips and hair controls. Use **Isolate mesh** for parts such as his cap, curls, canvas uppers, soles or laces, **Cage edges** for his original quad loops, or **Skin weights** for a joint’s influence. **Check wrist** shows the fitted Watch, and his Walk and Run heel markers come from recorded footfalls.
- **Animation** plays the Godot rig captures at 60 samples per second. Step through key poses, toggle camera tracking, and check the skeleton and line of action. The take picker covers locomotion, expressions, field work and attention cues. Some cues show the actor motion without their in-game props or effects.
- **Objects** searches 259 catalog entries by label, group or source. Inspect the finishes, select an action where available or use Turntable. The catalog contains 1,146 object and finish combinations, with 115 motion previews.
- **Inspect** isolates visible meshes and displays weights for a selected bone. **Base color** shows the Tripo texture without lighting or wardrobe dye. Expand **Texture atlas** to see the embedded image. The UV grid shows placement on the posed model. Counts include visible instances and size is the loaded bounding box in metres.
- **Lighting** changes the direction, exposure and studio lighting preset. **Compare** pins a frame or opens a local image for side-by-side and wipe views. Draw over the stage and save a PNG. References and annotations last only for the current session.

Drag to orbit, right-drag or Shift-drag to pan, and scroll to zoom. Choose a lens or orthographic projection. Double-click the stage or press **F** to reframe. **Space** toggles playback, arrows step a frame, **Shift + arrows** jump between keys, and **Home** and **End** seek to the endpoints. **D** toggles drawing. **Ctrl + Z** undoes a stroke, **Ctrl + S** saves a still, **Esc** leaves comparison and pauses, and **R** resets the selection.

## Limits and maintenance

The viewer uses the shipped meshes and local artwork. Three.js approximates Godot lighting, water, refraction, atmospheric effects, displays and game-driven actions. Recorded poses do not respond to terrain, live inputs or gameplay targets. Confirm contact, expressions, shadows and frame times in the game. The actor tests check the eight scans for independent eyelids, stable waist weights and floor contact in the recorded wave and fall. Use the [asset tests](../assets/README.md) for mesh and assembly checks.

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
