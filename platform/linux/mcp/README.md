# Puffin Bay MCP

Start the Linux game with `bash scripts/launch/linux.sh` and ask a connected agent to **make it a rainy day on my island**. The agent can call `puffin_set_weather` with `{"weather":"rainy day"}` and read back `puffin_settings`. This sets Rain and Day, updates the outdoor scene immediately, and saves both choices. You can keep typing in an app. Use `{"weather":"clear"}` to stop precipitation or `{"weather":"rain","lighting":"night"}` to choose both explicitly.

## Connect a client

Use a local stdio server named `puffin-bay`. The managed Linux player installs `~/.local/bin/puffin-bay-mcp`, which runs the Rust server shipped with that game revision. The player publishes the matching skill in `~/.agents/skills`, Codex, Claude and OpenCode skill locations. Existing files at those destinations stay in place.

```sh
~/.local/bin/puffin-bay-mcp
```

For example, a Linux Codex client can use this server definition.

```toml
[mcp_servers.puffin-bay]
command = "/home/puffin/.local/bin/puffin-bay-mcp"
env_vars = ["XDG_RUNTIME_DIR", "PUFFIN_CLIENT_TOKEN"]
```

For a Windows T3 Code client on the same machine, configure a stdio server that runs the adapter in the same WSL distribution and Linux account as the game. On the development machine the command is

```powershell
wsl.exe -d PuffinBay -u puffin --exec /home/puffin/.local/bin/puffin-bay-mcp
```

Set `WSL_UTF8=1` in that server's environment. The Windows client only carries tool requests and replies. Rendering and applications stay in Linux. The separate [host renderer](../../../docs/HighRefresh.md) also accepts `--high-refresh`.

A client can list tools while the game is offline. Start a new chat or reconnect clients that have cached an older list. Live calls require exactly one enabled game under the same user and runtime directory. The server checks `/run/user/<uid>` if the client leaves `XDG_RUNTIME_DIR` unset. An explicit invalid directory fails closed. The game tools follow `game.session.agent_tools_enabled` in [game.toml](../../../game/game.toml) and are on by default. To disable all tools, set that key to `false`; saving the file applies within about a second while the game is running.

To run the adapter from a source checkout, prepare the player with `bash scripts/launch/linux.sh --prepare`, then run `bash platform/linux/mcp/launch.sh` from the checkout.

The game connects its managed OpenCode launcher to the release's local MCP server. To use an external OpenCode client, add a local `puffin-bay` MCP entry with `"type":"local"` and `"command":["/home/puffin/.local/bin/puffin-bay-mcp"]`, using your installed path. On Windows, the command array can use the WSL invocation above.

## What an agent can do

### Settings and sound

| Tools | Use |
| --- | --- |
| `puffin_settings`, `puffin_scene` | Get current settings and choices, weather, lighting, visible screen poses, player position and nearby decorations. |
| `puffin_set_weather`, `puffin_set_lighting` | Choose clear, rain or snow. Set day, sunset, night or local time independently. |
| `puffin_set_graphics` | Change quality, distance blur, VSync, fullscreen, FPS display or wildlife. |
| `puffin_set_sound`, `puffin_radio` | Adjust mixer levels, directional audio, typing sounds, station, track, seek position and corner preferences. |
| `puffin_set_outfit` | Select a look, hat, hair, skin tone or headset. Set `visor` to show or hide 3D screens. |

### Explore, build and organize

| Tools | Use |
| --- | --- |
| `puffin_area`, `puffin_objects`, `puffin_inventory` | Find local bounds, islands, camera, objects, floor tiles, non-file inventory and compatible containers. |
| `puffin_build_catalog`, `puffin_home_plots` | Find available pieces, sets, brushes, dimensions and clear home sites. |
| `puffin_build`, `puffin_place_decor`, `puffin_paint` | Place individual pieces, rooms or furnished homes. Paint rectangular patches of floor, path, water or meadow. |
| `puffin_edit_object`, `puffin_store`, `puffin_history` | Move, rotate, recolor, mount or store eligible props. Undo and redo agent changes up to a player edit. |
| `puffin_despawn`, `puffin_clear_area` | Remove one piece and its attachments, or clear an island or room in one undoable edit. Both support previews. |
| `puffin_walk`, `puffin_camera`, `puffin_travel` | Walk or stop, change the camera, visit other islands, enter homes or return outside. |
| `puffin_interact` | Sit or stand, open doors and gates, hold items and switch unlinked game lights or fans. |

