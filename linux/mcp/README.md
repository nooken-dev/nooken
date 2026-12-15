# Puffin Bay MCP

The live bridge is optional and local to a Linux session. Start Puffin Bay from its source directory with the bridge enabled.

```sh
PUFFIN_MCP=1 bash linux/run.sh
```

The [WSL host renderer](../../docs/HighRefresh.md) accepts `bash linux/run.sh --high-refresh --mcp`. The private inbox and file permissions stay in the Linux service. The game validates the same five operations in either mode.

In a Linux MCP client, use stdio with command `/usr/bin/python3` and one argument, the absolute path to `linux/mcp/server.py`. For this checkout the command line is

```sh
/usr/bin/python3 /home/puffin/code/GameOS/linux/mcp/server.py
```

The client can start before the game. Tool discovery works offline. A call needs one running, enabled game under the same Linux user and `XDG_RUNTIME_DIR`. Launch without `PUFFIN_MCP` to disable access. No Python packages are needed.

## What an agent can do

| Tool | Effect |
| --- | --- |
| `puffin_scene` | Read area bounds, player position, visible screen numbers and poses, and up to 128 ground decorations in the current area. |
| `puffin_activity` | Update the worker for a live Linux T3 Code, OpenCode or Codex window. Supply one status and, if needed, a screen number. |
| `puffin_notify` | Show an agent status without changing focus. Use `ready`, `needs_input` or `failed` and optionally a screen number. Rate limited to one notice every three seconds. |
| `puffin_move_screen` | Move a monitor by its visible number in this session. Supply its new center in world metres with Y up. Optional pitch, yaw and roll use degrees. Optional uniform scale ranges from 0.18 to 4. The center must remain in view, the screen must face the camera and the bottom must stay above ground. The active app keeps focus. |
| `puffin_place_decor` | Save one catalog item at X and Z through normal island placement checks. Choices include flowers, tulips, bush, rock, lamp, rug, chair and table. Press **Ctrl + Z** in walking view to undo a placement. |

### Report a job

Send `puffin_activity` with `{"status":"search"}` while looking for files, then `{"status":"read"}` while reading them. Other valid values are `think`, `plan`, `carry`, `edit`, `command`, `web`, `tool`, `reply`, `needs_input`, `ready`, `failed` and `idle`. Report `needs_input` when you actually need the player. Report the next action when they respond. Finish with `ready`, `failed` or `idle`. A report expires after 90 seconds of silence. Use a fresh update for longer steps.

A client launched by Puffin Bay can pass the inherited `PUFFIN_CLIENT_TOKEN` environment variable to its stdio server. The adapter adds the window identity automatically, even after a change of desk or screen. If the server runs separately, choose the live app’s screen number explicitly, for example `{"screen":1,"status":"needs_input"}`. The two identifiers must agree if both are present. `puffin_notify` also updates a matching worker and can still send a general notification without a window. These tools never request an answer or focus a window on the player’s behalf. The player clicks the worker to return to the app. See [Working agents](../../docs/WorkingAgents.md).

### Arrange a screen

Wear the VR headset with **V** and return to the island before arranging screens. Hidden screens stay out of the scene and cannot be moved by agents. For example, ask an agent to read the scene, move screen 2 half a metre to the right along X and keep its other coordinates and orientation. Use a different screen if screen 2 has input focus. Finish dragging or leave the builder before making a change. To revert a monitor change, submit its original pose or use the in-game screen controls.

This bridge grants the same local Linux user permission to invoke all five tools while enabled. Every process running as that user shares the permission. It opens no network listener. Each game instance uses a fresh private directory with mode 0700 in the user's runtime directory. Requests are atomically published, expire after three seconds and are checked again in the game before execution. On timeout, check the scene before retrying a placement.

The game shares no app pixels, keystrokes, titles, file metadata or credentials through these tools. The tools cannot run code, open applications, edit arbitrary files, import meshes or remove objects. Adding new artwork or mechanics remains a source change with the normal review and testing workflow.

## Verify

From the repository root, prepare the Linux runtime and run the isolated test.

```sh
bash linux/run.sh --prepare
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 linux/mcp/test_server.py
```

The test starts a headless scene with the real Rust island index in a temporary directory and a single mock screen. It checks stdio discovery, live scene reads, invalid arguments, worker reports, safe movement, collision checks, placement, undo and teardown. The stdio transport supports the [MCP discovery method](https://modelcontextprotocol.io/specification/2026-07-28/server/discover) and the earlier [initialization handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle).
