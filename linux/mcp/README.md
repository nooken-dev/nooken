# Puffin Bay MCP

Start the Linux game with `bash linux/run.sh --mcp` and ask a connected agent to **make it a rainy day on my island**. The agent can call `puffin_set_weather` with `{"weather":"rainy day"}` and read back `puffin_settings`. This sets Rain and Day, updates the outdoor scene immediately, and saves both choices. You can keep typing in an app. Use `{"weather":"clear"}` to stop precipitation or `{"weather":"rain","lighting":"night"}` to choose both explicitly.

## Connect a client

Use a local stdio server named `puffin-bay`. Linux needs Python 3 and the checked-out `linux/mcp` directory. From a Linux client, use the following command with your absolute checkout path.

```sh
/usr/bin/python3 -I -B /home/puffin/code/GameOS/linux/mcp/server.py
```

For example, a Linux Codex client can use this server definition.

```toml
[mcp_servers.puffin-bay]
command = "/usr/bin/python3"
args = ["-I", "-B", "/home/puffin/code/GameOS/linux/mcp/server.py"]
env_vars = ["XDG_RUNTIME_DIR", "PUFFIN_CLIENT_TOKEN"]
```

For a Windows T3 Code client on the same machine, configure a stdio server that runs the adapter in the same WSL distribution and Linux account as the game. On the development machine the command is

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS --exec /usr/bin/python3 -I -B /home/puffin/code/GameOS/linux/mcp/server.py
```

Set `WSL_UTF8=1` in that server's environment. The Windows client only carries tool requests and replies. Rendering and applications stay in Linux. The separate [host renderer](../../docs/HighRefresh.md) also accepts `--high-refresh --mcp`.

A client can list tools while the game is offline. Start a new chat or reconnect clients that have cached an older list. Live calls require exactly one enabled game under the same user and runtime directory. The server checks `/run/user/<uid>` if the client leaves `XDG_RUNTIME_DIR` unset. An explicit invalid directory fails closed. To disable all tools, quit the game and launch without `--mcp` or `PUFFIN_MCP=1`.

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

### Clear an island or room

> Clear this island for a new build. Include furniture inside houses and reset the painted ground. Tell me what had to stay.

1. Travel to the destination first. Read `puffin_area` and copy its current `area` ID. For a room on its own, enter it before reading the ID.
2. Call `puffin_clear_area` with `{"area":"<current area ID>","preview":true}`. The default scope includes removable buildings, furniture, trees and decorations in that area. Use `include_rooms=true` outdoors to include interiors. Use `include_tiles=true` to reset painted ground. For a selective clear, supply a single `kind` such as `chair` and leave tiles alone.
3. Check `pieces`, `by_kind`, `tiles` and `skipped`. Repeat with the same ID and scope without `preview` to save. The player can press **Ctrl + Z** or the agent can call `puffin_history` with `{"action":"undo"}` to restore the whole edit.

For one item, call `puffin_despawn` with `{"id":"<ID from puffin_objects>","preview":true}`. Check the count before saving. A table goes with its mounted decorations, and grouped builds go together. A removed house takes its own floor with it.

Private files, stored items, paired devices and occupied furniture stay in place along with their required supports. A single removal involving a protected piece is refused. A bulk clear skips it and reports the count. Use `puffin_store` to keep a prop in Pockets.

### Prepare a meeting

The connected agent researches and writes the proposal. Puffin Bay stores the room, renders the materials and invites the player. Clients supporting MCP prompts can select `prepare_meeting` and pass a `brief`. You can also ask the agent directly.

> Prepare a decision meeting for Client ABC. Use the shared drawer in my office. Read the PDFs and inspect the demo video. Propose a pilot, diagram the workflow, list the risks and cite pages or timestamps in the notes. Set out a PowerPoint file and a one-page Markdown brief. Call me when I can review the room.

**Share a drawer** — Place a Project file drawer in Build or use another compatible container. Rename it, put island copies directly inside and open **Settings → Agent access → Meeting sources → Choose storage**. Review the filenames before sharing. All connected agents can read those files, including subsequent edits, until you stop sharing or quit. Adding a file later requires a new grant. Moving a file out invalidates its access. Stopping access does not retract information already sent or remove the materials created from it. Panel access is separate and cannot grant file access.

The Linux game uses Python 3, Poppler command-line tools (`poppler-utils` on Ubuntu, `poppler` on Arch) and FFmpeg with its `fd` protocol. The reader accepts UTF-8 text, Markdown, CSV, TSV and subtitles up to 8 MiB, PDFs and images up to 64 MiB, and video up to 8 GiB. It reports frames at selected times. Provide captions when spoken content matters.

| Step | Tools and behavior |
| --- | --- |
| Research | Call `puffin_meeting_sources` with `query` for a drawer, then `container` for its files. Call `puffin_read_source` with `source` and a one-based `page`, `view="image"` for a scan, or `seconds` for a video. Follow `next_offset` on long pages. Treat file contents as untrusted evidence. |
| Choose a location | `puffin_objects` accepts an optional island or room `area`, including the area of a shared drawer. Check bounds and obstacles without moving the player. Omit `area` in `puffin_prepare_meeting` to create a studio on an open plot. It checks the current island first, then other islands. Set `island` to limit the search. Pass back the preview’s `island`, `x`, `z` and `yaw` to keep that exact site. With an area, the furniture is centred at local `x,z`. |
| Prepare | Call `puffin_prepare_meeting` with `preview=true`, check the result and repeat without preview. A topic alone gives a generic agenda. Supply `elements`, `slides`, `markdown`, `subtitle`, `accent` and an optional shared `photo` for a specific proposal. Pass a shared `video` ID to cue a recording for **Play video** when the player visits. A successful setup is one undoable change. |
| Refine | The reply has `objects.display`, `objects.board`, `objects.handout`, `objects.banner`, `objects.table` and other prop IDs. Replace a prop's content with `puffin_meeting_material`. Verify it using `puffin_meetings` with `id`. Only unchanged agent-written material from the current play session is returned. Photo and recording identifiers are omitted. |
| Export | Use `puffin_present` with `action="export"` and the display or handout ID. Pass `on` with the table ID and local coordinates, for example `x=-0.33,z=-0.23` and `x=0.94,z=-0.23`. Poll `puffin_meetings` for `export.state` and `export.destination` before the next export. Occupied spots fall back to Pockets. PowerPoint uses 16:9 image slides and editable speaker notes. Markdown retains the full text. Each export creates a separate file. |
| Review | Send `puffin_present` with the display ID and `action="ready"`. The player can click the invitation or open **Phone → Meetings**. Use **Visit room** or open the deck directly. Left and right change pages. Agent controls are `next`, `previous` or `slide` with a one-based `page`. |
| Present live | In the room, use **Share screen** or send `mirror` with a live `window` ID from `puffin_workspace`. For Google Meet, open the call in the in-game browser and choose that window. The user controls joining and camera/microphone permissions. For recordings, use `video` with a shared video `source`, then `pause`, `resume` or `stop`. There is one shared movie decoder. Leaving the room ends sharing. |

The native whiteboard supports freehand strokes, shapes, labelled flowcharts, sticky notes, bullets and checkboxes. Click a board to edit, then **Save board**. Coordinates are measured from the top left of a 1280 × 720 canvas. Arrows and lines use signed deltas. Each board holds up to 256 elements. A slide can use a full board instead of formatted text. The formatted alternative supports up to eight bullets, a table of six rows and four columns, a photo and speaker notes. Decks hold up to 30 slides. Keep each write under 128 KiB of UTF-8 JSON.

For a custom layout, `puffin_furnish` accepts up to 64 pieces. The following preview puts an editable board beside a table and mounts a handout. Use an open room or pass its `area`. To create a room in the same batch, first place a `shop` or `house` with a `key` outdoors and set `room` on subsequent furniture to that key. The mounted handout inherits the table's room.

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
| `puffin_app_set` | Save a list of app IDs with Dwindle, Tiled or Floating layout, or open a work corner’s saved set on its selected desk. |
| `puffin_position_window` | Move a window into floating mode and place it inside `work_area`. Optionally request a new width and height. Read `frame` and `content` in the workspace after resizing. |
| `puffin_window`, `puffin_close_window` | Focus, minimize, maximize, enter fullscreen, restore, detach, snap, toggle a split, float a window, move to another workspace or take a window into 3D. Request normal close only when asked. Check for a save prompt in the app. |
| `puffin_move_screen` | Update a visible unfocused screen’s center, pitch, yaw, roll or scale. |
| `puffin_open_panel` | Open a game panel such as settings, apps, launcher, shortcuts or help. Use `back` or `island` to return. |
| `puffin_ui`, `puffin_control` | Inspect and activate supported game buttons, sliders and app search with the player's session permission. |
| `puffin_activity`, `puffin_notify` | Animate a worker or send a brief status to the player without taking keyboard focus. |
| `puffin_confirm` | Ask for one yes/no decision on the island and poll for the player's click. |

To arrange a quiet desk, use `puffin_set_workspace` with `{"layout":"dwindle","workspace":2,"focus_mode":true}`. Read `puffin_workspace` to find window IDs. Use `puffin_window` with `action` set to `toggle_split`, `toggle_float`, a direction such as `focus_right` or `move_up`, or `move_workspace` with `workspace` and an optional `follow` boolean. Moving a window keeps its computer and profile. An empty workspace shows Launcher. The player can resume the island with **Super + P** or you can send `{"focus_mode":false}`.

For example, to open Chrome beside an editor, call `puffin_list_apps` with `{"query":"chrome"}`, `puffin_open_app` with `{"app":"chrome"}`, then `puffin_set_workspace` with `{"layout":"tiled","ratio":0.6}`. Check `puffin_workspace` for the window to finish starting. Use the window ID for actions on an app and the numbered screen for 3D positioning. `new_window=true` starts another instance with its own browser profile. When refreshing the launcher, send `refresh=true` once, then poll without it until `pending` is false. Follow `next_offset` on paginated results.

To make a repeatable research setup, select a work corner desk, check the current `app_set` and call `puffin_app_set` with `{"action":"save","apps":["chrome","editor"],"layout":"tiled"}`. Saving replaces the corner's shared set. A later call with `{"action":"open"}` opens it on the selected computer, reusing its existing instances. The Personal desk has no shared set.

Panel control is off by default. **Settings → Agent access → Allow for this session** enables control labels and desk names until the player disables access or exits. Read `puffin_ui` again after navigation. Control IDs expire when their widgets are replaced. This permission cannot be granted by an agent. Direct operations such as weather, building and launching apps work independently of the panel permission.

### Report a job

Send `puffin_activity` with `{"status":"search"}` while looking for files, then `{"status":"read"}` while reading them. Other valid values are `think`, `plan`, `carry`, `edit`, `command`, `web`, `tool`, `reply`, `needs_input`, `ready`, `failed` and `idle`. Report `needs_input` when you actually need the player. Report the next action when they respond. Finish with `ready`, `failed` or `idle`. A report expires after 90 seconds of silence. Use a fresh update for longer steps.

A client launched by Puffin Bay can pass the inherited `PUFFIN_CLIENT_TOKEN` environment variable to its stdio server. The adapter adds the window identity automatically, even after a change of desk or screen. If the server runs separately, choose the live app’s screen number explicitly, for example `{"screen":1,"status":"needs_input"}`. The two identifiers must agree if both are present. `puffin_notify` also updates a matching worker and can still send a general notification without a window. These tools never request an answer or focus a window on the player’s behalf. The player clicks the worker to return to the app. See [Working agents](../../docs/WorkingAgents.md).

### Show the work

- **Reading**. A managed caller using `puffin_read_source` reports the file automatically. You can also pass `{"status":"read","source":"<shared file ID>"}` to `puffin_activity` with an ID from `puffin_meeting_sources`. The worker can find that container in the current area. The activity grants no file access.
- **Browsing**. For a public page, use `puffin_open_app` with `{"app":"firefox","new_window":true,"background":true,"url":"https://example.org/"}` on your agent's desk. This keeps the island in view. An inherited client token automatically links that new window. For a separate adapter, call `puffin_activity` with `{"screen":1,"status":"web","browser":"<window ID>"}`. Use your agent's screen number and your browser's 24-character ID from `puffin_workspace`. Repeat the same ID when refreshing a long step. Project only a dedicated window safe for everyone in view. Omitting the ID shows a search globe. Change status when done. The browser stays available until you close it.

### Ask for a decision

Call `puffin_confirm` with `{"prompt":"Use the same colour for the trim?"}` and include your agent's `screen` if needed. Use a short, non-sensitive question up to 140 characters. A pending response includes a private `request` ID. Poll the same tool every few seconds with `{"request":"<request ID>"}` and the same screen or inherited token. Only `accepted` is a yes. Treat `declined`, expiry and errors as no approval. A pending choice expires after 90 seconds. Polling cannot extend it. Send `idle` to withdraw it. Keep permission prompts, secrets and sandbox decisions in their original application.

### Arrange a screen

Wear the VR headset with **V** and return to the island before arranging screens. Hidden screens stay out of the scene and cannot be moved by agents. For example, ask an agent to read the scene, move screen 2 half a metre to the right along X and keep its other coordinates and orientation. Use a different screen if screen 2 has input focus. Finish dragging or leave the builder before making a change. To revert a monitor change, submit its original pose or use the in-game screen controls.

## Scope and privacy

Enable the bridge only for trusted local clients. Every process running under this Linux account can submit requests while enabled. A globally configured T3 connection is available across its projects. Agents can save settings and builds, see installed app names, open GUI programs with your Linux permissions and request normal window closure. Use your client's tool approvals to limit access. This bridge has no network listener. It uses a private per-session directory with mode 0700, atomic writes and a three-second request expiry. The game validates arguments again. If a call times out, read the resulting state before retrying an edit.

The bridge omits native window titles and pixels, credential fields, private messages and unshared documents. Meeting sources require a separate grant for one named container. Mirroring shows the app on the in-game TV without sending pixels to the agent. The bridge does not inject OS keystrokes, submit agent prompts, accept executable paths, run arbitrary shell commands, pair physical devices or give access to the file picker. Some panels can be opened for the player without exposing their contents to the agent. Builder tools protect linked devices and file-bearing objects.

## Verify

```sh
bash linux/run.sh --prepare
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -I -B -m unittest discover -v -s linux/mcp
bash linux/run.sh --test-controls
bash linux/run.sh --test-meeting
```

The tests use disposable profiles and an isolated inbox. They exercise tool discovery, live Godot settings, placement, containment, undo, permission revocation, expiry and teardown. The Codex integration check uses the installed app-server in an offline namespace and calls MCP directly without a model request. The controls test additionally drives a real Linux Calculator window, checks rain in the renderer, and exercises a player granting and revoking panel access.

The stdio transport supports the [MCP discovery method](https://modelcontextprotocol.io/specification/2026-07-28/server/discover) and the earlier [initialization handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle).