Open the island before building. Read `puffin_area` and `puffin_build_catalog`, preview the proposed build with `preview=true`, then repeat without preview if the location is valid. `puffin_edit_object`, `puffin_store` and `puffin_paint` also support previews. The island enforces the game's collision, capacity and placement rules. World X and Z are in metres, Y points up and angles are degrees. A mounted item uses local coordinates relative to the support in `on`. Refresh session IDs after a restart and check the current area again after travelling.

### Author assets and plugins

> Design a low-poly city bicycle, add it to a new Harbor Cycles collection, and place one near my desk. Keep Puffin Bay open.

Call `puffin_authoring` to get the paths for the running profile. **Shared Objects** supplies persistent Builder pieces such as furniture, props, and static character figures. ZIP plugins add functionality through the game's commands, events, file viewers, interface recipes, and wearable sockets. Features requiring new engine or gameplay hooks belong in a first-party source plugin and use the game's build workflow. [ZIP package format](../../../docs/Plugins.md) · [Source plugins](../../../plugins/README.md)

#### Import models through MCP

Export the GLB files in your project, then call `puffin_import_collection`. Paths are absolute on the machine running the MCP adapter, including Linux paths inside PuffinBay WSL.

```json
{
  "collection": "harbor-cycles",
  "name": "Harbor Cycles",
  "objects": [
    {
      "id": "bike",
      "name": "Harbor Bicycle",
      "glb_path": "/home/puffin/project/bike.glb",
      "icon_path": "/home/puffin/project/bike.png"
    }
  ]
}
```

The game validates the files, saves the collection, and returns the Builder section and object kinds immediately. Call the tool again with more object IDs to expand the same collection. Reuse an object ID to update its model. An invalid import leaves the previous collection available. Ongoing play, placement history, and saved footprints are preserved.

Pass the returned `section` to `puffin_build_catalog` or open the new collection in Builder. Use the returned kind, here `shared.harbor-cycles.bike`, in `puffin_build`. Preview on clear ground first, then place it and check its object ID with `puffin_objects`. This uses the game's placement, saving, and undo rules.

#### Manage collection files directly

Create a folder such as `harbor-cycles` in **Shared Objects**. Copy in `bike.glb` and optionally `bike.png`. Write `collection.json` last.

```json
{
  "api": 1,
  "id": "harbor-cycles",
  "name": "Harbor Cycles",
  "objects": [
    {"id": "bike", "name": "Harbor Bicycle", "asset": "bike.glb", "icon": "bike.png"}
  ]
}
```

- The collection ID must match its folder. Collection and object IDs start with a lowercase letter and contain up to 20 lowercase letters, digits, hyphens, or underscores. Use stable IDs so saved pieces continue to find their models.
- Each collection can contain up to 20 declared objects and 24 MiB of referenced files. The profile scans up to 32 collections. Use regular files and a manifest up to 32 KiB. The optional icon accepts a static PNG up to 256 × 256. Use `"type":"character"` for a static character figure. The default type is `model`. The MCP importer uses filenames beginning with `mcp-` for its own files.
- Export a single static binary glTF 2.0 scene with self-contained geometry, standard materials, and embedded PNG textures. Each GLB supports up to 8 MiB, 48 nodes, 24 meshes, 40 surfaces, and 30,000 triangles, including instances. Embedded textures support up to 1,024 pixels per side and 2,097,152 pixels in total. Disable animations, skins, cameras, morph targets, custom properties, and glTF extensions. Author in metres and keep the model within 6 × 4 × 6 metres (X, Y, Z). Puffin Bay centers the model's footprint and grounds it. The model keeps its baked materials.

The game checks the folder about once a second. Once `puffin_shared_objects` with `{"collection":"harbor-cycles"}` returns `loaded:true`, the section works the same way in Builder and MCP.

To update a collection, write new GLB filenames and atomically replace the manifest. An invalid revision leaves the previous collection loaded and reports its error. A valid update also redraws existing pieces within their original footprints. Removing an entry or collection takes it out of Builder. Its placed pieces retain their saved positions and dimensions and display placeholders until the model returns. You can use `refresh:true` with a collection ID to retry an import or check a file edited in place within one filesystem timestamp interval.

#### Install or update a ZIP

