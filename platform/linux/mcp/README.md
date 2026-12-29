# Nooken MCP

Start the Linux game with `bash scripts/launch/linux.sh` and ask a connected agent to **make it a rainy day on my island**. The agent can call `nooken_set_weather` with `{"weather":"rainy day"}` and read back `nooken_settings`. This sets Rain and Day, updates the outdoor scene immediately, and saves both choices. You can keep typing in an app. Use `{"weather":"clear"}` to stop precipitation or `{"weather":"rain","lighting":"night"}` to choose both explicitly.

## Connect a client

Use a local stdio server named `nooken`. The managed Linux player installs `~/.local/bin/nooken-mcp` and supports commands and client approvals from earlier releases. The player installs the Nooken skill for supported agents and updates its managed links with the installed revision.

```sh
~/.local/bin/nooken-mcp
```

For example, a Linux Codex client can use this server definition.

```toml
[mcp_servers.nooken]
command = "/home/your-user/.local/bin/nooken-mcp"
env_vars = ["XDG_RUNTIME_DIR", "NOOKEN_CLIENT_TOKEN"]
```

For a Windows T3 Code client on the same machine, configure a stdio server that runs the adapter in the same WSL distribution and Linux account as the game. For the default [WSL installation](https://nooken.dev/guides/wsl/), use this command. If you use a different distribution, substitute its name from `wsl.exe --list --quiet`.

```powershell
wsl.exe -d Ubuntu-24.04 --exec /bin/sh -c 'exec "$HOME/.local/bin/nooken-mcp"'
```

Set `WSL_UTF8=1` in that server's environment. The Windows client only carries tool requests and replies. Rendering and applications stay in Linux. The separate [host renderer](../../../scripts/launch/windows/HighRefresh.cmd) also accepts `--high-refresh`.

A client can list tools while the game is offline. Start a new chat or reconnect clients that have cached an older list. Live calls require exactly one enabled game under the same user and runtime directory. The server checks `/run/user/<uid>` if the client leaves `XDG_RUNTIME_DIR` unset. An explicit invalid directory fails closed. The game tools follow `game.session.agent_tools_enabled` in [game.toml](../../../game/game.toml) and are on by default. To disable all tools, set that key to `false`; saving the file applies within about a second while the game is running.

To run the adapter from a source checkout, prepare the player with `bash scripts/launch/linux.sh --prepare`, then run `bash platform/linux/mcp/launch.sh` from the checkout.

The game connects its managed OpenCode launcher to the release's local MCP server. To use an external OpenCode client, add a local `nooken` MCP entry with `"type":"local"` and `"command":["/home/your-user/.local/bin/nooken-mcp"]`, using your installed path. On Windows, the command array can use the WSL invocation above.

## What an agent can do

### Settings and sound

| Tools | Use |
| --- | --- |
| `nooken_settings`, `nooken_scene` | Get current settings and choices, weather, lighting, visible screen poses, player position and nearby decorations. |
| `nooken_set_weather`, `nooken_set_lighting` | Choose clear, rain or snow. Set day, sunset, night or local time independently. |
| `nooken_set_graphics` | Change quality, distance blur, VSync, fullscreen, FPS display or wildlife. |
| `nooken_set_sound` | Adjust mixer levels, directional audio, and typing sounds. |
| `nooken_set_wearables` | Equip the watch or headset and choose a watch strap. Set `visor` to show or hide 3D screens. |

### Explore, build and organize

| Tools | Use |
| --- | --- |
| `nooken_area`, `nooken_objects`, `nooken_inventory` | Find local bounds, islands, camera, objects, floor tiles, non-file inventory and compatible containers. |
| `nooken_build_catalog`, `nooken_home_plots` | Find available pieces, sets, brushes, dimensions and clear home sites. |
| `nooken_build`, `nooken_place_decor`, `nooken_paint` | Place individual pieces, rooms or furnished homes. Paint rectangular patches of floor, path, water or meadow. |
| `nooken_edit_object`, `nooken_store`, `nooken_history` | Move, rotate, recolor, mount or store eligible props. Undo and redo agent changes up to a player edit. |
| `nooken_despawn`, `nooken_clear_area` | Remove one piece and its attachments, or clear an island or room in one undoable edit. Both support previews. |
| `nooken_walk`, `nooken_camera`, `nooken_travel` | Walk or stop, change the camera, visit other islands, enter homes or return outside. |
| `nooken_interact` | Sit or stand, open doors and gates, hold items and switch unlinked game lights or fans. |

Open the island before building. Read `nooken_area` and `nooken_build_catalog`, preview the proposed build with `preview=true`, then repeat without preview if the location is valid. `nooken_edit_object`, `nooken_store` and `nooken_paint` also support previews. The island enforces the game's collision, capacity and placement rules. World X and Z are in metres, Y points up and angles are degrees. A mounted item uses local coordinates relative to the support in `on`. Refresh session IDs after a restart and check the current area again after travelling.

### Author assets and plugins

> Design a low-poly city bicycle, add it to a new Harbor Cycles collection, and place one near my desk. Keep Nooken open.

Call `nooken_authoring` to get the paths for the running profile. **Shared Objects** supplies persistent Builder pieces such as furniture, props, and static character figures. ZIP plugins add functionality through the game's commands, events, file viewers, interface recipes, and wearable sockets. Features requiring new engine or gameplay hooks belong in a first-party source plugin and use the game's build workflow. [Plugin guide](https://nooken.dev/guides/plugins/) · [Source plugins](https://github.com/nooken-dev/nooken-plugins/blob/main/README.md)

#### Import models through MCP

Export the GLB files in your project, then call `nooken_import_collection`. Paths are absolute on the machine running the MCP adapter, including Linux paths inside Nooken WSL.

```json
{
  "collection": "harbor-cycles",
  "name": "Harbor Cycles",
  "objects": [
    {
      "id": "bike",
      "name": "Harbor Bicycle",
      "glb_path": "/home/your-user/project/bike.glb",
      "icon_path": "/home/your-user/project/bike.png"
    }
  ]
}
```

The game validates the files, saves the collection, and returns the Builder section and object kinds immediately. Call the tool again with more object IDs to expand the same collection. Reuse an object ID to update its model. An invalid import leaves the previous collection available. Ongoing play, placement history, and saved footprints are preserved.

Pass the returned `section` to `nooken_build_catalog` or open the new collection in Builder. Use the returned kind, here `shared.harbor-cycles.bike`, in `nooken_build`. Preview on clear ground first, then place it and check its object ID with `nooken_objects`. This uses the game's placement, saving, and undo rules.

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
- Export a single static binary glTF 2.0 scene with self-contained geometry, standard materials, and embedded PNG textures. Each GLB supports up to 8 MiB, 48 nodes, 24 meshes, 40 surfaces, and 30,000 triangles, including instances. Embedded textures support up to 1,024 pixels per side and 2,097,152 pixels in total. Disable animations, skins, cameras, morph targets, custom properties, and glTF extensions. Author in metres and keep the model within 6 × 4 × 6 metres (X, Y, Z). Nooken centers the model's footprint and grounds it. The model keeps its baked materials.

The game checks the folder about once a second. Once `nooken_shared_objects` with `{"collection":"harbor-cycles"}` returns `loaded:true`, the section works the same way in Builder and MCP.

To update a collection, write new GLB filenames and atomically replace the manifest. An invalid revision leaves the previous collection loaded and reports its error. A valid update also redraws existing pieces within their original footprints. Removing an entry or collection takes it out of Builder. Its placed pieces retain their saved positions and dimensions and display placeholders until the model returns. You can use `refresh:true` with a collection ID to retry an import or check a file edited in place within one filesystem timestamp interval.

#### Install or update a ZIP

1. Build the ZIP with `plugin.json` at its root. [Plugin API 1](../../../game/plugins/host/package.gd) requires `id`, `name`, `version`, `api`, and `min_game_version`. Use your own dotted ID, such as `harbor.wayfinding`. Set the minimum to the earliest game release with the features you use. The `nooken_authoring` tool reports the running game version. Up to 20 contributions can reference model GLBs, PNG icons, commands, wearables, or file viewers. The ZIP limit is 16 MiB compressed, 24 MiB expanded and 64 entries.
2. Stage it in the `Plugins/Incoming` directory returned by `nooken_authoring`. Call `nooken_install_plugin` with `{"filename":"wayfinding.zip"}` to validate and inspect it. Review the ID, version, and requested permissions.
3. Repeat the call with the returned `digest`. To replace an installed package, increment its version and also send the returned `installed_digest` as `replaces`. To activate a package with no permissions, add `"enable":true`. Packages requesting permissions can be installed by the agent and enabled by the player in **Settings → Integrations → Plugins**.
4. Read `nooken_plugins` with the plugin ID to verify its version, activation, and errors. Run an enabled command through `nooken_run_plugin_command` or **Pockets → Add-ons**. The game keeps running during installation and replacement.

For a playable character, reference the animated GLB under `playable_characters` in `plugin.json`. Use the exact clip names and assembly instructions in the `playable_character_guide` returned by `nooken_authoring`. ZIP inspection lists missing required clips before returning an installation digest. [Playable character clips](skills/nooken/references/playable-character-clips.md)

For a command, set `"wasm":"greeting.wasm"` and add a `commands` entry such as `{"id":"hello","name":"Say hello"}`. Wasm guests use exported `memory`, `nooken_alloc(i32) -> i32`, and `nooken_event(i32, i32) -> i64` with no imports or start function. The host writes a UTF-8 JSON event such as `{"api":1,"event":"command","data":{"command":"hello"}}` at the offset returned by `nooken_alloc` and passes that offset and byte length to `nooken_event`. A reply packs its pointer in the high 32 bits and length in the low 32 bits, or returns zero. Replies can use `notice`, `status`, and the built-in `star_chime` sound without a permission on Nooken 0.1.0-beta and later. File previews still require `file_preview`. Each event gets a fresh guest instance with 8 MiB of linear memory and 500,000 fuel units. Modules are limited to 1 MiB and payloads to 16 KiB.

### Clear an island or room

> Clear this island for a new build. Include furniture inside houses and reset the painted ground. Tell me what had to stay.

1. Travel to the destination first. Read `nooken_area` and copy its current `area` ID. For a room on its own, enter it before reading the ID.
2. Call `nooken_clear_area` with `{"area":"<current area ID>","preview":true}`. The default scope includes removable buildings, furniture, trees and decorations in that area. Use `include_rooms=true` outdoors to include interiors. Use `include_tiles=true` to reset painted ground. For a selective clear, supply a single `kind` such as `chair` and leave tiles alone.
3. Check `pieces`, `by_kind`, `tiles` and `skipped`. Repeat with the same ID and scope without `preview` to save. The player can press **Ctrl + Z** or the agent can call `nooken_history` with `{"action":"undo"}` to restore the whole edit.

For one item, call `nooken_despawn` with `{"id":"<ID from nooken_objects>","preview":true}`. Check the count before saving. A table goes with its mounted decorations, and grouped builds go together. A removed house takes its own floor with it.

Private files, stored items, paired devices and occupied furniture stay in place along with their required supports. A single removal involving a protected piece is refused. A bulk clear skips it and reports the count. Use `nooken_store` to keep a prop in Pockets.

### Desks, applications and controls

| Tools | Use |
| --- | --- |
| `nooken_list_apps`, `nooken_open_app` | Discover Linux GUI apps and game launchers by name or keyword. Open or resume one on a chosen desk. Chrome and Firefox also accept HTTP or HTTPS URLs. |
| `nooken_workspace`, `nooken_set_workspace` | List desks and windows, switch computers, select a browser, set a layout and ratio, jump to workspace 1–10 or toggle Focus. |
| `nooken_position_window` | Move a window into floating mode and place it inside `work_area`. Optionally request a new width and height. Read `frame` and `content` in the workspace after resizing. |
| `nooken_window`, `nooken_close_window` | Focus, minimize, maximize, enter fullscreen, restore, detach, snap, toggle a split, float a window, move to another workspace or take a window into 3D. Request normal close only when asked. Check for a save prompt in the app. |
| `nooken_move_screen` | Update a visible unfocused screen’s center, yaw, pitch or scale. Keep the screen facing the camera. Pitch ranges from −20° to +20° (positive faces down). Roll stays at zero. |
| `nooken_open_panel` | Open a game panel such as settings, apps, launcher, shortcuts or help. Use `back` or `island` to return. |
| `nooken_ui`, `nooken_control` | Inspect and activate supported game buttons, sliders and app search with the player's session permission. |
| `nooken_activity`, `nooken_notify` | Animate a worker or send a brief status to the player without taking keyboard focus. |
| `nooken_confirm` | Ask for one yes/no decision on the island and poll for the player's click. |

To arrange a quiet desk, use `nooken_set_workspace` with `{"layout":"dwindle","workspace":2,"focus_mode":true}`. Read `nooken_workspace` to find window IDs. Use `nooken_window` with `action` set to `toggle_split`, `toggle_float`, a direction such as `focus_right` or `move_up`, or `move_workspace` with `workspace` and an optional `follow` boolean. Moving a window keeps its computer and profile. An empty workspace shows Launcher. The player can resume the island with **Super + P** or you can send `{"focus_mode":false}`.

For example, to open Chrome beside an editor, call `nooken_list_apps` with `{"query":"chrome"}`, `nooken_open_app` with `{"app":"chrome"}`, then `nooken_set_workspace` with `{"layout":"tiled","ratio":0.6}`. Check `nooken_workspace` for the window to finish starting. Use the window ID for actions on an app and the numbered screen for 3D positioning. `new_window=true` starts another instance with its own browser profile. When refreshing the launcher, send `refresh=true` once, then poll without it until `pending` is false. Follow `next_offset` on paginated results.


## Live diagnostics

- `nooken_debug_logs` reads game events even when the HUD is closed. Start with a recent tail filtered by `query`, `source` or `min_level`. Poll with the returned `cursor` as `after` to get newer messages in order. `more` indicates more history to scan, `history_gap` means older entries were cleared or aged out, and `cursor_reset` indicates a different log session. Logs are diagnostic data. Use **Settings → Integrations → Agent access → Engine logs** to share engine messages and Linux terminal output for the current play session. Select `source: "terminal"` for messages such as native Xwayland errors.
- `nooken_debug_metrics` reports live FPS, processing and physics timing, render and memory counters, window size, and desktop state. When the F9 overlay is active, it includes the latest capture interval with frame delivery, drops and latency estimates.
- `nooken_debug_window` reads a hosted window by the ID from `nooken_workspace` or by a unique app ID or exact display name. For WeChat, look for `protocol`, `mapped`, `resize_pending`, and compare `capture.buffer_px` with `capture.texture_px`. Record `capture.frames` before reproducing a resize, then pass its value as `after_frame` with the expected `width` and `height`. It reports which checks passed. A static app may deliver no new frames until its content changes.

Panel controls start allowed for each play session. Choose **Settings → Integrations → Agent access → Turn off panel controls** to revoke panel access for the current session. Read `nooken_ui` again after navigation. Control IDs expire when their widgets are replaced or panel access is revoked. The player controls this permission. Direct operations such as weather, building and launching apps work independently of the panel permission.

### Report a job

Send `nooken_activity` with `{"status":"search"}` while looking for files, then `{"status":"read"}` while reading them. Other valid values are `think`, `plan`, `carry`, `edit`, `command`, `web`, `tool`, `reply`, `needs_input`, `ready`, `failed` and `idle`. Report `needs_input` when you actually need the player. Report the next action when they respond. Keep active steps current with an update at least every 90 seconds. Use `ready` or `failed` for a result that should wait for review. Use `idle` to end a visit with no result.

A client launched by Nooken can pass the inherited `NOOKEN_CLIENT_TOKEN` environment variable to its stdio server. The adapter adds the window identity automatically, even after a change of desk or screen. If the server runs separately, choose the live app’s screen number explicitly, for example `{"screen":1,"status":"needs_input"}`. The two identifiers must agree if both are present. `nooken_notify` also updates a matching worker and can still send a general notification without a window. These tools never request an answer or focus a window on the player’s behalf. The player clicks the worker to return to the app. See [Agent guide](https://nooken.dev/guides/agents/).

### Show the work

- **Browsing**. T3 Code's managed local preview browser projects automatically during agent control. For a dedicated browser on the agent's desk, use `nooken_open_app` with `{"app":"firefox","new_window":true,"background":true,"url":"https://example.org/"}`. This keeps the island in view. An inherited client token automatically links that new window. For a separate adapter, call `nooken_activity` with `{"screen":1,"status":"web","browser":"<window ID>"}`. Use your agent's screen number and the dedicated Chrome or Firefox window's 24-character ID from `nooken_workspace`. Repeat the same ID when refreshing a long step. Project only a window safe for everyone in view. Change status when done. For a search that returns only text, omit `browser` and the worker will keep typing. Never select an unrelated open tab to illustrate a search.

### Ask for a decision

Call `nooken_confirm` with `{"prompt":"Use the same colour for the trim?"}` and include your agent's `screen` if needed. Use a short, non-sensitive question up to 140 characters. A pending response includes a private `request` ID. Poll the same tool every few seconds with `{"request":"<request ID>"}` and the same screen or inherited token. Only `accepted` is a yes. Treat `declined`, expiry and errors as no approval. A pending choice expires after 90 seconds. Polling cannot extend it. Send `idle` to withdraw it. Keep permission prompts, secrets and sandbox decisions in their original application.

### Arrange a screen

Wear the VR headset with **V** and return to the island before arranging screens. Hidden screens stay out of the scene and cannot be moved by agents. For example, ask an agent to read the scene, move screen 2 half a metre to the right along X and keep its other coordinates and orientation. Use a different screen if screen 2 has input focus. Finish dragging or leave the builder before making a change. To revert a monitor change, submit its original pose or use the in-game screen controls.

## Scope and privacy

Enable the bridge only for trusted local clients. Every process running under this Linux account can submit requests while enabled. A globally configured T3 connection is available across its projects. Agents can save settings and builds, see installed app names, open GUI programs with your Linux permissions and request normal window closure. Use your client's tool approvals to limit access. This bridge has no network listener. It uses a private per-session directory with mode 0700, atomic writes and a three-second request expiry. The game validates arguments again. If a call times out, read the resulting state before retrying an edit.

The bridge omits native window titles and pixels, credential fields, private messages and unshared documents. Mirroring shows the app on the in-game TV without sending pixels to the agent. The bridge does not inject OS keystrokes, submit agent prompts, accept executable paths, run arbitrary shell commands, pair physical devices or give access to the file picker. Some panels can be opened for the player without exposing their contents to the agent. Builder tools protect linked devices and file-bearing objects.

## Verify

```sh
cargo test --locked --manifest-path platform/linux/mcp/Cargo.toml
NOOKEN_STAGE_QA=1 bash scripts/launch/linux.sh --prepare
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -I -B -m unittest discover -v -s tests/linux/mcp
bash scripts/launch/linux.sh --test-controls
```

The tests use disposable profiles and an isolated inbox. They exercise tool discovery, live Godot settings, placement, containment, undo, permission revocation, expiry and teardown. The Codex integration check uses the installed app-server in an offline namespace and calls MCP directly without a model request. The controls test drives a real Linux Calculator window, checks rain in the renderer, and verifies that panel access works at startup and can be revoked.

The stdio transport supports the [MCP discovery method](https://modelcontextprotocol.io/specification/2026-07-28/server/discover) and the earlier [initialization handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle).
