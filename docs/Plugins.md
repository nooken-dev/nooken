# Puffin Bay plugins

Use **Settings → Integrations → Plugins → Install from ZIP…** to install an add-on. Review its permissions and select **Enable**. Open **Phone → Island → Add-ons** to use its commands, models, characters, and wearables.

Christmas, Hermes Agent, Office, Moon, Snapmaker U1, and Tailscale are optional first-party extensions that can be included when building the game. The [plugin source and packaging guide](../plugins/README.md) explains how to select or build each package.

**Hermes Agent** starts its gateway in the background when the extension loads in the Linux or WSL desktop player. On a fresh setup, Hermes comes over and asks for help. Click or right-click her, or use **E** when **Set up Hermes** appears. Puffin Bay opens the official [Hermes Webapp](https://hermesagent.com/docs/user-guide/desktop#use-the-desktop-workspace-from-a-browser) inside its hosted browser. Follow the Webapp’s steps to connect a provider. Once Hermes reports a connected provider, she stops following you. Use the same browser for chat, approvals, settings, and run controls. Her pose and the phone’s **Updates** reflect Hermes activity.

Install a version of [Hermes Agent](https://github.com/NousResearch/hermes-agent) with `hermes webapp` on the machine running Puffin Bay. For Windows, install Hermes in the PuffinBay WSL distribution. Puffin Bay looks for `hermes` on `PATH` and in `~/.local/bin`. Set `PUFFIN_HERMES_EXECUTABLE` to its absolute path if Hermes is installed elsewhere. The plugin uses Hermes’s normal local profile and sign-in. It asks Hermes to start the gateway as needed and leaves active Hermes sessions running when you close the game. To connect to an existing official Webapp, set `[plugins.hermes].dashboard_url` to its HTTPS or loopback HTTP address. That configuration uses the selected server’s own sign-in and setup.

Enable the [Puffin Bay event observer](../plugins/hermes/observer/puffin-bay/) in the Hermes profile to see its activity on the island. From the Puffin Bay source directory on Linux or WSL, install the two files and enable the plugin.

```sh
hermes_profile="${HERMES_HOME:-$HOME/.hermes}"
install -d -m 700 "$hermes_profile/plugins/puffin-bay"
install -m 600 plugins/hermes/observer/puffin-bay/plugin.yaml \
  plugins/hermes/observer/puffin-bay/__init__.py "$hermes_profile/plugins/puffin-bay/"
hermes plugins enable puffin-bay
```

Restart a running Hermes gateway to load the observer. Use the matching `HERMES_HOME` when launching Puffin Bay for a non-default Hermes profile. Hermes and each delegated subagent share the island crew’s walk, arrival and departure spell, and status bubble. The **Thinking** bubble follows model activity and the laptop comes out when a tool runs. Hermes approaches you when a question or approval needs a response and can signal beside an open app. Click her or use **E** when **Respond to Hermes** appears to answer in the Webapp. The observer uses [Hermes lifecycle hooks](https://hermesagent.com/docs/developer-guide/observer-hooks) to write a bounded local feed under `plugin-data/puffin-bay/events` for those cues and short redacted reply previews. The full conversation stays in Hermes.

Hermes starts enabled when the extension is included. Set `hermes_enabled = false` under `[plugins]` to default to disabled for profiles without a saved choice. Disabling the Puffin Bay plugin removes the visitor and stops its activity updates.

**Moon** adds [rocket travel and a lunar outpost](IslandGuide.md#fly-to-the-moon). It starts enabled in builds that include it. Use `moon_enabled = false` under `[plugins]` to change the initial choice for new profiles. Disabling Moon in Settings returns you to Island and keeps your lunar rooms, furnishings and reserved pocket items in the save.

**Office** adds a [two-floor workplace](IslandGuide.md#visit-the-office) to the dock and Travel. It starts enabled when included in the build. To change the initial choice for profiles without a saved preference, set `office_enabled = false` under `[plugins]`. Turning Office off in Settings returns you to Island. Both floors and any items reserved in Pockets stay in your save for the next time you enable Office.

**Christmas in Puffin Bay** adds 24 pieces to **Builder → Christmas**. Place them individually or start with **Village square**, **Cocoa break**, or **New Year’s Eve**. Enter the Candy cottage or Alpine lodge to furnish each room. Hang the wreath and fairy lights on a wall, and use a table for the small decorations. The clock shows local time. Fireworks need outdoor space.

The collection is enabled by default when included in the build. Set `christmas_enabled = false` under `[plugins]` to start with it disabled on profiles with no saved choice. Use **Settings → Integrations → Plugins** to change it during play. Turning it off hides the collection and pauses its decorations. Existing objects, rooms, and their contents remain usable. A build without the extension retains seasonal objects in the save and needs the extension to draw their artwork. Reduced motion steadies the decorations and hides firework bursts.

The bundled **Puffin Watch** and **VR Headset** are enabled by default. You can disable either during play and re-enable it to restore your saved wear choice. Disabling **VR Headset** hides 3D app screens and releases their controls. Running apps remain available in flat windows and the dock, and 3D placements return when you wear the headset again.

**Snapmaker U1** reads a paired Moonraker printer, animates the island printer, and opens print files from Pockets, the research board, or the island. It inspects STL, OBJ and 3MF meshes and draws the deposited filament of G-code and GCO files. The G-code viewer handles linear moves and XY arcs with I/J centers, up to 128 MiB and four million extrusion segments. Large toolpaths display an even sample of the moves. Disabling Snapmaker stops its reads and restores the idle printer prop. Saved pairings, print files and web dashboards remain available.

**Tailscale** adds a pendant and in-game controls for the local Tailscale client. The extension uses the computer's existing client and account.

The bundled **Home Assistant** plugin pairs with your server on Windows and Linux. It controls lights and fans and mirrors them on linked island props. Open it from its plugin settings or **Phone → Island → Devices**. It starts enabled. Disabling it pauses polling and restores local prop behavior while keeping the pairing and links. See the [Home Assistant guide](SmartHome.md) for pairing and disconnecting.

The bundled **Meetings** plugin adds the whiteboard editor, presentation displays, banners, handouts, conference furniture, and **Phone → Island → Meetings**. Its [MCP tools](../platform/linux/mcp/README.md#prepare-a-meeting) let connected agents furnish rooms, draw diagrams, build decks, export files, and invite you to review. Meetings starts enabled. Use **Settings → Integrations → Plugins** to change it during play, or set `meetings_enabled = false` under `[plugins]` for profiles without a saved choice. Disabling Meetings stops presentations and source sharing, and hides the meeting actions and Builder pieces. Saved rooms, drawings, artwork, and exported files stay in your island.

The bundled **Work Corners** plugin organizes linked folders, desks, app sets, and shortcuts. It starts enabled. Open it with **M**, from the phone, or from **Settings → Integrations → Plugins → Work Corners**. Disabling it switches to the same desktop profile everywhere on the islands. Each desk’s saved profiles and running windows return when you re-enable Work Corners. Project files and Pip chats remain available. Set `work_corners_enabled = false` under `[plugins]` to start with it disabled on profiles without a saved choice. See the [Work Corners guide](Corners.md).

To update an add-on in Settings, import a new ZIP with the same plugin ID and a new version. The replacement starts disabled so you can review its permissions again. Share release ZIPs directly. The game checks the package format during local installation, with publisher verification left to the player.

On Linux and PuffinBay WSL, a connected agent can inspect, install, update, and run ZIP add-ons using the [MCP authoring tools](../platform/linux/mcp/README.md#author-assets-and-plugins). A package with no permissions can be enabled during agent installation. A ZIP requesting permissions appears in Plugins for player review. For permanent Builder pieces, [import models through MCP](../platform/linux/mcp/README.md#import-models-through-mcp).

## Install from the terminal

With a single Linux or PuffinBay WSL island running and game agent tools enabled, run this from the directory containing your downloaded add-on ZIP.

```sh
~/.local/bin/puffin-bay-mcp --install-plugin ./harbor-notes.zip
```

Open **Settings → Integrations → Plugins** to review and enable the add-on. A source checkout also supports `python3 -I -B platform/linux/mcp/server.py --install-plugin /path/to/plugin.zip` from the repository root. Use the game’s ZIP installer to replace an installed version.

## Package format

Put `plugin.json` at the root of a ZIP. This example declares one model and its icon.

```json
{
  "id": "example.seaside",
  "name": "Seaside pieces",
  "version": "1.0.0",
  "api": 1,
  "description": "A small lighthouse for the island.",
  "models": [
    {
      "id": "lighthouse",
      "name": "Lighthouse",
      "asset": "experiments/web/models/lighthouse.glb",
      "icon": "icons/lighthouse.png"
    }
  ]
}
```

- Give your package a unique, stable, dotted ID such as `yourname.seaside`. Use lowercase letters, digits, hyphens, and underscores, and begin each segment with a letter or digit. Puffin Bay reserves the `puffin.` namespace for first-party plugins.
- `name`, `version`, and `api` are required. Use a version like `1.0.0` and set `api` to `1`. `description` and a package-level `icon` are optional.
- Each contribution has a unique lowercase `id` starting with a letter, a display `name`, and an optional `icon` path. IDs are unique across all groups in one package. Icons are static PNGs up to 256 × 256 with compressed metadata such as embedded ICC profiles removed.
- Use relative, case-sensitive paths inside the archive. Use letters, digits, hyphens, underscores, and dots in filenames and folder names. A package can include up to 20 contributions and 64 ZIP entries, up to 16 MiB compressed and 24 MiB expanded. An optional `LICENSE`, `LICENSE.txt`, or `README.txt` can go at the root.

| Manifest array | Extra fields | In the game |
| --- | --- | --- |
| `commands` | A `wasm` module on the package | Choose **Run** to send the command ID to the module. |
| `models` | `asset` pointing to a GLB | Choose **Place nearby** to display the model in the current area. |
| `characters` | `asset` pointing to a GLB, optional `playable` and `scale` | Choose **Place nearby** to display a static character. With `"playable": true`, choose **Play as** to walk the island as the character. |
| `wearables` | `asset` pointing to a GLB and `socket` | Choose **Wear** to attach the model. Supported sockets are `left_wrist`, `right_wrist`, and `head`. |
| `viewers` | `extensions`, a `wasm` module, and `file_preview` permission | File details offers the matching viewer as a preview action. |
| `places` | `asset` pointing to a GLB and `size` | Travel and the dock list the place. Choose it to walk around its scenery. |

### Models and wearables

Export a self-contained binary glTF 2.0 (`.glb`) with one scene, static triangle meshes, core glTF materials, and embedded PNG textures. Turn off Blender custom properties, animations, skins, morph targets, cameras, and glTF extensions. Keep each GLB at most 8 MiB, with at most 48 nodes, 24 meshes, 40 surfaces, and 30,000 triangles including mesh instances. Embedded textures may be up to 1,024 pixels per edge and 2,097,152 pixels total per GLB.

The game scales down placed models to fit within 2.4 m in height and 0.66 m in horizontal radius. A wearable keeps its authored origin. Place that origin at the attachment point when modeling and keep the geometry within 0.34 m for a wrist or 0.62 m for the head. Placed and worn add-on models are temporary displays. They go away when their plugin is disabled or the play session ends.

### Playable characters

Set `"playable": true` on a `characters` entry to offer **Play as** in Add-ons. The player walks, sits, works and travels as that character while the plugin stays enabled. **Stop playing** returns to Kitt. The game saves the choice as `character` in `[preferences.appearance]` and returns to Kitt while the plugin is disabled.

```json
"characters": [
  {"id": "keeper", "name": "Lighthouse keeper", "asset": "keeper.glb", "icon": "keeper.png", "playable": true, "scale": 1.1}
]
```

A playable character uses the same rig as the island crew: separate rigid mesh parts that the game poses every frame. Don't add bones, skins or animations. Name the nodes exactly as below and parent each one directly to the part shown. Put `Root` at the top of the scene with its origin on the ground between the feet, facing +Z.

| Part | Parent | Part | Parent |
| --- | --- | --- | --- |
| `Root` | scene | `Phone` | `Root` |
| `Body` | `Root` | `Head` | `Body` |
| `ArmL`, `ArmR` | `Body` | `ForearmL`, `ForearmR` | `ArmL`, `ArmR` |
| `HandL`, `HandR` | `ForearmL`, `ForearmR` | `ThighL`, `ThighR` | `Root` |
| `CalfL`, `CalfR` | `ThighL`, `ThighR` | `FootL`, `FootR` | `CalfL`, `CalfR` |
| `EyeL`, `EyeR`, `LashL`, `LashR`, `BrowL`, `BrowR` | `Head` | | |

- `Body`, `Head`, `FootL` and `FootR` need meshes. The game reads each foot's outline for heel and toe roll.
- Place each part's origin at its joint. `Body` sits at (0, 0.437, 0) and `ThighL`/`ThighR` at hip height 0.437, 0.05 to 0.16 either side of the middle, so seats and stairs fit everyone. The crew use `CalfL`/`CalfR` at (0, −0.177, 0.006), `FootL`/`FootR` at (0, −0.156, −0.006), `ForearmL`/`ForearmR` at (0, −0.163, 0.005) and `HandL`/`HandR` at (0, −0.117, −0.005). Your character may use other limb lengths from 0.06 to 0.32: hang each joint straight below its parent, keep both sides the same and keep the ankle at least 0.02 above the ground. The walk and arm reach follow the lengths you choose. Place `Head`, the arms and the face parts where your design needs them.
- Model at the crew's size and use `"scale"` (0.4 to 3, default 1) for taller or smaller characters. The game multiplies it with the crew's own scale and adjusts the stride.
- The game shows `Lash` in place of `Eye` while blinking. `Phone` appears in the hand during phone gestures.
- Optional crew parts work too: `Smile` with `Joy`, `Tail`, `EarL` with `EarR`, and `Notebook` with `Pencil`.
- The character keeps the materials and textures in its GLB. Kitt's outfits and hair stay with Kitt. The VR headset is sized to each character's head. The Watch and Tailscale pendant move to the new body. Add-on wearables come off when you switch, so wear them again from Add-ons.
- Gust travel animates Kitt only. Other characters arrive at the destination directly.
- A playable GLB may have up to 64 nodes, 48 meshes, 64 surfaces, 80,000 triangles and 120,000 vertices. The other model limits above still apply.

#### Default features every character must support

A plugin character can't switch off the game's own features. At install, Puffin runs every playable character and outfit, at its `scale`, through this contract. If any check fails, the whole package is refused with one plain-English line per missing feature. There are no silent fallbacks.

| Feature | Rule |
|---|---|
| VR headset and hats | `Head` has a visible mesh 0.08 to 0.9 metres wide. |
| Camera framing and name tag | The character keeps Kitt's size and proportions within the band below. |
| Sitting at desks and on seats | The hips sit 0.2 to 1 metre above the ground. |
| Walking and standing | Each foot's mesh reaches within 0.06 of the ground. |
| Carrying and holding items | Each arm reaches at least 0.1 metres, and the hands stay off the ground. |

The size band is measured against Kitt (1.74 metres; head 53% and shoulders 19% of his height) at the character's `scale`:

| Measure | Allowed |
|---|---|
| Height | 0.8 to 1.15 × Kitt. Add `"child": true` to a playable character for 0.55 to 0.9 ×. |
| Head height as a share of the height | 0.4 to 1.6 × Kitt's share |
| Shoulder width as a share of the height | 0.6 to 1.6 × Kitt's share |
| Eyes | `EyeL` and `EyeR` sit inside the head |

A refusal names the measure, for example "Leo is 1.60× Kitt's height; playable characters must be 0.8–1.15×."

The rig rules above cover the rest: walk and idle animations, blinking and the phone gesture need the named crew parts. Puffin, not the plugin, owns the camera, the headset fit, seats and carried items, so they keep working on every character. The rules live in [contract.gd](../game/plugins/host/contract.gd).

### Places

A place is somewhere new to walk, such as another island or a plaza. Its GLB is the whole scene: ground, paths, trees and buildings.

```json
"places": [{"id": "plaza", "name": "Plaza", "asset": "plaza.glb", "icon": "plaza.png", "size": [26, 18]}]
```

- `size` is the walkable width and depth in metres, from 4 to 80 each. The walkable area is centred on the GLB's origin, and the ground should sit at height 0.
- You arrive 1.5 metres in from the near edge, facing in. Walk off the near edge to leave.
- Nothing can be built in a place. Builder, inventory and saves stay on the island, so an island loads even after you remove the plugin.
- A place GLB may have up to 64 nodes, 32 meshes, 64 surfaces, 150,000 triangles and 150,000 vertices. The other model limits above still apply.
- A place is scenery only. It can't run code, so travel, Settings, Pockets and the dock work there as they do on the island.

### File viewers

Declare up to 16 lowercase extensions per viewer, without the leading dot. The game matches them case-insensitively against the filename of an imported island copy.

```json
{
  "id": "example.print-notes",
  "name": "Print notes",
  "version": "1.0.0",
  "api": 1,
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

The [Plugins chapter of the UI guide](ui-preview.html#guide-plugins) covers sizes, color roles, states and examples. Installed API 1 packages supply content. Puffin Bay builds the controls for commands, items, HUD statuses and file previews. Updating the host theme also updates existing packages. Use a short verb for a command, include a plain-text label with every icon and leave room for translated text. The manifest needs no layout or font settings.

The host uses the `COMPACT` recipe for a contribution button and `CAPTION` for its label and HUD status. To customize both, change `font_caption` under `[ui.metrics]` in the player's local patch. The [metric catalog](../game/config.d/ui-metrics.toml) lists the supported values. Bound controls update in place. Built-in plugins should call [Paint](../game/ui/paint.gd) with named tokens and use scoped roles with a shared fallback.

### Plugin colors

A package can declare `colors` with `shared`, `light`, and `dark` tables. Each role accepts a hex color or a reference to a game color variable such as `"$dialog_surface"`. The game uses these roles in plugin views. For ZIP add-ons, the file preview uses `paper` for the window, `white` for the content, and `ink` and `soft` for text. The Add-ons page and HUD also use scoped roles, including `fog`, `mint`, and `pine`. Roles without a declared color inherit the corresponding game role.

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
      "dark": {"widget_chamber": "#172a32", "toolpath_line": "#ffe4a8"}
    }
  }
}
```

The game’s palette overrides take precedence over enabled theme packages. If multiple theme packages set the same role, the first by plugin ID wins. Then come the author’s colors and the shared game fallback. Local TOML colors reload in the open game.

```toml
[ui.colors]
my_print_line = "#f3ad6e"

[ui.palette.dark.plugins.puffin.snapmaker]
toolpath_line = "$my_print_line"
fog_hover = "#466171"
```

Use a suffix such as `_hover`, `_pressed`, or `_focus_border` to customize a control state. `_pressed` also applies while the pointer is over the pressed button. Use `_hover_pressed` in the same palette layer for a distinct color in that state. Plugin-specific Snapmaker roles and defaults are in [ui-snapmaker.toml](../game/config.d/ui-snapmaker.toml).

### Shared host themes

A code-free ZIP can style shared Paint controls across Puffin Bay. Give `plugin.json` the `host_theme` permission and a `host_theme` object with `colors`, `metrics`, or both. The player enables the package in Settings → Integrations → Plugins after reviewing the permission. See the [Harbor Paint manifest](../plugins/harbor-paint/plugin.json) for a complete example.

Colors use `shared`, `light`, or `dark` tables of opaque `#RRGGBB` values. Use the bundled [shared](../game/config.d/ui-shared.toml), [light](../game/config.d/ui-light.toml), and [dark](../game/config.d/ui-dark.toml) Paint roles as keys. Use a dotted key for a scoped role such as `settings.navigation`. A theme can set `button_face` for the default button fill and `button_focus` for the keyboard focus outline. Plugin-specific palettes use the separate `theme_overrides` permission. Metrics accept every key in the [Paint catalog](../game/config.d/ui-metrics.toml) as a whole number within its documented bounds.

A theme restyles controls but can't hide them, so travel, Settings, Pockets and the dock stay reachable. Puffin refuses a theme whose menu text would be hard to read: text must be opaque and at least 3:1 against its background.

Explicit Stock settings and local TOML values take precedence. If several approved packages set a role or metric, the first by plugin ID wins. A plugin’s scoped color still takes precedence over its shared fallback. Bound controls update when you enable, disable, or remove a theme.

### Interface recipes

[Breakwater](../game/assets/art/samples/addons/breakwater.zip) is an optional interface with two palettes, a new typeface and symbol set, labeled navigation, and a compact HUD. Open **Settings → Integrations → Plugins → Install from ZIP** to install it. Review the permission and enable the package. Disable or remove it in Plugins to return to the underlying appearance. In the standalone **Game UI**, choose **Breakwater ZIP** from the sample picker.

Add an `interface` object to `host_theme` to lay out common UI surfaces and use your own typeface and symbols. The outer plugin API remains `1` and interface recipes have their own `version: 1`. Use the [Breakwater source](../plugins/breakwater/plugin.json) as an example. The archive can contain the manifest, its declared fonts, one declared PNG package icon, and documentation. The host renders the controls and owns their actions, content, and keyboard behavior. Interface recipes carry no scripts, network permissions, or references to required add-ons.

| Recipe field | Supported values |
| --- | --- |
| `fonts` | Supply `body`, `heading`, or both. Each entry references a single `.ttf` or `.otf` file in `fonts/` up to 1 MiB. Bundle redistribution notices for the fonts you ship. Missing glyphs use the game's fallbacks. |
| `icons` | Supply 24 × 24 SVG stroke paths by stable Ink symbol name. Use path commands and coordinates from −48 to 72. Each path can contain up to 1,024 characters. The host supplies stroke paint and falls back to its registered icon for absent symbols. Use the `time_*` and `weather_*` symbols in Breakwater to replace the illustrated Environment tiles. |
| `layout.menu` | Set `anchor` to `left`, `center`, or `right`, and `align` to `top`, `center`, or `bottom`. `navigation` accepts `rail`, `leading`, `trailing`, `top`, or `picker`. The picker keeps all destinations accessible on compact screens. Set `chrome` to `stock` or `plain`. `width` accepts the `book_width` or `book_wide_width` metric. `slots` can order `trail`, `header`, `navigation`, `body`, and `footer`. Missing slots retain their order after the listed slots. |
| `layout.pages` | Override `layout.menu` fields for specific host route IDs. For example, `build_catalog` can use `book_wide_width` while the rest use the standard width. Missing routes require no fallback declarations. |
| `layout.hud` | Choose `top_anchor` from `top_left`, `top_center`, and `top_right`, and `bottom_anchor` from the corresponding bottom positions. Set `labels` to show shortcut names. Use `pocket_shape` with `round` or `control` for the quickbar. The host fits the result around occupied HUD space. |
| `layout.menus` | Order host destinations in `settings`, `island`, `hud_top`, or `hud_bottom`. The host ignores unavailable IDs and appends new destinations in their usual order. Player-saved and managed HUD arrangements take precedence over the recipe's default order. |
| `layout.controls` | Set `bevels` and `shadows` to control depth, `icon_corners` to `round` or `square`, `icon_stroke` to 1–3 units on the icon grid, and `motion_scale` to 0–4. The player's reduced-motion and explicit duration settings still apply. |
| `layout.window` | Style game-drawn desktop window decorations such as the title bar, frame, title and icon sizes, and shadow. Use the corresponding `[desktop.windows]` keys, physical units, and bounds. Set `action_side` to `leading` or `trailing` and `title_alignment` to `left`, `center`, or `right`. Explicit desktop window settings take precedence. |
| `components` | Give shared controls their own geometry and state-specific palette roles. The game's controls and host-rendered add-on controls pick up the same recipes. |

The recipe may also supply `host_theme.colors` with `shared`, `light`, and `dark` roles and set the bounded keys in [Paint metrics](../game/config.d/ui-metrics.toml). Recipes accept `#RRGGBB` or `#RRGGBBAA`. When more than one full interface is enabled, the first by plugin ID supplies the layout, fonts, icons, and its Paint overrides. Color-and-metric themes can fill roles that the active interface leaves open. Local Paint overrides still win. Optional future metric keys are ignored by older hosts that support this recipe version.

Adjust the active recipe locally in `game.local.toml` under `[ui.interface.menu]`, `[ui.interface.hud]`, `[ui.interface.menus]`, `[ui.interface.controls]`, `[ui.interface.window]`, or `[ui.interface.components]`. Save the file to apply changes. To recover the stock interface from an unreadable recipe, set `allow_theme_packages = false` under `[ui.interface]`. Theme packages stay installed and their approvals are preserved.

To distribute a variant, copy the Breakwater source folder, give your manifest a unique ID, and edit its roles, paths, and layout. From the repository root, use `python3 plugins/breakwater/package.py --source /path/to/theme --output /path/to/theme.zip`. Changing an installed ZIP requires a fresh approval so the player can review what the package changes.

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

For each invocation, the host calls `puffin_alloc(len: i32) -> i32` and writes the event at the returned byte offset. It then calls `puffin_event(ptr: i32, len: i32) -> i64`. Return `0` for no reply, or pack the reply pointer in the high 32 bits and length in the low 32 bits. A reply is a UTF-8 JSON object, such as `{"notice":"Hello from an add-on!"}`. The guest module can be up to 1 MiB. Each event and reply can be up to 16 KiB. Each invocation has up to 8 MiB of linear memory and 500,000 Wasmi fuel units.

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

Return `0` for an unrecognized shape or `{"sound":"star_chime"}` for a match. The built-in [Star Chime](../game/plugins/bundled/star_chime.gd) uses the same completed stroke through the native plugin hook. It recognizes a five-point pentagram or a five-point outline drawn in one continuous stroke, and can be enabled or disabled in Plugins.

## Build the Hello Island sample

The sample adds a **Say hello** command. It exercises both an on-screen notification and a HUD status line. Copy the sample’s files to start your own Rust guest. [Manifest](../tests/plugins/fixtures/hello/plugin.json) · [Rust source](../tests/plugins/fixtures/hello/src/lib.rs)

From the Puffin Bay checkout, run these commands with Rust 1.94 or later and Python 3.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tests/plugins/fixtures/hello/Cargo.toml \
  --target wasm32-unknown-unknown --target-dir target/plugins/hello
python3 -m zipfile -c target/plugins/hello-island.zip tests/plugins/fixtures/hello/plugin.json \
  target/plugins/hello/wasm32-unknown-unknown/release/puffin_hello.wasm
```

Import `target/plugins/hello-island.zip` in **Settings → Integrations → Plugins**. Enable **Hello Island**, then choose **Run** next to **Say hello** in **Phone → Island → Add-ons**. Return to the island to see the status line. Share the same ZIP with other players.