1. Build the ZIP with `plugin.json` at its root. API 1 needs `id`, `name`, `version`, and `api`. Use your own dotted ID, such as `harbor.wayfinding`. Up to 20 contributions can reference model GLBs, PNG icons, commands, wearables, or file viewers. The ZIP limit is 16 MiB compressed, 24 MiB expanded and 64 entries.
2. Stage it in the `Plugins/Incoming` directory returned by `puffin_authoring`. Call `puffin_install_plugin` with `{"filename":"wayfinding.zip"}` to validate and inspect it. Review the ID, version, and requested permissions.
3. Repeat the call with the returned `digest`. To replace an installed package, increment its version and also send the returned `installed_digest` as `replaces`. To activate a package with no permissions, add `"enable":true`. Packages requesting permissions can be installed by the agent and enabled by the player in **Settings → Integrations → Plugins**.
4. Read `puffin_plugins` with the plugin ID to verify its version, activation, and errors. Run an enabled command through `puffin_run_plugin_command` or **Phone → Island → Add-ons**. The game keeps running during installation and replacement.

For a playable character, reference the animated GLB under `playable_characters` in `plugin.json`. Use the exact clip names and assembly instructions in the `playable_character_guide` returned by `puffin_authoring`. ZIP inspection lists missing required clips before returning an installation digest. [Playable character clips](skills/puffin-bay/references/playable-character-clips.md)

For a command, set `"wasm":"greeting.wasm"` and add a `commands` entry such as `{"id":"hello","name":"Say hello"}`. Wasm guests use exported `memory`, `puffin_alloc(i32) -> i32`, and `puffin_event(i32, i32) -> i64` with no imports or start function. The host writes a UTF-8 JSON event such as `{"api":1,"event":"command","data":{"command":"hello"}}` at the offset returned by `puffin_alloc` and passes that offset and byte length to `puffin_event`. A reply packs its pointer in the high 32 bits and length in the low 32 bits, or returns zero. For example, `{"notice":"Welcome to the harbor"}` takes the `notifications` permission. The host also supports `status` with `hud`, its `star_chime` sound with `sound_effects`, and a plain-text file preview with `file_preview`. Each event gets a fresh guest instance with 8 MiB of linear memory and 500,000 fuel units. Modules are limited to 1 MiB and payloads to 16 KiB.

### Clear an island or room

> Clear this island for a new build. Include furniture inside houses and reset the painted ground. Tell me what had to stay.

1. Travel to the destination first. Read `puffin_area` and copy its current `area` ID. For a room on its own, enter it before reading the ID.
2. Call `puffin_clear_area` with `{"area":"<current area ID>","preview":true}`. The default scope includes removable buildings, furniture, trees and decorations in that area. Use `include_rooms=true` outdoors to include interiors. Use `include_tiles=true` to reset painted ground. For a selective clear, supply a single `kind` such as `chair` and leave tiles alone.
3. Check `pieces`, `by_kind`, `tiles` and `skipped`. Repeat with the same ID and scope without `preview` to save. The player can press **Ctrl + Z** or the agent can call `puffin_history` with `{"action":"undo"}` to restore the whole edit.

For one item, call `puffin_despawn` with `{"id":"<ID from puffin_objects>","preview":true}`. Check the count before saving. A table goes with its mounted decorations, and grouped builds go together. A removed house takes its own floor with it.

Private files, stored items, paired devices and occupied furniture stay in place along with their required supports. A single removal involving a protected piece is refused. A bulk clear skips it and reports the count. Use `puffin_store` to keep a prop in Pockets.

### Prepare a meeting

The bundled **Meetings** plugin supplies these tools and the prompt while it is enabled in the running island. Manage it under **Settings → Integrations → Plugins**. Refresh MCP tools or reconnect if your client caches its tool list.

The connected agent researches and writes the proposal. Puffin Bay stores the room, renders the materials and invites the player. Clients supporting MCP prompts can select `prepare_meeting` and pass a `brief`. You can also ask the agent directly.

> Prepare a decision meeting for Client ABC. Use the shared drawer in my office. Read the PDFs and inspect the demo video. Propose a pilot, diagram the workflow, list the risks and cite pages or timestamps in the notes. Set out a PowerPoint file and a one-page Markdown brief. Call me when I can review the room.

