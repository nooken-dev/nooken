# Puffin Bay website

The Astro site lives in [website/](../website/). Use Node.js 24 or newer.

```sh
cd website
npm ci
npm run dev
```

Run `npm run check`, `npm test`, and `npm run build` from the same directory. Astro writes the deployable files to `website/dist`. Use `npm run preview` to serve that build. Set `PUBLIC_SITE_BASE` to the mount path if the site is served below the domain root. Use the corresponding base for production previews.

Set `PUBLIC_X_URL` and `PUBLIC_DISCORD_URL` to the project’s community URLs before publishing those links. `PUBLIC_GITHUB_URL` defaults to the Puffin Bay repository. GitHub Actions reads the same names from repository variables.

The marketplace sign-in and submissions live in this browser’s local storage. Submitting a draft adds a GitHub-linked preview to the catalog while signed in with the same nickname. The GitHub source link, license, and release ZIP belong to the publisher. The installer validates the package inside the running Linux game and leaves permission review in Settings.

## Build the three trials

Use Python 3.11 or newer, the pinned Godot 4.8 console binary and matching export templates, and the native Rust bridge for the host building the trial. From a Linux checkout, use the installed Godot binary or set its location below.

```sh
cargo build --locked --release --manifest-path platform/linux/bridge/Cargo.toml
python3 scripts/ui_runtime_export.py \
  --godot /path/to/godot \
  --templates /path/to/Godot_v4.8-stable_export_templates.tpz \
  --native-bridge platform/linux/bridge/target/release/libgameos_bridge.so \
  --out target/website-trials \
  --trial-site website/public/trial
cd website
PUBLIC_PUFFIN_TRIALS=1 npm run build
```

Both output paths must be new. The exporter stages the selected committed game and a disposable island, tests the game controls, then packages the three trials. It records the source revision and the file sizes and digests in `trial/build.json`. The website enables the trial links at build time. A website built without the game assets links to the installation guides instead.

| Trial | Output | Requirements |
| --- | --- | --- |
| Windows | `trial/windows/PuffinBay-Trial.exe` | Windows x64 and a compatible OpenGL driver. The game assets are embedded in the executable. |
| Mac | `trial/mac/PuffinBay-Trial.zip` | macOS 13 or newer on Apple Silicon, or macOS 12 or newer on Intel. Extract the ZIP and open the app. The app has an ad hoc signature and has no notarization. |
| Web | `trial/web/island.html` | A desktop browser with WebGL 2 and WebAssembly. Serve the directory over HTTP(S) and keep the Godot files together. |

The trials open the same sample island. Walk with WASD or the arrow keys, click open ground, and use the phone and Pockets to explore the sample. Choose **Apps and windows** on a computer or press **F8** for “For the full version, run on Linux.” Trial changes are confined to the sample session. The full Linux player provides host apps, live tools, persistent island construction and your own files.

## Cloud build and verification

The [Puffin Bay website workflow](https://github.com/milewski/puffin-bay/actions/workflows/website.yml) builds the complete static site with the trial downloads and their notices. It checks Astro and Vitest, opens the Web trial in Chromium, and boots the EXE and Mac app on their native systems. Download the `puffin-bay-site` artifact from a passing run to preview or deploy it. Repository access is required.

Serve the extracted artifact as one directory. Keep the `trial/` paths intact. The threadless Web build uses ordinary static hosting with `application/wasm` for the engine binary. The workflow supplies Godot and font notices in `trial/notices/`. For local browser verification, run `python3 -m tests.website.trial_browser website/dist` from the repository root with Chromium, Chrome or Edge installed.
