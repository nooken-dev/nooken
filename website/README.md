# Nooken website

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

The site is static. English lives at the root, Simplified Chinese at `zh/` and Brazilian Portuguese at `pt/`. Switching languages retains the route. The appearance follows the operating system until a visitor chooses a theme. Theme choices and local marketplace drafts stay in local storage. Choosing a draft profile never contacts GitHub.

## Home page

- The hero fits one viewport. The entrance animation plays once per tab on desktop. Until the visitor chooses a scene, light mode starts with day or snow and dark mode with night or rain. The [picker](src/scripts/chrome.ts) preloads all four paintings for the current orientation. The [weather renderer](src/scripts/weather.ts) samples open water from each illustration and draws moving precipitation. Keep falling rain and snow out of the paintings. Update the water masks when the shoreline or characters change.
- Watch the film opens the player on demand with English audio, localized WebVTT captions, seeking and volume controls. Hovering with a mouse requests only the small, silent `film-hover.mp4` preview. Keep it in sync with `preview.mp4`. Replace `intro.mp4` (4K), `intro-small.mp4` (1080p), the duration label and all three caption tracks together. Keep masters and capture sessions outside the site.
- [Motion](https://motion.dev/) drives the type, player entrance, walkthrough and gallery transitions. Desktop scrolling and chapter buttons share an interruptible timeline. Play demo runs the whole sequence at a steady pace. On touch screens, the controls change the scene without scrolling the page. Reduced motion selects chapters immediately and keeps the gallery in reading order.
- The Moon walkthrough uses a real Godot scene, player, fox and the game's arrival effect. The launcher, browser, build shelf and agent conversation are local simulations. They never execute commands or access the visitor's apps. The adjacent layout demo supports dragging, resizing and keyboard controls. See [the walkthrough](src/scripts/walkthrough.ts) and [the layout geometry](src/lib/window-moves.ts).
- Store full-resolution gallery captures in [src/assets/gallery](src/assets/gallery/). [GalleryPhoto](src/components/GalleryPhoto.astro) generates smaller variants at build time. The gallery keeps the visible image in place until its replacement is ready.
- A clean checkout uses the matching stills. To add live rendering, run this from the repository root before starting Astro or building. Use Python 3.11+ and matching Godot 4.8 templates.

```sh
python3 website/scripts/export_moon.py \
  --godot /path/to/godot \
  --templates /path/to/Godot_v4.8-stable_export_templates.tpz
```

The exporter also accepts `web_nothreads_release.zip`. It stages the scene in a temporary directory and writes ignored output to `website/public/moon/`. If a matching Web trial is already staged in `website/public/trial/web/`, the walkthrough shares its JavaScript and WebAssembly runtime. Keep both folders together. Re-export after changing the scene or runtime.

The scene starts loading on the way to the walkthrough. A worker owns the OffscreenCanvas, and drawing stops offscreen or when the tab is hidden. Desktop uses the display's pixel density. Touch screens use a smaller backing store and a walkthrough that stays in the page flow. Visitors with reduced motion, data saving, a very slow connection or unsupported graphics can still use the illustrated walkthrough and choose building pieces. Serve the runtime over HTTP(S) with `application/wasm` for the binary. The optional headers `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless` let the worker sleep between shader checks. The site also works on ordinary static hosts.

## Guides

Press `/` to search the current language's guides. [Guide steps](src/lib/guides.ts) supply search results, section links and Markdown. Keep step order aligned across languages. Section fragments come from the English headings and stay the same when changing languages. The optional fourth field sets the syntax for the code toolbar, highlighter and Markdown fence. Shell is the default.

Players can choose the native Windows demo or [WSL](src/lib/guides.ts) for Linux apps. On macOS, UTM is an experimental way to run the Linux player in an x86-64 Ubuntu guest. The existing Windows and Mac URLs still open the native guides.

## Community plugins

Open a pull request adding an object to the array in [community.json](src/lib/community.json). Link a public, open-source GitHub repository with a license and setup instructions in its README. Choose `places`, `agents`, `tools` or `themes`. Include an English description. Optional `zh` and `pt` descriptions replace it in those languages.

```json
{
  "name": "Your plugin",
  "repository": "https://github.com/owner/repository",
  "category": "tools",
  "description": { "en": "Explain what players can do with the plugin." }
}
```

After review, the next site build lists the plugin with the repository owner as publisher and links directly to the repository. The catalog fetches no remote manifests. The local listing preview stays in the current browser and never submits a pull request. The search field accepts plugin names, IDs and publishers. A filtered URL preserves the search, category, package types and sort order.

## Deployment

Copy [.env.example](.env.example) to `.env` to configure deployment.

- `PUBLIC_SITE_BASE` is the mount path, such as `/puffin-bay/`. Set `PUBLIC_SITE_URL` to the public HTTPS origin to generate canonical URLs, language alternates, a sitemap, social preview images and absolute links in `llms.txt`. The workflow reads it from the repository variable of the same name.
- `PUBLIC_GITHUB_URL`, `PUBLIC_X_URL` and `PUBLIC_DISCORD_URL` take HTTPS links. GitHub defaults to the repository, and missing social links stay hidden. The website workflow supplies `PUBLIC_GITHUB_STARS` at build time. If the lookup fails, the link still works without a count.
- Set `PUBLIC_PUFFIN_TRIALS=1` after staging real downloads, or point `PUBLIC_TRIAL_DOWNLOAD_BASE` at their HTTPS host. Otherwise visitors get the platform guides and Web trial information. See [the trial build and verification guide](../docs/Website.md). Keep generated trials, local settings and build output outside Git.

## Sources and licenses

The site reads [plugin manifests](../plugins/) and serves unchanged [sample ZIPs](../game/assets/art/samples/addons/) with their actual versions and permissions. The Linux application reviews permissions at installation.

The site uses the [Nooken logos](public/brand/), Libre Franklin and Source Serif 4. Nunito and Lilita One are scoped to the game controls in the Moon demo. See [the font and icon notices](public/credits/). Use the light theme and an isolated profile for new game captures.
