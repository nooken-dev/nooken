# Landside website

Run these commands in `website/` from a full Landside checkout. Use a current Node.js 24 release and npm.

```sh
npm ci
npm run dev
```

Check the static build before deploying `dist/`.

```sh
npm run check
npm test
npm run build
npm run preview
```

Astro renders English at the root, Simplified Chinese under `zh/` and Portuguese under `pt/`. The language links retain the current route. The site has no application server. Demo GitHub usernames, drafts and the light or dark choice stay in local storage, separated by base path and username. The demo sign-in never contacts GitHub.

The site follows the system light or dark appearance until a visitor picks one with the header button. Dark mode shows the island at night. Colors live as `light-dark()` tokens at the top of [site.css](src/styles/site.css); each section owns one flat field color.

Motion uses [GSAP](https://gsap.com) with ScrollTrigger and SplitText: shared entrances and button feedback in [chrome.ts](src/scripts/chrome.ts), the home page camera flight and key wall in [home.ts](src/scripts/home.ts), and plugin slides in [slides.ts](src/scripts/slides.ts). Every move sits inside `gsap.matchMedia()` so reduced-motion visitors get the content without travel, and nothing is hidden in markup, so the pages read fully without JavaScript.

The home page opens on the game's starter island, drawn live with [three.js](https://threejs.org) in [island/scene.ts](src/scripts/island/scene.ts). It uses the game's own models, which [models/[id].glb.ts](src/pages/models/[id].glb.ts) reads from `game/` at build time and compresses with meshopt, and the layout from `game/runtime/seed.gd`. Scrolling flies the camera from day to night; dragging looks around; hovering names things. Without WebGL the page keeps `public/media/island-wide.webp` and `island-tall.webp`, stills of the first shot. Re-render them if the scene changes.

Agents can read [`/llms.txt`](https://llmstxt.org), `/llms-full.txt`, `/marketplace.md` and every guide as Markdown at `/guides/<id>.md` (also under `zh/` and `pt/`). They are generated from the same data as the HTML pages in [markdown.ts](src/lib/markdown.ts). Set `PUBLIC_SITE_URL` to an absolute origin such as `https://example.com` to make the llms.txt links absolute.

## Build configuration

Every outside address the site uses is listed in [.env.example](.env.example), with placeholders marked `PLACEHOLDER`. Copy it to `.env` to set them.

- Set `PUBLIC_SITE_BASE` to a path such as `/puffin-bay/` when serving from a subdirectory. The default is `/`.
- `PUBLIC_GITHUB_URL`, `PUBLIC_X_URL` and `PUBLIC_DISCORD_URL` accept HTTPS destinations for the footer. GitHub defaults to the repository. Empty X and Discord entries show an unavailable message.
- Set `PUBLIC_PUFFIN_TRIALS=1` only after staging the actual trial outputs, or set `PUBLIC_TRIAL_DOWNLOAD_BASE` to the HTTPS host that serves the same `trial/` paths. The default build links to the guides and the Web trial information page. The website pipeline and trial export are documented in [the website guide](../docs/Website.md).

The website workflow reads the footer URLs from repository variables. Serve the static build in `dist/` using the same base path configured for production.

Keep these generated files outside Git, along with the Web export's support files.

```text
public/trial/mac/Landside-Trial.zip
public/trial/windows/Landside-Trial.exe
public/trial/web/island.html
```

## Catalog and artwork

The static build reads source manifests in [plugins](../plugins/) and serves unmodified ZIPs from [the game samples](../game/assets/art/samples/addons/). The website uses the version and permissions inside each sample. The samples require the desktop game for installation. The CLI command runs from the directory containing the downloaded file.

All images and footage come from this repository.

- The website uses the [Landside mark](../game/assets/art/landside-mark.png) from the game and bundles the [Lilita One and Nunito fonts](../game/assets/art/fonts/) with their licenses.
- The day, sunset, night, app picker, Builder, display rack, and Office stills were captured on the Razer at 2560 × 1440. The isolated game session used Ultra, Cinematic effects, and Forward+ on the RTX 2080 Max-Q. The arrival still comes from a separate 4K Forward+ capture on PuffinBay WSL, scaled to 2560 × 1440. The site serves those frames as WebP.
- The Hermes poses come from the [UI guide assets](../docs/ui-preview/assets/), and the catalog serves the printer images directly from that directory at build time. The Christmas image contains the first three rows of the [Builder miniature atlas](../plugins/christmas/godot/miniatures.png).
