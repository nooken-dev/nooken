# Nooken plugins

Use **Settings → Integrations → Plugins → Install from ZIP…** to install a plugin. Review its permissions and select **Enable**. Open its entry in Plugins to use its commands, place models and characters, or preview playable characters.

Trusted location extensions register a location type with Travel. Keep the type ID and floor template IDs stable across releases. Set `default_instance` to `false` for a new type that starts empty, and use `starter_layout(areas)` to furnish each saved destination. The host supplies a map from floor templates to that destination's saved area IDs and commits the returned layout together with the location. Use those area IDs for furnishing, navigation, and per-floor preferences. See the [Office](../plugins/office/godot/plugin.gd) and [Moon](../plugins/moon/godot/plugin.gd) extensions.

Find the first-party source packages, supported builds and packaging commands in the [plugin source index](../plugins/README.md).

**Hermes Agent** starts its gateway in the background when the extension loads in the Linux or WSL desktop player. On a fresh setup, Hermes comes over and asks for help. Click or right-click her, or use **E** when **Set up Hermes** appears. Nooken opens the official [Hermes Webapp](https://hermesagent.com/docs/user-guide/desktop#use-the-desktop-workspace-from-a-browser) inside its hosted browser. Follow the Webapp’s steps to connect a provider. Once Hermes reports a connected provider, she stops following you. Use the same browser for chat, approvals, settings, and run controls. Her pose reflects Hermes activity.

Install a version of [Hermes Agent](https://github.com/NousResearch/hermes-agent) with `hermes webapp` on the machine running Nooken. For Windows, install Hermes in the PuffinBay WSL distribution. Nooken looks for `hermes` on `PATH` and in `~/.local/bin`. Set `NOOKEN_HERMES_EXECUTABLE` to its absolute path if Hermes is installed elsewhere. The plugin uses Hermes’s normal local profile and sign-in. It asks Hermes to start the gateway as needed and leaves active Hermes sessions running when you close the game. To connect to an existing official Webapp, set `[plugins.hermes].dashboard_url` to its HTTPS or loopback HTTP address. That configuration uses the selected server’s own sign-in and setup.

Enable the [Nooken event observer](../plugins/hermes/observer/puffin-bay/) in the Hermes profile to see its activity on the island. From the Nooken source directory on Linux or WSL, install the two files and enable the plugin.

```sh
hermes_profile="${HERMES_HOME:-$HOME/.hermes}"
install -d -m 700 "$hermes_profile/plugins/puffin-bay"
install -m 600 plugins/hermes/observer/puffin-bay/plugin.yaml \
  plugins/hermes/observer/puffin-bay/__init__.py "$hermes_profile/plugins/puffin-bay/"
hermes plugins enable puffin-bay
```

Restart a running Hermes gateway to load the observer. Use the matching `HERMES_HOME` when launching Nooken for a non-default Hermes profile. Hermes and each delegated subagent share the island crew’s walk, arrival and departure spell, and status bubble. The **Thinking** bubble follows model activity and the laptop comes out when a tool runs. Hermes approaches you when a question or approval needs a response and can signal beside an open app. Click her or use **E** when **Respond to Hermes** appears to answer in the Webapp. The observer uses [Hermes lifecycle hooks](https://hermesagent.com/docs/developer-guide/observer-hooks) to write a bounded local feed under `plugin-data/puffin-bay/events` for those cues and short redacted reply previews. The full conversation stays in Hermes.

Hermes starts enabled when the extension is included. Set `hermes_enabled = false` under `[plugins]` to default to disabled for profiles without a saved choice. Disabling the Nooken plugin removes the visitor and stops its activity updates.

**Moon** adds [rocket travel and a lunar outpost](IslandGuide.md#fly-to-the-moon). It starts enabled in builds that include it. Use `moon_enabled = false` under `[plugins]` to change the initial choice for new profiles. Disabling Moon in Settings returns you to Island and keeps your lunar rooms, furnishings and reserved pocket items in the save.

**Office** adds a [two-floor workplace](IslandGuide.md#visit-the-office) to the dock and Travel. It starts enabled when included in the build. To change the initial choice for profiles without a saved preference, set `office_enabled = false` under `[plugins]`. Turning Office off in Settings returns you to Island. Both floors and any items reserved in Pockets stay in your save for the next time you enable Office.

**Christmas in Nooken** adds 24 pieces to **Builder → Christmas**. Place them individually or start with **Village square**, **Cocoa break**, or **New Year’s Eve**. Enter the Candy cottage or Alpine lodge to furnish each room. Hang the wreath and fairy lights on a wall, and use a table for the small decorations. The clock shows local time. Fireworks need outdoor space.

The collection is enabled by default when included in the build. Set `christmas_enabled = false` under `[plugins]` to start with it disabled on profiles with no saved choice. Use **Settings → Integrations → Plugins** to change it during play. Turning it off hides the collection and pauses its decorations. Existing objects, rooms, and their contents remain usable. A build without the extension retains seasonal objects in the save and needs the extension to draw their artwork. Reduced motion steadies the decorations and hides firework bursts.

The bundled **Nooken Watch** and **VR Headset** are enabled by default. You can disable either during play and re-enable it to restore your saved wear choice. Disabling **VR Headset** hides 3D app screens and releases their controls. Running apps remain available in flat windows and the dock, and 3D placements return when you wear the headset again.

**Snapmaker U1** reads a paired Moonraker printer and shows job progress, temperatures and available camera frames. The linked printer prop and HUD reflect the reported printer status.

**Tailscale** adds a pendant and in-game controls for the local Tailscale client. The extension uses the computer's existing client and account.

## Install from the terminal

With a single Linux or PuffinBay WSL island running and game agent tools enabled, run this from the directory containing your downloaded add-on ZIP.

```sh
~/.local/bin/nooken-mcp --install-plugin ./harbor-notes.zip
```

Open **Settings → Integrations → Plugins** to review and enable the add-on. In a prepared source checkout, run `bash platform/linux/mcp/launch.sh --install-plugin /path/to/plugin.zip` from the repository root. Use the game’s ZIP installer to replace an installed version.

## Package format

Put `plugin.json` at the root of a ZIP. This example declares one model and its icon.

```json
{
  "id": "example.seaside",
  "name": "Seaside pieces",
  "version": "1.0.0",
  "api": 2,
  "min_game_version": "1.1.0",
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

- Give your package a unique, stable, dotted ID such as `yourname.seaside`. Use lowercase letters, digits, hyphens, and underscores, and begin each segment with a letter or digit. Nooken reserves the `puffin.` namespace for first-party plugins.
- `name`, `version`, `api`, and `min_game_version` are required. Give each plugin release its own version and set `api` to `2`. `description` and a package-level `icon` are optional.
- Set `min_game_version` to the earliest Nooken release that includes every base feature the plugin uses. Use three numbers such as `1.1.0`. Nooken compares them numerically and accepts that release and later releases that support the package API. Find the running version under **Settings → System → Game updates**.
- The game checks the requirement before installing or replacing a ZIP, including installs through the terminal. After a game rollback, an incompatible ZIP stays in the profile with its approval and cannot activate. Updating to a compatible game restores the approval for the same ZIP.
- API 1 packages need a new release with API 2 and a minimum game version. Older Nooken builds reject API 2 packages. The package manifest changed, and the Wasm events and ABI are the same.
- When the game adds a plugin-facing feature, advance the base version in project.godot. Keep existing features available to the supported plugin API. Advance the API when dropping compatibility with packages that depended on those features.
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

Export a self-contained binary glTF 2.0 (`.glb`) with one scene, static triangle meshes, core glTF materials, and embedded PNG textures. Turn off Blender custom properties, animations, skins, morph targets, cameras, and glTF extensions. Keep each GLB at most 8 MiB, with at most 48 nodes, 24 meshes, 40 surfaces, and 30,000 triangles including mesh instances. Embedded textures may be up to 1,024 pixels per edge and 2,097,152 pixels total per GLB.

The game scales down placed models to fit within 2.4 m in height and 0.66 m in horizontal radius. A wearable keeps its authored origin. Place that origin at the attachment point when modeling and keep the geometry within 0.34 m for a wrist or 0.62 m for the head. Placed and worn add-on models are temporary displays. They go away when their plugin is disabled or the play session ends.

### Playable characters

Try the [Harbor Robot ZIP](../game/assets/art/samples/addons/harbor-robot.zip). Install and enable it, open **Harbor Robot** in Plugins, choose **Preview**, then select **Play as character**. The choice is saved per island profile. Choose Kitt in the same preview to switch back. If a character becomes unavailable, Nooken uses Kitt until the character is enabled again or you select another one. Replacing a ZIP requires fresh approval. Keep the package and contribution IDs stable to carry the selection across versions.

To make your own character, copy the [sample manifest and model](../plugins/harbor-robot/). Put `plugin.json` and the referenced GLB at the root of your ZIP. An optional `icon` uses the same PNG format as other contributions.

```json
{
  "id": "yourname.shore-crew",
  "name": "Shore Crew",
  "version": "1.0.0",
  "api": 2,
  "min_game_version": "1.1.0",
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
  "api": 2,
  "min_game_version": "1.1.0",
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

The [Plugins chapter of the UI guide](ui-preview.html#guide-plugins) covers sizes, color roles, states and examples. Installed API 2 packages supply content. Nooken builds the controls for commands, items, HUD statuses and file previews. Updating the host theme also updates existing packages. Use a short verb for a command, include a plain-text label with every icon and leave room for translated text.

The host uses the `COMPACT` recipe for a contribution button and `CAPTION` for its label and HUD status. To customize both, change `font_caption` under `[ui.metrics]` in the player's local patch. The [metric catalog](../game/config.d/ui-metrics.toml) lists the supported values. Bound controls update in place. Built-in plugins should call [Paint](../game/ui/paint.gd) with named tokens and use scoped roles with a shared fallback.

Release every new UI plugin with a [published browser guide](ui-preview/README.md#publish-a-ui-plugin-guide).

### Plugin colors

A package can declare `colors` with `shared`, `light`, and `dark` tables. Each role accepts a hex color or a reference to a game color variable such as `"$dialog_surface"`. The game uses these roles in plugin views. For ZIP add-ons, the file preview uses `paper` for the window, `white` for the content, and `ink` and `soft` for text. Plugin settings and the HUD also use scoped roles, including `fog`, `mint`, and `pine`. Roles without a declared color inherit the corresponding game role.

To recolor another plugin in a ZIP, declare `color_overrides` keyed by its full plugin ID and request `theme_overrides`. A theme package can omit `wasm`.

```json
{
  "id": "example.workshop-theme",
  "name": "Workshop theme",
  "version": "1.0.0",
  "api": 1,
  "permissions": ["theme_overrides"],
  "color_overrides": {
    "puffin.snapmaker": {
      "dark": {"widget_chamber": "#172a32", "widget_progress": "#ffe4a8"}
    }
  }
}
```

The game’s palette overrides take precedence over enabled theme packages. If multiple theme packages set the same role, the first by plugin ID wins. Then come the author’s colors and the shared game fallback. Local TOML colors reload in the open game.

```toml
[ui.colors]
my_print_progress = "#f3ad6e"

[ui.palette.dark.plugins.puffin.snapmaker]
widget_progress = "$my_print_progress"
fog_hover = "#466171"
```

Use a suffix such as `_hover`, `_pressed`, or `_focus_border` to customize a control state. `_pressed` also applies while the pointer is over the pressed button. Use `_hover_pressed` in the same palette layer for a distinct color in that state. Plugin-specific Snapmaker roles and defaults are in [ui-snapmaker.toml](../game/config.d/ui-snapmaker.toml).

### Shared host themes

A code-free ZIP can style shared Paint controls across Nooken. Give `plugin.json` the `host_theme` permission and a `host_theme` object with `colors`, `metrics`, or both. The player enables the package in Settings → Integrations → Plugins after reviewing the permission. See the [Harbor Paint manifest](../plugins/harbor-paint/plugin.json) for a complete example.

Colors use `shared`, `light`, or `dark` tables of opaque `#RRGGBB` values. Use the bundled [shared](../game/config.d/ui-shared.toml), [light](../game/config.d/ui-light.toml), and [dark](../game/config.d/ui-dark.toml) Paint roles as keys. Use a dotted key for a scoped role such as `settings.navigation`. A theme can set `button_face` for the default button fill and `button_focus` for the keyboard focus outline. Plugin-specific palettes use the separate `theme_overrides` permission. Metrics accept every key in the [Paint catalog](../game/config.d/ui-metrics.toml) as a whole number within its documented bounds.

Explicit Stock settings and local TOML values take precedence. If several approved packages set a role or metric, the first by plugin ID wins. A plugin’s scoped color still takes precedence over its shared fallback. Bound controls update when you enable, disable, or remove a theme.

New and replacement theme ZIPs must keep dialog text and button labels at 3:1 contrast or higher in both appearances. The installer checks supplied roles together with the bundled colors for roles the theme leaves alone. It reports which text fails and in which appearance.

## Interface recipes

[Neutral UI](../game/assets/art/samples/addons/neutral-theme.zip) maps shadcn/ui's Neutral tokens and component states to Paint. It uses Geist, a leading navigation list with the same categories in the compact picker, and outlined controls with a visible keyboard ring. Its `hud.shortcut_pressed` role keeps held HUD buttons in the neutral palette. Install and enable Neutral UI through Plugins on a game build that includes its Paint weight range, or try it in the [offline UI guide](ui-preview.html#guide-plugins). [shadcn/ui theming](https://ui.shadcn.com/docs/theming) · [Theme source](../plugins/neutral-theme/)

[Clearline](../game/assets/art/samples/addons/clearline.zip) is a calm interface with white pill toolbars, navy ink, hairlines and Hanken Grotesk. It sets `layout.hud.style` to `bars`: a context bar and status bar at the top, Pockets, the dock and Focus at the bottom, and Menu and Settings in one window between them. Install and enable it through Plugins, or try it in the [Clearline chapter of the offline UI guide](ui-preview.html#guide-clearline).

Add an `interface` object to `host_theme` to lay out common UI surfaces and use your own typeface and symbols. Use plugin API `2` with interface recipe `version: 1`. The archive can contain the manifest, its declared fonts, one declared PNG package icon, and documentation. The host renders the controls and owns their actions, content, and keyboard behavior. Interface recipes carry no scripts, network permissions, or references to required add-ons. [Neutral UI manifest](../plugins/neutral-theme/plugin.json)

| Recipe field | Supported values |
| --- | --- |
| `fonts` | Supply `body`, `heading`, or both. Each entry references a single `.ttf` or `.otf` file in `fonts/` up to 1 MiB. Bundle redistribution notices for the fonts you ship. Missing glyphs use the game's fallbacks. |
| `icons` | Supply 24 × 24 SVG stroke paths by stable Ink symbol name. Use path commands and coordinates from −48 to 72. A recipe lists up to 320 symbols and each path can contain up to 1,024 characters. The bar HUD reads its icons from `ui_<name>` symbols and falls back to Ink symbols. The host supplies stroke paint and falls back to its registered icon for absent symbols. Use the `time_*` and `weather_*` symbols to replace the illustrated Environment tiles. |
| `layout.menu` | Set `anchor` to `left`, `center`, or `right`, and `align` to `top`, `center`, or `bottom`. `navigation` accepts `rail`, `leading`, `trailing`, `top`, or `picker`. The picker keeps all destinations accessible on compact screens. Set `chrome` to `stock` or `plain`. `width` accepts the `book_width` or `book_wide_width` metric. `slots` can order `trail`, `header`, `navigation`, `body`, and `footer`. Missing slots retain their order after the listed slots. |
| `layout.pages` | Override `layout.menu` fields for specific host route IDs. For example, `build_catalog` can use `book_wide_width` while the rest use the standard width. Missing routes require no fallback declarations. |
| `layout.hud` | Choose `top_anchor` from `top_left`, `top_center`, and `top_right`, and `bottom_anchor` from the corresponding bottom positions. Set `labels` to show shortcut names. Use `pocket_shape` with `round` or `control` for the quickbar. In Nooken 1.6.0, set `style` to `bars` to swap the stock HUD for the bar HUD: a context bar, status bar, Agents widget, Pockets bar, dock and Focus, sized by [ui-bars.toml](../game/config.d/ui-bars.toml) which the player can move and resize anywhere on screen in **Edit layout** (right-click a bar), with snapping to the screen edges and other bars and saved layout presets. The host fits the result around occupied HUD space. |
| `layout.menus` | Order host destinations in `settings`, `island`, `hud_top`, or `hud_bottom`. In Nooken 1.2.0, use `desktop` for window and dock preferences and `hud` for Island HUD. The host ignores unavailable IDs and appends new destinations in their usual order. Player-saved and managed HUD arrangements take precedence over the recipe's default order. |
| `layout.controls` | Set `bevels` and `shadows` to control depth, `icon_corners` to `round` or `square`, `icon_stroke` to 1–3 units on the icon grid, and `motion_scale` to 0–4. In Nooken 1.6.0, set `badges` to `symbol` to draw generic illustrated badges, such as Pockets, Camera and Launcher, with the recipe's line symbols. Brand marks, place badges and installed app icons keep their art. The player's reduced-motion and explicit duration settings still apply. |
| `layout.window` | Style game-drawn desktop window decorations such as the title bar, frame, title and icon sizes, and shadow. Use the corresponding `[desktop.windows]` keys, physical units, and bounds. Set `action_side` to `leading` or `trailing` and `title_alignment` to `left`, `center`, or `right`. Explicit desktop window settings take precedence. |
| `components` | Give shared controls their own geometry and state-specific palette roles. The game's controls and host-rendered add-on controls pick up the same recipes. |

The recipe may also supply `host_theme.colors` with `shared`, `light`, and `dark` roles and set the bounded keys in [Paint metrics](../game/config.d/ui-metrics.toml). Recipes accept `#RRGGBB` or `#RRGGBBAA`. When more than one full interface is enabled, the first by plugin ID supplies the layout, fonts, icons, and its Paint overrides. Color-and-metric themes can fill roles that the active interface leaves open. Local Paint overrides still win. Optional future metric keys are ignored by older hosts that support this recipe version.

Adjust the active recipe locally in `game.local.toml` under `[ui.interface.menu]`, `[ui.interface.hud]`, `[ui.interface.menus]`, `[ui.interface.controls]`, `[ui.interface.window]`, or `[ui.interface.components]`. Save the file to apply changes. To recover the stock interface from an unreadable recipe, set `allow_theme_packages = false` under `[ui.interface]`. Theme packages stay installed and their approvals are preserved.

To distribute a variant, copy the Neutral UI source folder, give your manifest a unique ID, and edit its roles, paths, and layout. From the repository root, use `python3 scripts/package_interface_theme.py --source /path/to/theme --output /path/to/theme.zip`. Changing an installed ZIP requires a fresh approval so the player can review what the package changes.

#### Paint components

Component IDs describe what a control does. Use `button` for action buttons and `button.primary`, `button.cancel`, `button.danger`, `button.quiet`, or `button.close` for their variants. Use `choice`, `navigation`, `toggle`, or `toggle_thumb` for interactive parts and add `.selected` to a choice or navigation item or `.on` to a toggle or thumb. Other shared parts include `dropdown`, `field`, `dialog`, `card`, `popup`, and `tooltip`. With `layout.hud.labels`, `toolbar` styles the shared surface behind each HUD shortcut group and `toolbar_button` styles the shortcuts inside it. `shortcut.selected` styles a selected HUD shortcut, such as the open phone. Without their own recipes, `toolbar_button` and `shortcut` follow `button`. Variants inherit values from their base ID. Older hosts ignore component IDs and metric names they have yet to register.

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
| `walking_path_drawn` | Subscribe to completed walking drags with the `walking_path` permission. | `points` is an ordered list of up to 256 pixel pairs `[x, y]` relative to the initial press, with positive x to the right and positive y down. |

An event is UTF-8 JSON. A command can receive `{"api":1,"event":"command","data":{"command":"hello"}}`. When `system_metrics` is allowed, the top-level `metrics` object carries `cpu_percent`, `memory_total_bytes`, `memory_available_bytes`, `disk_total_bytes`, and `disk_available_bytes`. Unavailable readings are `null`.

| Permission | Use |
| --- | --- |
| `notifications` | Return a `notice` string of up to 140 characters to show an in-game message. |
| `hud` | Return a `status` string of up to 80 characters for a line on the island HUD. Return an empty `status` to clear it. |
| `system_metrics` | Include aggregate CPU, memory, and disk measurements in the event sent to the module. |
| `file_preview` | Receive a bounded sample of a matching file during an explicit open. |
| `walking_path` | Receive pointer samples at the end of a walking drag. |
| `sound_effects` | Return `{"sound":"star_chime"}` to play the host’s twinkling chime through the game’s effects mixer. |
| `theme_overrides` | Apply a theme to other plugins while this package is enabled. |

For each invocation, the host calls `nooken_alloc(len: i32) -> i32` and writes the event at the returned byte offset. It then calls `nooken_event(ptr: i32, len: i32) -> i64`. These export names require Nooken 1.5.0 or later. Existing packages can continue to use their original export names. Return `0` for no reply, or pack the reply pointer in the high 32 bits and length in the low 32 bits. A reply is a UTF-8 JSON object, such as `{"notice":"Hello from an add-on!"}`. The guest module can be up to 1 MiB. Each event and reply can be up to 16 KiB. Each invocation has up to 8 MiB of linear memory and 500,000 Wasmi fuel units.

### Recognize a walking gesture

Include these fields in your package manifest.

```json
{
  "wasm": "shapes.wasm",
  "events": ["walking_path_drawn"],
  "permissions": ["walking_path", "sound_effects"]
}
```

A walking drag starts with a press on open ground. The host sends the samples once on release or when the drag reaches its length limit. The list starts at `[0, 0]` and follows the pointer, including over blocked ground. Use the order and geometry of the samples for recognition. Long strokes are thinned to fit the API. Clicks, keyboard movement, and drags canceled by menus or orbiting produce no event.

Return `0` for an unrecognized shape or `{"sound":"star_chime"}` for a match.

## Build the Hello Island sample

The sample adds a **Say hello** command. It exercises both an on-screen notification and a HUD status line. Copy the sample’s files to start your own Rust guest. [Manifest](../tests/plugins/fixtures/hello/plugin.json) · [Rust source](../tests/plugins/fixtures/hello/src/lib.rs)

From the Nooken checkout, run these commands with Rust 1.94 or later and Python 3.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tests/plugins/fixtures/hello/Cargo.toml \
  --target wasm32-unknown-unknown --target-dir target/plugins/hello
python3 -m zipfile -c target/plugins/hello-island.zip tests/plugins/fixtures/hello/plugin.json \
  target/plugins/hello/wasm32-unknown-unknown/release/nooken_hello.wasm
```

Import `target/plugins/hello-island.zip` in **Settings → Integrations → Plugins**. Enable **Hello Island**, open its settings, then choose **Run** next to **Say hello**. Return to the island to see the status line. Share the same ZIP with other players.
