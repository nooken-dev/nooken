# Nooken plugins

Open **Settings → Integrations → Plugins → Browse plugins**. Search by name, publisher or ID and press Enter to review a result. **View on web** opens its [catalog listing](https://plugins.nooken.dev/). You can also paste a listing URL or install command into the search field.

To install directly from GitHub, paste a public repository URL into **Plugins** or **Browse plugins**. Try `https://github.com/milewski/nooken-snapmaker-u1-plugin`. Press Enter if you type the URL. Copying a GitHub URL by itself leaves the game alone.

Check the repository, version and requested access. **View on web** opens the repository. **Cancel** or **Esc** returns without downloading the ZIP. Choose **Install** or **Replace** to download and check the package. It starts disabled. Use **Enable plugin** in its settings when you're ready. For [Snapmaker U1](https://github.com/milewski/nooken-snapmaker-u1-plugin), **Review dependency setup** links to separate instructions for the printer companion.

Use the plugin name on the website to search in Nooken, or run the listing’s install command in a terminal. If Nooken is running, copy the install command and return to the game. You can cancel without changing your plugins. To turn off automatic clipboard detection, set `detect_install_commands = false` under `[plugins]` in your local configuration.

For extensions included in your build, review the included version and choose **Enable** or **Open settings**. For a catalog package, choose **Install**, review its permissions and select **Enable**. To use a ZIP you already have, choose **Install from ZIP** in Plugins.

Trusted location extensions register a location type with Travel. Keep the type ID and floor template IDs stable across releases. Set `default_instance` to `false` for a new type that starts empty, and use `starter_layout(areas)` to furnish each saved destination. The host supplies a map from floor templates to that destination's saved area IDs and commits the returned layout together with the location. Use those area IDs for furnishing, navigation, and per-floor preferences. See the [Moon extension](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/moon/godot/plugin.gd).

Find the first-party source packages, supported builds and packaging commands in the [plugin source index](https://github.com/nooken-dev/nooken-plugins/blob/main/README.md).

**Hermes Agent** is an installable plugin for Nooken 0.1.0-beta or later. Find Hermes Agent in Browse plugins or run `nooken plugin install hermes`, then follow the [setup guide](https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/hermes/). Install and enable the ZIP, run the local companion, and select Hermes on the island or press **E** nearby to open the official Webapp.

**Moon** adds [rocket travel and a lunar outpost](IslandGuide.md#fly-to-the-moon). It starts enabled in builds that include it. Use `moon_enabled = false` under `[plugins]` to change the initial choice for new profiles. Disabling Moon in Settings returns you to Island and keeps your lunar rooms, furnishings and reserved pocket items in the save.

**Office** is a location package made with the Rust SDK. It adds a [two-floor workplace](IslandGuide.md#visit-the-office) to the dock and Travel. Install [Office](https://plugins.nooken.dev/office) or enable it in a build that includes the package. To change the initial choice for profiles without a saved preference, set `office_enabled = false` under `[plugins]`. Turning Office off in Settings returns you to Island. Both floors and any items reserved in Pockets stay in your save for the next time you enable Office.

**Christmas in Nooken** adds 24 pieces to **Builder → Christmas**. Place them individually or start with **Village square**, **Cocoa break**, or **New Year’s Eve**. Enter the Candy cottage or Alpine lodge to furnish each room. Hang the wreath and fairy lights on a wall, and use a table for the small decorations. The clock shows local time. Fireworks need outdoor space.

The collection is enabled by default when included in the build. Set `christmas_enabled = false` under `[plugins]` to start with it disabled on profiles with no saved choice. Use **Settings → Integrations → Plugins** to change it during play. Turning it off hides the collection and pauses its decorations. Existing objects, rooms, and their contents remain usable. A build without the extension retains seasonal objects in the save and needs the extension to draw their artwork. Reduced motion steadies the decorations and hides firework bursts.

The bundled **Nooken Watch** and **VR Headset** are enabled by default. You can disable either during play and re-enable it to restore your saved wear choice. Disabling **VR Headset** hides 3D app screens and releases their controls. Running apps remain available in flat windows and the dock, and 3D placements return when you wear the headset again.


[**Tailscale**](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/tailscale/README.md) shows this computer’s connection and online peer count on the HUD. Drag the widget column’s right edge to resize it. Open the card for addresses, Taildrop and SSH, or hide it in **Edit HUD**. The first-party extension declares `tailscale_client` for access to the installed client. Disconnecting can interrupt remote sessions. Profile ZIPs cannot request this permission.

## Island Tutorial

The first-run tutorial is a trusted native plugin. It is shipped as a separate `nooken-tutorial.zip` alongside the installed player. Download an official release of the [Island Tutorial](https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/tutorial) to update it without rebuilding the game.

With Nooken closed, put the archive in the `Nooken/SystemPlugins` folder of your operating system’s application data directory. On Linux that is `$XDG_DATA_HOME/Nooken/SystemPlugins`, which defaults to `~/.local/share/Nooken/SystemPlugins`. On Windows use `%APPDATA%\Nooken\SystemPlugins`. This copy takes precedence over the player’s bundled archive and persists across game updates. Remove it to return to the shipped version. For a managed install, set `NOOKEN_TUTORIAL_PACKAGE` to an absolute path to the archive. Start Nooken after changing the package.

A missing or incompatible tutorial package leaves the island playable. Compatible updates retain the saved lesson and completion state.

## Install from the terminal

After opening the managed Linux or Nooken WSL player once, run the command shown on a plugin’s page in the Linux terminal. For example, to review [Hermes Agent](https://plugins.nooken.dev/hermes), run

```sh
nooken plugin install hermes
```

The command and the matching `nooken://install/hermes` link open the same confirmation. If the player is closed, the launcher starts it. The command lives in `~/.local/bin`.

For a local ZIP with agent tools enabled and one running island, use `~/.local/bin/nooken-mcp --install-plugin ./my-plugin.zip`. Review and enable the add-on in Plugins.

## Publish a GitHub plugin

Put the same `plugin.json` at the root of the default branch and at the root of the [plugin ZIP](#package-format). Use the lowercase GitHub owner and repository name separated by a dot for `id`. For example, the repository `harbor/lighthouse` uses `harbor.lighthouse`. Add a `package_url` such as `https://github.com/harbor/lighthouse/releases/download/v1.0.0/lighthouse.zip` and attach the ZIP to that release.

The game checks the repository manifest, API, minimum game version and release URL before offering installation. After confirmation it checks the ZIP and its files, including that the two manifests have the same JSON content. Publish each update with a new version. A repository with only source code needs a packaged release before players can use this flow.

### Add a model to Builder

Set `min_game_version` to `0.2.1-beta` or later and add a `build` object to an entry in `models`.

```json
{
  "id": "workshop-printer",
  "name": "Workshop printer",
  "asset": "models/printer.glb",
  "icon": "icons/printer.png",
  "build": {"section": "Studio", "command": "open-dashboard"}
}
```

Choose Garden, Studio, Media, Storage or Homeware. The optional command must match an ID in the same manifest's `commands`. While the plugin is enabled, the item appears in Builder and clicking it on the island runs the command. A local dashboard command uses the plugin's declared and approved loopback service. ZIPs can supply a self-contained GLB in metres, up to 6 m wide, 4 m high and 6 m deep. The game uses its bounds for placement, selection and walking.

Builder objects persist in the save. Keep the package and model IDs stable so updates can restore their appearance and actions. Disabling or removing the plugin takes it out of Builder and leaves existing pieces as movable placeholders with their saved dimensions. The `icon` at the root of the package manifest supplies the badge in the installed list and plugin settings. A model can supply its own Builder thumbnail.

### Add a local window or HUD widget

For Nooken 0.2.1-beta or later, a plugin with `loopback_http` can contribute a standalone window through `local_service.ui`. Set `entry` to a view ID from `views`. Each view declares a `title`, a fixed JSON `data` path or an `image` ID, and optionally `refresh` in seconds from 0.2 to 60. In `images`, each image ID maps to its approved `path` and accessible `alt` text. The declared `local_service.command` opens the entry view by returning `open_local_page`. The game's Paint controls inherit the player's interface theme.

The service returns a JSON object under 16 KiB. Optional `buttons` link to declared `view` IDs or set `refresh: true`. Each button provides a `label` and can name an Ink `icon`. Mark one view button `primary: true` to highlight the main action. Refresh uses a round icon with the label as its accessible name. Use `blocks` to lay out the window.

| Block type | Fields |
| --- | --- |
| `text` | `text` |
| `summary` | `title`, `status`, `detail`, fractional `progress`, optional `facts` as below and optional `image`, `view` and image cache `key` |
| `facts` | `items` with up to six short `label` and `value` pairs. The same array can appear under a summary as `facts`. |
| `table` | Optional `title`, up to four `columns` with `label` and optional `numeric: true` for right alignment, and up to ten `rows` with `cells` and optional `active: true`. A cell is a string or an object with `text`, optional hex `color` and optional `badge`. |
| `tiles` | `title`, `note`, and `items` with `label`, `value`, `note`, `detail`, hex `color`, `active` and `description` |
| `form` | `label`, `placeholder`, `submit`, `action`, and optional next view ID in `next` |
| `select` | `label`, `items` with `label` and `value`, `selected`, `submit`, `action`, `next`, and optional `remove` action |

Send preformatted strings including units for facts and table cells. Use `null` for an unavailable reading. The host shows a dash and keeps zero values like `"0 °C"` visible.

Forms and choices submit JSON with `action` and `value` to the fixed `ui.action` loopback path after the player submits. Return HTTP 200 for success or an `error` string in the response. Installation review lists the endpoint with write access. Data and images use redirect-free GET requests. Images must be PNGs up to 1024 pixels per side and 4 MiB. Image polling pauses when the player pauses or closes the view.

Declare `ui.widget` with a `title` to register a card in **Edit HUD → Widgets** while the plugin is enabled. Its primary action opens the entry view. An optional `shortcut` view ID and `icon` add a second action. Return `widget` in the response to `status_path` with a `title` and optional `status`, `detail` and fractional `progress`. The status sits beside the percentage. The compact layout keeps the reading and shortcut visible and puts extra detail in the tooltip. The host applies the player's visibility, ordering and widget style. Add up to six short `notes` for hover and screen readers. Optional `tone` values `warning` and `error` change the status tint. In the standard HUD style, packages can supply scoped `widget_surface`, `widget_edge`, `widget_ink`, `widget_muted`, `widget_track`, `widget_accent`, `widget_warning` and `widget_error` colors. The player's **Use game theme** selection takes priority.

For illustrated cards, set `ui.widget.image` to an ID in `ui.images`. At illustrated widths (360 px by default), the host reserves space above the card for transparent artwork. Send `"art": {"key": "af01"}` inside the status widget for a still, or add `"columns": 6, "rows": 5, "fps": 10` for a row-major sprite sheet. Use a new 1–64 digit hex key whenever the image or its layout changes. The host sends that key as a quoted `If-Match` tag to the declared image path. Return HTTP 412 if the tag is stale. The PNG must fit the normal 1024 × 1024 and 4 MiB limits and divide evenly into at most 64 cells at 1–24 frames per second. Hidden cards stop playback, reduced motion keeps a still frame, and missing artwork falls back to the package icon. No image URL comes from the status response.

## Package format

Put `plugin.json` at the root of a ZIP. This example declares one model and its icon.

```json
{
  "id": "example.seaside",
  "name": "Seaside pieces",
  "version": "1.0.0",
  "api": 1,
  "min_game_version": "0.1.0-beta",
  "description": "A small lighthouse for the island.",
  "models": [
    {
      "id": "lighthouse",
      "name": "Lighthouse",
      "asset": "models/lighthouse.glb",
      "icon": "icons/lighthouse.png"
    }
  ]
}
```

- Give your package a unique, stable, dotted ID such as `yourname.seaside`. Use lowercase letters, digits, hyphens, and underscores, and begin each segment with a letter or digit. Nooken reserves the `nooken.` namespace for first-party plugins.
- `name`, `version`, `api`, and `min_game_version` are required. Give each plugin release its own version and set `api` to `1`. `description` and a package-level `icon` are optional.
- Set `min_game_version` to the earliest Nooken release that includes every base feature the plugin uses. Use a version such as `0.1.0-beta` or `0.1.0`. Nooken compares the three numbers and orders the beta before the final release of the same version. Find the running version under **Settings → System → Game updates**.
- The game checks the requirement before installing or replacing a ZIP, including installs through the terminal. After a game rollback, an incompatible ZIP stays in the profile with its approval and cannot activate. Updating to a compatible game restores the approval for the same ZIP.
- When the game adds a plugin-facing feature, advance the base version in project.godot. Use `min_game_version` to declare the first release with the features a package uses.
- Windows executables and macOS bundles use the version from project.godot for their release metadata. [Godot Windows exporter](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformwindows.html#class-editorexportplatformwindows-property-application-product-version) · [Godot macOS exporter](https://docs.godotengine.org/en/stable/classes/class_editorexportplatformmacos.html#class-editorexportplatformmacos-property-application-short-version)
- Each contribution has a unique lowercase `id` starting with a letter, a display `name`, and an optional `icon` path. IDs are unique across all groups in one package. Icons are static PNGs up to 256 × 256 with compressed metadata such as embedded ICC profiles removed.
- Use relative, case-sensitive paths inside the archive. Use letters, digits, hyphens, underscores, and dots in filenames and folder names. A package can include up to 20 contributions and 64 ZIP entries, up to 16 MiB compressed and 24 MiB expanded. An optional `LICENSE`, `LICENSE.txt`, or `README.txt` can go at the root.

| Manifest array | Extra fields | In the game |
| --- | --- | --- |
| `commands` | A `wasm` module on the package | Choose **Run** to send the command ID to the module. |
| `models` | `asset` pointing to a GLB | Choose **Place nearby** to display the model in the current area. |
| `characters` | `asset` pointing to a GLB | Choose **Place nearby** to display a static character. |
| `playable_characters` | `asset` pointing to a GLB with all 26 required clips | Open the installed plugin in Settings, select **Preview**, then choose **Play as character**. |
| `wearables` | `asset` pointing to a GLB and `socket` | Choose **Wear** to attach the model. Supported sockets are `left_wrist`, `right_wrist`, and `head`. |
| `viewers` | `extensions`, a `wasm` module, and `file_preview` permission | File details offers the matching viewer as a preview action. |

### Saved locations

Set `locations` to an array with one JSON path in the package's `locations/` directory. Create the file using the Rust SDK's [location types](../sdk/rust/README.md#saved-locations). Location packages need Nooken 0.1.0-beta or later. The location contribution uses ordinary gameplay and needs no permission.

A location declares its stable ID, its name in Travel, an entrance floor, a host environment, and up to four floors. The host creates the first destination when the package is enabled. Players can create more copies from Travel. Each destination owns its floor layouts and saves. Keep the location and floor IDs stable in updates.

Use `room` for an enclosed room or `waterfront` for a 32 × 24 metre indoor floor with curtains, windows and office furniture. Give each floor a lobby position and up to 200 stock Builder pieces. Pieces can use local support and computer links. A waterfront floor can point to another floor in the same location for elevator travel. Nooken chooses the closest working elevator at the other end and uses the lobby if the player removes the lift.

The host validates the layout and keeps furnishing records when a player disables or removes a package. JSON entries under `locations/` can be up to 128 KiB. See [Office's Rust source](https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/office/) for a two-floor package.

### Translations

Add a `translations` object to `plugin.json`. Use the game locale as the key and each original label or message as the lookup key. Keep package and contribution IDs the same in every language.

```json
"translations": {
  "pt_BR": {"Seaside pieces": "Peças litorâneas", "Lighthouse": "Farol"},
  "zh_CN": {"Seaside pieces": "海滨物件", "Lighthouse": "灯塔"}
}
```

The host uses these strings for plugin names and descriptions, contribution names, notifications, and HUD status lines. The original text is the fallback when a language or string is missing. When a package declares translations, its Wasm events also include `locale` so it can format dynamic content and file previews in the player’s language.

### Models and wearables

Export a self-contained binary glTF 2.0 (`.glb`) with one scene, static triangle meshes, core glTF materials, and embedded PNG textures. Turn off Blender custom properties, animations, skins, morph targets, cameras, and glTF extensions. Keep each GLB at most 8 MiB, with at most 48 nodes, 24 meshes, 40 surfaces, 90,000 vertices and 75,000 triangles including mesh instances. Each primitive can reference up to 90,000 indices. Playable characters keep the 30,000-triangle cap. Embedded textures may be up to 1,024 pixels per edge and 2,097,152 pixels total per GLB.

The game scales down placed models to fit within 2.4 m in height and 0.66 m in horizontal radius. A wearable keeps its authored origin. Place that origin at the attachment point when modeling and keep the geometry within 0.34 m for a wrist or 0.62 m for the head. Placed and worn add-on models are temporary displays. They go away when their plugin is disabled or the play session ends.

### Playable characters

To make your own character, put `plugin.json` and the referenced GLB at the root of your ZIP. An optional `icon` uses the same PNG format as other contributions.

```json
{
  "id": "yourname.shore-crew",
  "name": "Shore Crew",
  "version": "1.0.0",
  "api": 1,
  "min_game_version": "0.1.0-beta",
  "playable_characters": [
    {"id": "moss", "name": "Moss", "asset": "moss.glb"}
  ]
}
```

Bake your character’s animation clips into the GLB. The game selects them by name for movement, interactions, poses, and travel. Both ZIP installation and agent inspection check every playable GLB and list missing required clips. A rejected update keeps the installed version. Use a separate static GLB for any Builder figure, prop, or wearable. [Animation and export guide](CharacterAnimations.md)

### File viewers

Declare up to 16 lowercase extensions per viewer, without the leading dot. The game matches them case-insensitively against the filename of an imported island copy.

```json
{
  "id": "example.print-notes",
  "name": "Print notes",
  "version": "1.0.0",
  "api": 1,
  "min_game_version": "0.1.0-beta",
  "wasm": "viewer.wasm",
  "permissions": ["file_preview"],
  "viewers": [{"id": "notes", "name": "Read print notes", "extensions": ["printnote"]}]
}
```

Open File details with a right-click or F to find the matching preview action. Clicking a file on the island opens it with its default desktop app. The game sends `file_open` when the player uses the plugin viewer. `data` gives the viewer ID, filename, lowercase extension, total byte `size`, the first 8 KiB in `base64`, and a boolean `truncated`. The module receives the imported copy’s prefix without a local path or filesystem access. Return `{"preview":{"title":"Print notes","text":"Preview text"}}` to draw a title and up to 8,000 characters of plain text in the game’s viewer.

The game prefers a bundled viewer when it recognizes the extension. Other viewers are ordered by plugin ID and contribution ID. To choose a different one, set the extension’s preference in `game.local.toml`. The game uses it the next time it chooses a preview action. If that viewer is unavailable, the next matching enabled viewer is selected.

```toml
[plugins.file_viewers]
printnote = "example.print-notes:notes"
```

### Shared UI

Nooken builds the controls for plugin commands, items, HUD statuses and file previews. Updating the host theme also updates installed packages. Use a short verb for a command, include a plain-text label with every icon and leave room for translated text. [Plugins UI guide](ui-preview.html#guide-plugins)

The host uses the `COMPACT` recipe for a contribution button and `CAPTION` for its label and HUD status. To customize both, change `font_caption` under `[ui.metrics]` in the player's local patch. The [metric catalog](../game/config.d/ui-metrics.toml) lists the supported values. Bound controls update in place. Built-in plugins should call [Paint](../game/ui/paint.gd) with named tokens and use scoped roles with a shared fallback.

Release every new UI plugin with a [published browser guide](ui-preview/README.md#publish-a-ui-plugin-guide).

### Plugin colors

A package can declare `colors` with `shared`, `light`, and `dark` tables. Each role accepts a hex color or a reference to a game color variable such as `"$dialog_surface"`. The game uses these roles in plugin views. For ZIP add-ons, the file preview uses `paper` for the window, `white` for the content, and `ink` and `soft` for text. Plugin settings and the HUD also use scoped roles, including `fog`, `mint`, and `pine`. Roles without a declared color inherit the corresponding game role.

To recolor another plugin in a ZIP, declare `color_overrides` keyed by its full plugin ID. A theme package can omit `wasm`.

```json
{
  "id": "example.workshop-theme",
  "name": "Workshop theme",
  "version": "1.0.0",
  "api": 1,
  "min_game_version": "0.1.0-beta",
  "color_overrides": {
    "example.seaside": {
      "dark": {"paper": "#172a32", "ink": "#ffe4a8"}
    }
  }
}
```

The game’s palette overrides take precedence over enabled theme packages. If multiple theme packages set the same role, the first by plugin ID wins. Then come the author’s colors and the shared game fallback. Local TOML colors reload in the open game.

```toml
[ui.colors]
my_preview_ink = "#f3ad6e"

[ui.palette.dark.plugins.example.seaside]
ink = "$my_preview_ink"
fog_hover = "#466171"
```

Use a suffix such as `_hover`, `_pressed`, or `_focus_border` to customize a control state. `_pressed` also applies while the pointer is over the pressed button. Use `_hover_pressed` in the same palette layer for a distinct color in that state.

### Shared host themes

A code-free ZIP can style shared Paint controls across Nooken. Give `plugin.json` a `host_theme` object with `colors`, `metrics`, or both. The player enables the package in Settings → Integrations → Plugins. See the [Neutral UI manifest](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/neutral-theme/plugin.json) for a complete example.

Colors use `shared`, `light`, or `dark` tables of opaque `#RRGGBB` values. Use the bundled [shared](../game/config.d/ui-shared.toml), [light](../game/config.d/ui-light.toml), and [dark](../game/config.d/ui-dark.toml) Paint roles as keys. Use a dotted key for a scoped role such as `settings.navigation`. A theme can set `button_face` for the default button fill and `button_focus` for the keyboard focus outline. Plugin-specific palettes use `color_overrides`. Metrics accept every key in the [Paint catalog](../game/config.d/ui-metrics.toml) as a whole number within its documented bounds.

Explicit Stock settings and local TOML values take precedence. If several approved packages set a role or metric, the first by plugin ID wins. A plugin’s scoped color still takes precedence over its shared fallback. Bound controls update when you enable, disable, or remove a theme.

New and replacement theme ZIPs must keep dialog text and button labels at 3:1 contrast or higher in both appearances. The installer checks supplied roles together with the bundled colors for roles the theme leaves alone. It reports which text fails and in which appearance.

## Interface recipes

[Neutral UI](https://github.com/nooken-dev/nooken-plugins/releases/download/neutral-theme-v1.0.5/neutral-theme.zip) maps shadcn/ui's Neutral tokens and component states to Paint. It uses Geist, a leading navigation list with the same categories in the compact picker, and outlined controls with a visible keyboard ring. Its `hud.shortcut_pressed` role keeps held HUD buttons in the neutral palette. Install and enable Neutral UI through Plugins on a game build that includes its Paint weight range, or try it in the [offline UI guide](ui-preview.html#guide-plugins). [shadcn/ui theming](https://ui.shadcn.com/docs/theming) · [Theme source](https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/neutral-theme/)

Add an `interface` object to `host_theme` with `version: 1` to lay out common UI surfaces and use your own typeface and symbols. The archive can contain the manifest, its declared fonts, one declared PNG package icon, and documentation. The host renders the controls and owns their actions, content, and keyboard behavior. Interface recipes carry no scripts, network permissions, or references to required add-ons. [Neutral UI manifest](https://github.com/nooken-dev/nooken-plugins/blob/main/plugins/neutral-theme/plugin.json)

| Recipe field | Supported values |
| --- | --- |
| `fonts` | Supply `body`, `heading`, or both. Each entry references a single `.ttf` or `.otf` file in `fonts/` up to 1 MiB. Bundle redistribution notices for the fonts you ship. Missing glyphs use the game's fallbacks. |
| `icons` | Supply 24 × 24 SVG stroke paths by stable Ink symbol name. Use path commands and coordinates from −48 to 72. Each path can contain up to 1,024 characters. The host supplies stroke paint and falls back to its registered icon for absent symbols. Use the `time_*` and `weather_*` symbols to replace the illustrated Environment tiles. |
| `layout.menu` | Set `anchor` to `left`, `center`, or `right`, and `align` to `top`, `center`, or `bottom`. `navigation` accepts `rail`, `leading`, `trailing`, `top`, or `picker`. The picker keeps all destinations accessible on compact screens. Set `chrome` to `stock` or `plain`. `width` accepts the `book_width` or `book_wide_width` metric. `slots` can order `trail`, `header`, `navigation`, `body`, and `footer`. Missing slots retain their order after the listed slots. |
| `layout.pages` | Override `layout.menu` fields for specific host route IDs. For example, `build_catalog` can use `book_wide_width` while the rest use the standard width. Missing routes require no fallback declarations. |
| `layout.hud` | Choose `top_anchor` from `top_left`, `top_center`, and `top_right`, and `bottom_anchor` from the corresponding bottom positions. Set `labels` to show shortcut names. Use `pocket_shape` with `round` or `control` for the quickbar. The host fits the result around occupied HUD space. |
| `layout.menus` | Order host destinations in `settings`, `island`, `hud_top`, or `hud_bottom`. In Nooken 0.1.0-beta, use `desktop` for window and dock preferences and `hud` for Island HUD. The host ignores unavailable IDs and appends new destinations in their usual order. Player-saved and managed HUD arrangements take precedence over the recipe's default order. |
| `layout.controls` | Set `bevels` and `shadows` to control depth, `icon_corners` to `round` or `square`, `icon_stroke` to 1–3 units on the icon grid, and `motion_scale` to 0–4. The player's reduced-motion and explicit duration settings still apply. |
| `layout.window` | Style game-drawn desktop window decorations such as the title bar, frame, title and icon sizes, and shadow. Use the corresponding `[desktop.windows]` keys, physical units, and bounds. Set `action_side` to `leading` or `trailing` and `title_alignment` to `left`, `center`, or `right`. Explicit desktop window settings take precedence. |
| `components` | Give shared controls their own geometry and state-specific palette roles. The game's controls and host-rendered add-on controls pick up the same recipes. |

The recipe may also supply `host_theme.colors` with `shared`, `light`, and `dark` roles and set the bounded keys in [Paint metrics](../game/config.d/ui-metrics.toml). Recipes accept `#RRGGBB` or `#RRGGBBAA`. When more than one full interface is enabled, the first by plugin ID supplies the layout, fonts, icons, and its Paint overrides. Color-and-metric themes can fill roles that the active interface leaves open. Local Paint overrides still win. Optional future metric keys are ignored by older hosts that support this recipe version.

Adjust the active recipe locally in `game.local.toml` under `[ui.interface.menu]`, `[ui.interface.hud]`, `[ui.interface.menus]`, `[ui.interface.controls]`, `[ui.interface.window]`, or `[ui.interface.components]`. Save the file to apply changes. To recover the stock interface from an unreadable recipe, set `allow_theme_packages = false` under `[ui.interface]`. Theme packages stay installed and their approvals are preserved.

To distribute a variant, copy the Neutral UI source folder, give your manifest a unique ID, and edit its roles, paths, and layout. From the repository root, use `python3 scripts/package_interface_theme.py --source /path/to/theme --output /path/to/theme.zip`. After replacing a theme ZIP, enable the new version in Plugins.

#### Paint components

Component IDs describe what a control does. Use `button` for action buttons and `button.primary`, `button.cancel`, `button.danger`, `button.quiet`, or `button.close` for their variants. Use `choice`, `navigation`, `toggle`, or `toggle_thumb` for interactive parts and add `.selected` to a choice or navigation item or `.on` to a toggle or thumb. Other shared parts include `dropdown`, `field`, `dialog`, `card`, `popup`, and `tooltip`. Variants inherit values from their base ID. Older hosts ignore component IDs and metric names they have yet to register.

Set `radius` with a `radius_*` metric, `padding_x` and `padding_y` with `space_*` metrics, and `border_width` with a `line_*` metric. Use zero for a flush edge, zero padding, or a square corner. An explicit local value for the underlying stock metric takes priority. Under `states`, set `fill`, `ink`, and `border` to existing or package-defined palette roles. Each state may specify its own `border_width`. The supported state names are `normal`, `hover`, `pressed`, `hover_pressed`, `disabled`, `read_only`, and `focus`. A control uses the states that it implements. Focus draws an outline and retains a visible width. A missing recipe value uses the corresponding stock behavior.

```json
{
  "components": {
    "button": {
      "radius": "radius_small",
      "states": {
        "hover": {"border": "button_focus", "border_width": "line_rule"}
      }
    },
    "button.primary": {
      "states": {
        "pressed": {"fill": "active", "ink": "active_ink"}
      }
    }
  }
}
```

Place this object alongside `version` inside `host_theme.interface`. A local table such as `[ui.interface.components.button.states.hover]` can replace individual fields. The outline changes live on existing controls while their actions and focus stay in place.

## Rust plugin SDK

Use the `nooken` crate to write a Wasm guest. Implement `Plugin::on_event`, match on typed `Event` variants, and return an optional `Reply`. The `contribution_ids!` macro ties command and viewer enums to stable manifest IDs. The `export_plugin!` macro supplies the Wasm entry points and JSON transport. [SDK setup](../sdk/rust/README.md) · [API reference](https://docs.rs/nooken)

## Dependency setup

Use the optional `setup` object to document requirements in the plugin settings.

~~~json
{
  "setup": {
    "ubuntu_packages": ["python3"],
    "publisher": {
      "name": "Publisher name",
      "url": "https://example.com/install",
      "command": "publisher-cli setup"
    }
  }
}
~~~

List up to eight exact Ubuntu package names using lowercase letters, digits and interior hyphens. On Ubuntu with standard archive sources, a player can open the native APT transaction in Terminal. APT uses the Ubuntu archive keyring, restricts sources to the standard Ubuntu archive, shows dependencies, and handles administrator authentication. Setup never changes APT sources or imports keys. Other distributions can use the publisher instructions.

The optional `publisher` entry displays the publisher name and HTTPS setup page. Its optional single-line `command` is copied only by a player action. The host treats that text as untrusted and does not execute it. Plugins and MCP clients have no setup execution API. For a local service with setup instructions and a status endpoint, the game opens the plugin settings if the player requests its page before the service is reachable.

## Loopback services and visitors

Nooken 0.1.0-beta supports ZIPs that connect to a local companion. Declare `loopback_http` and a `local_service` with a port from 1024 to 65535. The host displays the exact URLs with the permission before the player enables the package.

~~~json
{
  "permissions": ["loopback_http"],
  "local_service": {
    "port": 37453,
    "status_path": "/activity",
    "page_path": "/dashboard",
    "command": "open-dashboard"
  },
  "commands": [{"id": "open-dashboard", "name": "Open dashboard"}],
  "visitor": {"name": "Island companion", "asset": "companion.glb", "command": "open-dashboard"}
}
~~~

Use either path or both. Paths start with a slash and contain only letter, digit, hyphen and underscore segments. The host polls `status_path` about every two seconds with GET and `Accept: application/json`. The service runs separately on IPv4 loopback. Nooken passes a successful UTF-8 JSON response of up to 2048 bytes as `Event::LocalResponse { body: Some(...) }`, or `None` when unavailable. The HTTP client follows no redirects. When the player runs the matching command, `Reply::open_local_page()` asks Nooken to open the declared page in its hosted Linux or WSL browser.

A visitor uses a self-contained GLB in the ZIP. `Reply::visitors` replaces the package's list with up to four named instances. Supply stable ASCII identifier IDs and a `VisitorState` of `Ready`, `Thinking`, `Working`, `Replying`, or `Attention`. Mark a temporary visitor as a helper to get the crew's arrival and departure behavior. For rigid artwork, name optional joint meshes `Head`, `ArmL`, `ForearmL`, `HandL`, `ArmR`, `ForearmR`, `HandR`, `ThighL`, `CalfL`, `FootL`, `ThighR`, `CalfR`, or `FootR` to follow the crew rig. Each visitor runs the manifest command on interaction. Disabling the package cancels local requests and removes its visitors.

## WebAssembly events

Put the path to a core WebAssembly module in `wasm`. List the events you subscribe to in `events` and the privileges you need in `permissions`. The game runs Wasm on a background worker. Each event gets a fresh instance, and the module uses only the input and output described here. Compile for `wasm32-unknown-unknown` when using Rust. The guest requires exported `memory`, an import-free module, and an explicit entry point in place of a Wasm start function.

| Event | How it runs | Fields in `data` |
| --- | --- | --- |
| `enabled` | Sent when the plugin becomes active. | Empty object |
| `command` | Sent when the player chooses **Run**. | `command` is the manifest command ID. |
| `file_open` | Sent to the selected viewer when the player uses the plugin preview. | `viewer`, `filename`, `extension`, `size`, `base64`, and `truncated`. |
| `area_entered` | Subscribe to receive changes of area. | `indoors` is a boolean. |
| `item_used` | Subscribe to receive supported island item interactions. | `kind` is the item kind. |
| `interval` | Subscribe to receive a tick about every two seconds. | Empty object |
| `walking_path_drawn` | Subscribe to completed in-game walking drags. | `points` is an ordered list of up to 256 pixel pairs `[x, y]` relative to the initial press, with positive x to the right and positive y down. |

An event is UTF-8 JSON. A command can receive `{"api":1,"event":"command","data":{"command":"hello"}}`. When `system_metrics` is allowed, the top-level `metrics` object carries `cpu_percent`, `memory_total_bytes`, `memory_available_bytes`, `disk_total_bytes`, and `disk_available_bytes`. Unavailable readings are `null`.

| Permission | Use |
| --- | --- |
| `system_metrics` | Include aggregate CPU, memory, and disk measurements in the event sent to the module. |
| `file_preview` | Receive a bounded sample of a matching file during an explicit open. |

A reply can include a `notice` of up to 140 characters, a HUD `status` of up to 80 characters, or the built-in `sound` value `star_chime` without requesting a permission. An empty `status` clears the line. Walking events and theme fields also work without a permission.

For each invocation, the host calls `nooken_alloc(len: i32) -> i32` and writes the event at the returned byte offset. It then calls `nooken_event(ptr: i32, len: i32) -> i64`. Return `0` for no reply, or pack the reply pointer in the high 32 bits and length in the low 32 bits. A reply is a UTF-8 JSON object, such as `{"notice":"Hello from an add-on!"}`. The guest module can be up to 1 MiB. Each event and reply can be up to 16 KiB. Each invocation has up to 8 MiB of linear memory and 500,000 Wasmi fuel units.

### Recognize a walking gesture

Include these fields in your package manifest.

```json
{
  "wasm": "shapes.wasm",
  "events": ["walking_path_drawn"]
}
```

A walking drag starts with a press on open ground. The host sends the samples once on release or when the drag reaches its length limit. The list starts at `[0, 0]` and follows the pointer, including over blocked ground. Use the order and geometry of the samples for recognition. Long strokes are thinned to fit the API. Clicks, keyboard movement, and drags canceled by menus or orbiting produce no event.

Return `0` for an unrecognized shape or `{"sound":"star_chime"}` for a match.

## Build the Hello Island sample

The Hello Island sample implements the SDK's `Plugin` trait. Its **Say hello** command returns a notification and a HUD status line in the same reply. Use it as a minimal example for your own Rust guest. [Manifest](../tests/plugins/fixtures/hello/plugin.json) · [Rust source](../tests/plugins/fixtures/hello/src/lib.rs)

From the Nooken checkout, run these commands with Rust 1.94 or later and Python 3.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tests/plugins/fixtures/hello/Cargo.toml \
  --target wasm32-unknown-unknown --target-dir target/plugins/hello
python3 -m zipfile -c target/plugins/hello-island.zip tests/plugins/fixtures/hello/plugin.json \
  target/plugins/hello/wasm32-unknown-unknown/release/nooken_hello.wasm
```

Import `target/plugins/hello-island.zip` in **Settings → Integrations → Plugins**. Enable **Hello Island**, open its settings, then choose **Run** next to **Say hello**. Return to the island to see the status line. Share the same ZIP with other players.