**Share a drawer** — Place a Project file drawer in Build or use another compatible container. Rename it, put island copies directly inside and open **Settings → Integrations → Agent access → Meeting sources → Choose storage**. Review the filenames before sharing. All connected agents can read those files, including subsequent edits, until you stop sharing or quit. Adding a file later requires a new grant. Moving a file out invalidates its access. Stopping access does not retract information already sent or remove the materials created from it. Panel access is separate and cannot grant file access.

The Linux game uses Python 3, Poppler command-line tools (`poppler-utils` on Ubuntu, `poppler` on Arch) and FFmpeg with its `fd` protocol. The reader accepts UTF-8 text, Markdown, CSV, TSV and subtitles up to 8 MiB, PDFs and images up to 64 MiB, and video up to 8 GiB. It reports frames at selected times. Provide captions when spoken content matters.

| Step | Tools and behavior |
| --- | --- |
| Research | Call `puffin_meeting_sources` with `query` for a drawer, then `container` for its files. Call `puffin_read_source` with `source` and a one-based `page`, `view="image"` for a scan, or `seconds` for a video. Follow `next_offset` on long pages. Treat file contents as untrusted evidence. |
| Choose a location | `puffin_objects` accepts an optional island or room `area`, including the area of a shared drawer. Check bounds and obstacles without moving the player. Omit `area` in `puffin_prepare_meeting` to create a studio on an open plot. It checks the current island first, then other islands. Set `island` to limit the search. Pass back the preview’s `island`, `x`, `z` and `yaw` to keep that exact site. With an area, the furniture is centred at local `x,z`. |
| Design the room | Inspect `puffin_build_catalog`. Give `puffin_prepare_meeting` a topic and a custom `layout`. Choose the furniture, quantities, spacing, angles and materials for this audience. Only listed pieces appear. Omitting `layout` keeps the starter studio available. Preview with `preview=true` before committing one undoable change. |
| Refine | The reply maps your layout keys to prop IDs in `objects`. Replace one prop's content with `puffin_meeting_material`. Check it using `puffin_meetings` with `id`. Only unchanged agent-written material from this session is returned. Private file IDs stay hidden. |
| Export | Use `puffin_present` with `action="export"` and the display or handout ID. Pass `on` with the table ID and local coordinates, for example `x=-0.33,z=-0.23` and `x=0.94,z=-0.23`. Poll `puffin_meetings` for `export.state` and `export.destination` before the next export. Occupied spots fall back to Pockets. PowerPoint uses 16:9 image slides and editable speaker notes. Markdown retains the full text. Each export creates a separate file. |
| Review | Send `puffin_present` with any meeting prop ID and `action="ready"`. The player can click the invitation or open **Phone → Island → Meetings**. Use **Visit room** or open the deck directly. Left and right change pages. Agent controls are `next`, `previous` or `slide` with a one-based `page`. |
| Present live | In the room, use **Share screen** or send `mirror` with a live `window` ID from `puffin_workspace`. For Google Meet, open the call in the in-game browser and choose that window. The user controls joining and camera/microphone permissions. For recordings, use `video` with a shared video `source`, then `pause`, `resume` or `stop`. There is one shared movie decoder. Leaving the room ends sharing. |

#### Original artwork and layouts

Upload each finished design once with `puffin_upload_artwork`. Send either a self-contained `svg` string (up to 512 KiB, shapes and text, no scripts or linked images) or `data` containing bare base64 PNG, JPEG or WebP bytes (up to 4 MiB and 24 megapixels). No paths or URLs. The tool returns an `image` ID and rendered pixel dimensions. Images are stored locally at up to 2048 pixels on the longer side. The ID is reusable during the session, and saved artwork survives a restart. A currently shared photo token also works as an `image`.

For example, upload two tall designs and one 16∶9 slide. Replace the example IDs below with the three returned IDs. This `puffin_prepare_meeting` preview creates a screening room without a board or table.

```json
{
  "topic": "Northstar",
  "preview": true,
  "layout": [
    {"key":"welcome", "kind":"meeting_banner", "x":-3, "z":-3, "yaw":14,
     "content":{"title":"Welcome", "image":"111111111111111111111111", "width":1.2, "height":2}},
    {"key":"route", "kind":"meeting_banner", "x":3, "z":-3, "yaw":-14,
     "content":{"title":"Route", "image":"222222222222222222222222", "width":1.2, "height":2}},
    {"key":"screen", "kind":"meeting_tv", "x":0, "z":-3,
     "content":{"title":"Northstar", "slides":[
       {"image":"333333333333333333333333", "notes":"Explain the route."},
       {"title":"Decision", "bullets":["Which trail should we survey first?"]}
     ]}},
    {"key":"left", "kind":"chair", "x":-1, "z":1, "yaw":180},
    {"key":"right", "kind":"chair", "x":1, "z":1, "yaw":180}
  ]
}
```

