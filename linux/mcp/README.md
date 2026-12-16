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
| `puffin_walk`, `puffin_camera`, `puffin_travel` | Walk or stop, change the camera, visit other islands, enter homes or return outside. |
| `puffin_interact` | Sit or stand, open doors and gates, hold items and switch unlinked game lights or fans. |

Open the island before building. Read `puffin_area` and `puffin_build_catalog`, preview the proposed build with `preview=true`, then repeat without preview if the location is valid. `puffin_edit_object`, `puffin_store` and `puffin_paint` also support previews. The island enforces the game's collision, capacity and placement rules. World X and Z are in metres, Y points up and angles are degrees. A mounted item uses local coordinates relative to the support in `on`. Refresh session IDs after a restart and check the current area again after travelling.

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

To arrange a quiet desk, use `puffin_set_workspace` with `{"layout":"dwindle","workspace":2,"focus_mode":true}`. Read `puffin_workspace` to find window IDs. Use `puffin_window` with `action` set to `toggle_split`, `toggle_float`, a direction such as `focus_right` or `move_up`, or `move_workspace` with `workspace` and an optional `follow` boolean. Moving a window keeps its computer and profile. An empty workspace shows Launcher. The player can resume the island with **Super + P** or you can send `{"focus_mode":false}`.

For example, to open Chrome beside an editor, call `puffin_list_apps` with `{"query":"chrome"}`, `puffin_open_app` with `{"app":"chrome"}`, then `puffin_set_workspace` with `{"layout":"tiled","ratio":0.6}`. Check `puffin_workspace` for the window to finish starting. Use the window ID for actions on an app and the numbered screen for 3D positioning. `new_window=true` starts another instance with its own browser profile. When refreshing the launcher, send `refresh=true` once, then poll without it until `pending` is false. Follow `next_offset` on paginated results.

To make a repeatable research setup, select a work corner desk, check the current `app_set` and call `puffin_app_set` with `{"action":"save","apps":["chrome","editor"],"layout":"tiled"}`. Saving replaces the corner's shared set. A later call with `{"action":"open"}` opens it on the selected computer, reusing its existing instances. The Personal desk has no shared set.

Panel control is off by default. **Settings → Agent access → Allow for this session** enables control labels and desk names until the player disables access or exits. Read `puffin_ui` again after navigation. Control IDs expire when their widgets are replaced. This permission cannot be granted by an agent. Direct operations such as weather, building and launching apps work independently of the panel permission.

### Report a job

Send `puffin_activity` with `{"status":"search"}` while looking for files, then `{"status":"read"}` while reading them. Other valid values are `think`, `plan`, `carry`, `edit`, `command`, `web`, `tool`, `reply`, `needs_input`, `ready`, `failed` and `idle`. Report `needs_input` when you actually need the player. Report the next action when they respond. Finish with `ready`, `failed` or `idle`. A report expires after 90 seconds of silence. Use a fresh update for longer steps.

A client launched by Puffin Bay can pass the inherited `PUFFIN_CLIENT_TOKEN` environment variable to its stdio server. The adapter adds the window identity automatically, even after a change of desk or screen. If the server runs separately, choose the live app’s screen number explicitly, for example `{"screen":1,"status":"needs_input"}`. The two identifiers must agree if both are present. `puffin_notify` also updates a matching worker and can still send a general notification without a window. These tools never request an answer or focus a window on the player’s behalf. The player clicks the worker to return to the app. See [Working agents](../../docs/WorkingAgents.md).

### Arrange a screen

Wear the VR headset with **V** and return to the island before arranging screens. Hidden screens stay out of the scene and cannot be moved by agents. For example, ask an agent to read the scene, move screen 2 half a metre to the right along X and keep its other coordinates and orientation. Use a different screen if screen 2 has input focus. Finish dragging or leave the builder before making a change. To revert a monitor change, submit its original pose or use the in-game screen controls.

## Scope and privacy

Enable the bridge only for trusted local clients. Every process running under this Linux account can submit requests while enabled. A globally configured T3 connection is available across its projects. Agents can save settings and builds, see installed app names, open GUI programs with your Linux permissions and request normal window closure. Use your client's tool approvals to limit access. This bridge has no network listener. It uses a private per-session directory with mode 0700, atomic writes and a three-second request expiry. The game validates arguments again. If a call times out, read the resulting state before retrying an edit.

The bridge omits native window titles and pixels, private documents, credential fields and messages. It does not inject OS keystrokes, submit agent prompts, accept executable paths, run arbitrary shell commands, pair physical devices or give access to the file picker. Some panels can be opened for the player without exposing their contents to the agent. Builder tools protect linked devices and file-bearing objects. New meshes, mechanics and arbitrary code still go through source changes and testing.

## Verify

```sh
bash linux/run.sh --prepare
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -I -B -m unittest discover -v -s linux/mcp
bash linux/run.sh --test-controls
```

The tests use disposable profiles and an isolated inbox. They exercise tool discovery, live Godot settings, placement, containment, undo, permission revocation, expiry and teardown. The Codex integration check uses the installed app-server in an offline namespace and calls MCP directly without a model request. The controls test additionally drives a real Linux Calculator window, checks rain in the renderer, and exercises a player granting and revoking panel access.

The stdio transport supports the [MCP discovery method](https://modelcontextprotocol.io/specification/2026-07-28/server/discover) and the earlier [initialization handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle).
