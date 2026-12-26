# Landside website

Run these commands in `website/` from a full checkout with Node.js 24 and npm.

```sh
npm ci
npm run dev
```

Open the URL printed by Astro. Check the production build before serving `dist/`.

```sh
npm run check
npm test
npm run build
npm run preview
```

The site is static. English lives at the root, Simplified Chinese at `zh/` and Brazilian Portuguese at `pt/`. Switching languages retains the route. The appearance follows the operating system until a visitor chooses a theme. Theme choices and demo marketplace drafts stay in local storage. The demo sign-in never contacts GitHub.

## Home page

The title and navigation share one coastal shot. The site picks a day or evening view and a separate portrait composition on narrow screens. The desktop loop is eight seconds. The small film preview shows a live Linux session in the light theme. One pause control stops both silent loops. On touch screens and with reduced motion or data saving, the browser waits for a click before loading video.

Opening the 46-second film starts the narrated cut with sound. Replace both sizes, the duration label and the three timed WebVTT caption tracks together. Keep the recording sessions and lossless master outside the site.

[Motion](https://motion.dev/) animates entrances, the camera and window changes. The [interactive desktop](src/scripts/workspace.ts) preserves each [layout](src/lib/window-moves.ts) while the visitor steps outside. It simulates the apps, tests and notification locally. It never asks an agent to run code or accesses the visitor’s desktop.

- Move or resize a window with a pointer or a touch handle. Use the arrow keys to change focus or move a floating window, Shift with an arrow to swap tiles, and Ctrl with an arrow to resize.
- Choose **Run tests & step outside**. A 6.4-second task takes the player to the shore. Drag sideways to look around, pause from the controls below, or select the red panda’s message to return. The page scrolls normally throughout.
- The gallery keeps the last image viewed in each topic. Use the arrow keys or swipe across a picture. Escape closes the enlarged image or the film.

### Live coast

A clean checkout uses stills of the same three moments. To add the real Godot 4.8 player, red panda and scenery, use Python 3.11 or newer and matching templates from the repository root before starting Astro.

```sh
python3 website/scripts/export_coast.py \
  --godot /path/to/godot \
  --templates /path/to/Godot_v4.8-stable_export_templates.tpz
```

The exporter also accepts `web_nothreads_release.zip`. It stages the project in a temporary directory and writes ignored output to `website/public/coast/`. Build the Web trial first to share identical JavaScript and WebAssembly files from `website/public/trial/web/`. Keep both folders together when deploying. Re-export after changing the scene or runtime.

A worker owns the OffscreenCanvas. It loads as a desktop visitor reaches the workstation, or on touch when they step outside. If the first task starts before the scene is ready, a silent 6.4-second render follows the same walk. The desktop, notification and stills work without WebGL 2 or video. Rendering pauses when the scene is out of view or the tab is hidden. Desktop rendering follows display pixel density. Touch devices limit the backing store to 2.1 million pixels. Reduced motion, data saving and very slow connections skip the worker. Serve the static build over HTTP(S) with `application/wasm` for the binary.

## Deployment

Copy [.env.example](.env.example) to `.env` to configure deployment.

- `PUBLIC_SITE_BASE` is the mount path, such as `/puffin-bay/`. Set `PUBLIC_SITE_URL` to the public HTTPS origin to generate canonical URLs, language alternates, a sitemap, social preview images and absolute links in `llms.txt`. The workflow reads it from the repository variable of the same name.
- `PUBLIC_GITHUB_URL`, `PUBLIC_X_URL` and `PUBLIC_DISCORD_URL` take HTTPS links. GitHub defaults to the repository, and missing social links stay hidden. The website workflow supplies `PUBLIC_GITHUB_STARS` at build time. If the lookup fails, the link still works without a count.
- Set `PUBLIC_PUFFIN_TRIALS=1` after staging real downloads, or point `PUBLIC_TRIAL_DOWNLOAD_BASE` at their HTTPS host. Otherwise visitors get the platform guides and Web trial information. See [the trial build and verification guide](../docs/Website.md). Keep generated trials, local settings and build output outside Git.

## Sources and licenses

The site reads [plugin manifests](../plugins/) and serves unchanged [sample ZIPs](../game/assets/art/samples/addons/) with their actual versions and permissions. The Linux application reviews permissions at installation.

The site uses the [Landside mark](../game/assets/art/landside-mark.png), TikTok Sans and GitHub Octicons. The trials use the game fonts. See [the font and icon notices](public/credits/). Use the light theme and an isolated profile for new game captures.