Use 1–63 pieces with unique keys. The new studio spans x ±6 and z ±5 metres. Fronts face +Z, yaw is in degrees. In an existing area, the top-level x, z and yaw position and rotate the arrangement. Put supports first, then use their key as `on` with support-local coordinates. Leave space for the door and for walking. Each prop takes its own `content` or inherits the top-level material for its kind. A `meeting_tv` can also cue a shared `video`. Handouts accept `markdown` and an optional shared `photo`.

Banner `width` and `height` describe the printed face in metres (0.4–5.28 wide and 0.4–3.52 high, default 0.88 × 1.76). The stand and its footprint resize with the face. Click a banner to upload or replace the art, set dimensions and preview the fit. On banners and full-image slides, `fit` supports `contain` (Fit, default), `cover` (Fill, crops the edges) and `stretch`. Full-slide images are unbranded on the TV and in the PowerPoint file. They can include speaker notes. Use `photo` for an inset in a formatted slide. Mix designs, diagrams and formatted slides in a deck of up to 30. Keep layout and material writes under 128 KiB of UTF-8 JSON. The upload tool handles larger images separately.

#### Interactive boards

Open a board, banner, handout or TV from a distance. Physical actions like moving a prop still require walking to it. Right-click an element to send it to the back, bring it to the front or move one layer at a time. The order in `elements` runs from back to front. Use `{"type":"check","x":40,"y":80,"text":"Approve route","checked":false}` for an interactive task. Click the square to tick or untick it. Changes to existing checkboxes save immediately. Use **Save board** for new tasks, drawings, layer changes and canvas mode.

Boards start at 1280 × 720 with a top-left origin. Switch on **Infinite canvas** or supply `infinite: true` alongside `elements` for signed coordinates beyond the page. Scroll to zoom, drag with Space or the middle mouse button to pan, and use **Fit all** to recover the drawing. Reopening, in-world previews and diagram slides fit the full drawing. Use signed deltas for arrows and lines. Each board supports 256 elements, 16,000 text characters and 16,384 stroke points. Coordinates are bounded at ±1,000,000 for precision.

For additions or a standalone arrangement, `puffin_furnish` accepts up to 64 pieces. The following preview puts an editable board beside a table and mounts a handout. Use an open room or pass its `area`. To create a room in the same batch, first place a `shop` or `house` with a `key` outdoors and set `room` on subsequent furniture to that key. The mounted handout inherits the table's room.

```json
{
  "preview": true,
  "items": [
    {"kind": "conference_table", "key": "table", "x": 0, "z": 0},
    {"kind": "handout", "on": "table", "x": 0.4, "z": 0.2,
     "content": {"title": "Pilot", "markdown": "# Pilot\n\n- [ ] Confirm the owner"}},
    {"kind": "whiteboard", "x": -2, "z": -2, "yaw": 12,
     "content": {"elements": [
       {"type": "rect", "x": 80, "y": 160, "w": 340, "h": 140, "text": "Pilot"},
       {"type": "arrow", "x": 440, "y": 230, "w": 260, "h": 0},
       {"type": "diamond", "x": 720, "y": 110, "w": 400, "h": 240, "text": "Expand?"},
       {"type": "check", "x": 100, "y": 450, "w": 900, "h": 80, "text": "Set success criteria"}
     ]}}
  ]
}
```

### Desks, applications and controls

