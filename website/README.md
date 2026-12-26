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

Astro renders English at the root, Simplified Chinese under `zh/` and Portuguese under `pt/`. The language links retain the current route. The site has no application server. Demo nicknames and drafts stay in local storage, separated by base path and nickname.

## Build configuration

- Set `PUBLIC_SITE_BASE` to a path such as `/puffin-bay/` when serving from a subdirectory. The default is `/`.
- `PUBLIC_GITHUB_URL`, `PUBLIC_X_URL` and `PUBLIC_DISCORD_URL` accept HTTPS destinations for the footer. GitHub defaults to the repository. Empty X and Discord entries show an unavailable message.
- Set `PUBLIC_PUFFIN_TRIALS=1` only after staging the actual trial outputs. The default build links to the guides and the Web trial information page. The website pipeline and trial export are documented in [the website guide](../docs/Website.md).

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
