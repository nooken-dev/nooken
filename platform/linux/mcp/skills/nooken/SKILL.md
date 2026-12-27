---
name: nooken
description: Use Nooken MCP to build on the island, create live 3D assets and playable characters, and install or update game plugins.
---

# Nooken

To install Nooken on Omarchy, Arch or Ubuntu, see the [Linux setup guide](https://github.com/milewski/puffin-bay/blob/main/docs/LinuxInstall.md) in the source repository. Run `bash platform/linux/install.sh --mode alongside` for the normal desktop app, or use `--mode dedicated` when the owner wants the machine to boot into the locked Nooken session. Dedicated setup takes effect at the next reboot.

Use the configured `nooken` MCP server. The installed Linux command is `~/.local/bin/nooken-mcp`. Windows clients connected to PuffinBay WSL run this command inside the same distribution and Linux account as the game.

- Read `nooken_area`, `nooken_scene`, or `nooken_workspace` before moving objects or windows. Use the IDs returned by those tools.
- Use preview mode for construction and transfers when it is available. Ask the player before clearing an area or removing saved work.
- Use the island's Agent access controls for access to panel actions and selected files. Follow the permissions reported by the game.
- Use `nooken_notify` to report completed work, failures, or a decision the player needs to make.

## Create a new asset

1. Call `nooken_authoring` for the local guide. Make original geometry with Blender or another exporter. Export a self-contained static GLB 2.0 in metres, Y up, with core materials or embedded PNGs.
2. Call `nooken_import_collection` with a stable lowercase `collection` ID, display `name`, and an `objects` array. Each object has an `id`, `name`, and absolute `glb_path` on the Linux host running MCP. Add `icon_path` for a PNG and `"type":"character"` for a static character figure. To add another piece, send it under the same collection ID. To update a piece, reuse its object ID.
3. Read `nooken_build_catalog` with the returned section. If asked to place the asset, check `nooken_area` and `nooken_objects`, preview the new kind using `nooken_build`, commit a clear placement, and verify its ID in `nooken_objects`. The game stays open throughout.

## Create a playable character

1. Build one rig and bake the full animation set into the character GLB. Read the clip-by-clip guide for the exact names, action poses, contact timing, loop seams, and attachment markers. [Playable character clips](references/playable-character-clips.md)
2. Reference the GLB under `playable_characters` in `plugin.json`. Inspect the ZIP with `nooken_install_plugin` before installing. Use the reported clip names to fix the GLB if validation fails.
3. Enable the package, then use **Pockets → Add-ons → Preview** to preview and pick **Play as character**. Exercise the character in game to check motion and attachment alignment.

## Create or update functionality

Use an available game tool when it already supports the requested behavior. Use a ZIP plugin for new commands, events, viewers, wearables, or themes covered by plugin API 2. The local authoring guide describes the Wasm ABI and supported host effects. For features that need new engine or gameplay hooks, work in the game's `plugins/` source and test that build using the repository instructions.

1. Build the ZIP with `plugin.json` at its root. Use a stable author-owned package ID and change its version for each update. Use `nooken_authoring` to get the Plugin API and running game version. Set `api` to the advertised value and declare `min_game_version` as the first game release with the features the ZIP uses. Use the Rust SDK for Wasm guests. [SDK guide](https://github.com/nooken-dev/nooken/tree/main/sdk/rust)
2. Put the ZIP into the Incoming directory from `nooken_authoring`. Call `nooken_install_plugin` with its filename alone to inspect. Install by passing back the returned digest. For an update, also send the installed digest as `replaces`.
3. Pass `enable=true` for a package that requests no permissions. For other packages, tell the player which permissions to review in **Settings → Integrations → Plugins**. Check activation and errors with `nooken_plugins`, then exercise the intended behavior. Use `nooken_run_plugin_command` to invoke an enabled command.

Reconnect if a game update changed the tool list.