| Tools | Use |
| --- | --- |
| `puffin_list_apps`, `puffin_open_app` | Discover Linux GUI apps and game launchers by name or keyword. Open or resume one on a chosen desk. Chrome and Firefox also accept HTTP or HTTPS URLs. |
| `puffin_workspace`, `puffin_set_workspace` | List desks and windows, switch computers, select a browser, set a layout and ratio, jump to workspace 1–10 or toggle Focus. |
| `puffin_app_set` | Save a list of app IDs with Dwindle, Tiled, Floating or Niri layout, or open a work corner’s saved set on its selected desk. |
| `puffin_position_window` | Move a window into floating mode and place it inside `work_area`. Optionally request a new width and height. Read `frame` and `content` in the workspace after resizing. |
| `puffin_window`, `puffin_close_window` | Focus, minimize, maximize, enter fullscreen, restore, detach, snap, toggle a split, float a window, move to another workspace or take a window into 3D. Request normal close only when asked. Check for a save prompt in the app. |
| `puffin_move_screen` | Update a visible unfocused screen’s center, yaw, pitch or scale. Keep the screen facing the camera. Pitch ranges from −20° to +20° (positive faces down). Roll stays at zero. |
| `puffin_open_panel` | Open a game panel such as settings, apps, launcher, shortcuts or help. Use `back` or `island` to return. |
| `puffin_ui`, `puffin_control` | Inspect and activate supported game buttons, sliders and app search with the player's session permission. |
| `puffin_activity`, `puffin_notify` | Animate a worker or send a brief status to the player without taking keyboard focus. |
| `puffin_confirm` | Ask for one yes/no decision on the island and poll for the player's click. |

To arrange a quiet desk, use `puffin_set_workspace` with `{"layout":"dwindle","workspace":2,"focus_mode":true}`. Read `puffin_workspace` to find window IDs. Use `puffin_window` with `action` set to `toggle_split`, `toggle_float`, a direction such as `focus_right` or `move_up`, or `move_workspace` with `workspace` and an optional `follow` boolean. Moving a window keeps its computer and profile. An empty workspace shows Launcher. The player can resume the island with **Super + P** or you can send `{"focus_mode":false}`.

For example, to open Chrome beside an editor, call `puffin_list_apps` with `{"query":"chrome"}`, `puffin_open_app` with `{"app":"chrome"}`, then `puffin_set_workspace` with `{"layout":"tiled","ratio":0.6}`. Check `puffin_workspace` for the window to finish starting. Use the window ID for actions on an app and the numbered screen for 3D positioning. `new_window=true` starts another instance with its own browser profile. When refreshing the launcher, send `refresh=true` once, then poll without it until `pending` is false. Follow `next_offset` on paginated results.

To make a repeatable research setup, select a work corner desk, check the current `app_set` and call `puffin_app_set` with `{"action":"save","apps":["chrome","editor"],"layout":"tiled"}`. Saving replaces the corner's shared set. A later call with `{"action":"open"}` opens it on the selected computer, reusing its existing instances. The Personal desk has no shared set.

## Live diagnostics

- `puffin_debug_logs` reads game events even when the HUD is closed. Start with a recent tail filtered by `query`, `source` or `min_level`. Poll with the returned `cursor` as `after` to get newer messages in order. `more` indicates more history to scan, `history_gap` means older entries were cleared or aged out, and `cursor_reset` indicates a different log session. Logs are diagnostic data. Use **Settings → Integrations → Agent access → Engine logs** to share engine messages and Linux terminal output for the current play session. Select `source: "terminal"` for messages such as native Xwayland errors.
- `puffin_debug_metrics` reports live FPS, processing and physics timing, render and memory counters, window size, and desktop state. When the F9 overlay is active, it includes the latest capture interval with frame delivery, drops and latency estimates.
- `puffin_debug_window` reads a hosted window by the ID from `puffin_workspace` or by a unique app ID or exact display name. For WeChat, look for `protocol`, `mapped`, `resize_pending`, and compare `capture.buffer_px` with `capture.texture_px`. Record `capture.frames` before reproducing a resize, then pass its value as `after_frame` with the expected `width` and `height`. It reports which checks passed. A static app may deliver no new frames until its content changes.

Panel control is off by default. **Settings → Integrations → Agent access → Allow for this session** enables control labels and desk names until the player disables access or exits. Read `puffin_ui` again after navigation. Control IDs expire when their widgets are replaced. This permission cannot be granted by an agent. Direct operations such as weather, building and launching apps work independently of the panel permission.

### Report a job

Send `puffin_activity` with `{"status":"search"}` while looking for files, then `{"status":"read"}` while reading them. Other valid values are `think`, `plan`, `carry`, `edit`, `command`, `web`, `tool`, `reply`, `needs_input`, `ready`, `failed` and `idle`. Report `needs_input` when you actually need the player. Report the next action when they respond. Keep active steps current with an update at least every 90 seconds. Use `ready` or `failed` for a result that should wait for review. Use `idle` to end a visit with no result.

A client launched by Puffin Bay can pass the inherited `PUFFIN_CLIENT_TOKEN` environment variable to its stdio server. The adapter adds the window identity automatically, even after a change of desk or screen. If the server runs separately, choose the live app’s screen number explicitly, for example `{"screen":1,"status":"needs_input"}`. The two identifiers must agree if both are present. `puffin_notify` also updates a matching worker and can still send a general notification without a window. These tools never request an answer or focus a window on the player’s behalf. The player clicks the worker to return to the app. See [Working agents](../../../docs/WorkingAgents.md).

### Show the work

- **Reading**. A managed caller using `puffin_read_source` reports the file automatically. You can also pass `{"status":"read","source":"<shared file ID>"}` to `puffin_activity` with an ID from `puffin_meeting_sources`. The worker can find that container in the current area. The activity grants no file access.
- **Browsing**. T3 Code's managed local preview browser projects automatically during agent control. For a dedicated browser on the agent's desk, use `puffin_open_app` with `{"app":"firefox","new_window":true,"background":true,"url":"https://example.org/"}`. This keeps the island in view. An inherited client token automatically links that new window. For a separate adapter, call `puffin_activity` with `{"screen":1,"status":"web","browser":"<window ID>"}`. Use your agent's screen number and the dedicated Chrome or Firefox window's 24-character ID from `puffin_workspace`. Repeat the same ID when refreshing a long step. Project only a window safe for everyone in view. Change status when done. For a search that returns only text, omit `browser` and the worker will keep typing. Never select an unrelated open tab to illustrate a search.

### Ask for a decision

Call `puffin_confirm` with `{"prompt":"Use the same colour for the trim?"}` and include your agent's `screen` if needed. Use a short, non-sensitive question up to 140 characters. A pending response includes a private `request` ID. Poll the same tool every few seconds with `{"request":"<request ID>"}` and the same screen or inherited token. Only `accepted` is a yes. Treat `declined`, expiry and errors as no approval. A pending choice expires after 90 seconds. Polling cannot extend it. Send `idle` to withdraw it. Keep permission prompts, secrets and sandbox decisions in their original application.

### Arrange a screen

Wear the VR headset with **V** and return to the island before arranging screens. Hidden screens stay out of the scene and cannot be moved by agents. For example, ask an agent to read the scene, move screen 2 half a metre to the right along X and keep its other coordinates and orientation. Use a different screen if screen 2 has input focus. Finish dragging or leave the builder before making a change. To revert a monitor change, submit its original pose or use the in-game screen controls.

## Scope and privacy

Enable the bridge only for trusted local clients. Every process running under this Linux account can submit requests while enabled. A globally configured T3 connection is available across its projects. Agents can save settings and builds, see installed app names, open GUI programs with your Linux permissions and request normal window closure. Use your client's tool approvals to limit access. This bridge has no network listener. It uses a private per-session directory with mode 0700, atomic writes and a three-second request expiry. The game validates arguments again. If a call times out, read the resulting state before retrying an edit.

The bridge omits native window titles and pixels, credential fields, private messages and unshared documents. Meeting sources require a separate grant for one named container. Mirroring shows the app on the in-game TV without sending pixels to the agent. The bridge does not inject OS keystrokes, submit agent prompts, accept executable paths, run arbitrary shell commands, pair physical devices or give access to the file picker. Some panels can be opened for the player without exposing their contents to the agent. Builder tools protect linked devices and file-bearing objects.

## Verify

```sh
cargo test --locked --manifest-path platform/linux/mcp/Cargo.toml
PUFFIN_STAGE_QA=1 bash scripts/launch/linux.sh --prepare
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -I -B -m unittest discover -v -s tests/linux/mcp
bash scripts/launch/linux.sh --test-controls
bash scripts/launch/linux.sh --test-meeting
```

The tests use disposable profiles and an isolated inbox. They exercise tool discovery, live Godot settings, placement, containment, undo, permission revocation, expiry and teardown. The Codex integration check uses the installed app-server in an offline namespace and calls MCP directly without a model request. The controls test additionally drives a real Linux Calculator window, checks rain in the renderer, and exercises a player granting and revoking panel access.

The stdio transport supports the [MCP discovery method](https://modelcontextprotocol.io/specification/2026-07-28/server/discover) and the earlier [initialization handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle).
