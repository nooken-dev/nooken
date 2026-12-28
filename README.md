# Nooken

<img src="game/assets/art/nooken-logo.svg" width="156" height="156" alt="">

Nooken is a third-person workspace for Linux and Windows. A computer opens a work corner. On Linux each computer keeps its own app sessions, even when two desks share the same project. Photos, recordings, code and documents have their own places in the world.

![Nooken in daylight](docs/ui-preview/assets/bay-day.webp)

## Repository layout

| Folder | Contents |
| --- | --- |
| [game/](game/) | Godot project, game configuration, runtime, world, gameplay features, interface, and bundled plugins |
| [plugins/](https://github.com/nooken-dev/nooken-plugins) | Pinned submodule with the official source extensions and installable add-ons |
| [platform/](platform/) | Native bridge and Linux, Windows, and macOS integrations |
| [scripts/](scripts/) | Launchers, builds, releases, and asset generation |
| [tests/](tests/) | Game and platform suites, UI checks, and plugin fixtures |
| [docs/](docs/) and [assets/](assets/README.md) | Guides, offline preview, and editable source artwork |

The localized site, player guides and plugin marketplace live in the [Nooken website repository](https://github.com/nooken-dev/nooken-website).

Initialize the official plugin checkout after cloning with `git submodule update --init plugins`. Use `git clone --recurse-submodules` for new development checkouts.

## Play on Linux

Install on **Omarchy, Ubuntu or Arch Linux** with `bash platform/linux/install.sh` from a Linux checkout. At first launch, choose whether to keep your desktop or boot into Nooken with its own lock screen. [Linux installation and recovery](docs/LinuxInstall.md)

Press **Ctrl + Alt + A** for **All apps** or **F8** on the island for the window picker. Launch installed Linux applications such as **T3 Code**, **Firefox** and **Google Chrome**. Click a window to work at full resolution and press **Ctrl + F8** to switch apps. **F9** on the island or **Super + F9** in an app shows live performance.

**Return to the island** with **Super + Shift + Esc** or click the location badge in the dock. If an app fills the screen, the first press leaves full screen. **Esc** goes to the focused app. In WSLg you can also use **Ctrl + left Alt + Shift + Esc**.

The [optional MCP server](platform/linux/mcp/README.md) lets an agent change the weather, arrange windows, open apps, build, travel and report progress. The game tools are on by default and follow `game.session.agent_tools_enabled` in [game.toml](game/game.toml).

**VR headset** · Press **V** while walking or click the headset in the upper right. With it on, your running apps appear as movable 3D screens. Take it off to clear the island while keeping your apps open. Manage the feature in **Settings → Integrations → Plugins**. Flat windows and the dock work either way.

**Desk profiles** · On Linux, open a computer on the island to use its saved apps and workspaces. **Ctrl + Alt + K** opens the Launcher to find apps, windows and island objects. [Desk profiles and the Launcher](docs/Corners.md)

**Working with several windows** · Select a computer on the island, open Firefox, then press **Super + Space** to open another app in the Launcher. **Layout** offers **Dwindle** for splits, **Tiled** for a grid, **Niri** for a horizontal strip and **Floating** for free placement. Set the default layout and dock position in **Settings → Desktop → Window layout**. With the dock at the bottom, the numbered pockets move to the top. Change this in **Settings → Island HUD → Pockets position**. Click the active app in the dock to minimize it, then click it again to restore it. See [window controls and session storage](docs/Linux.md#working-with-windows).

**Keyboard desktop** · **Super + Space** opens the [Launcher](docs/DesktopKeys.md). Use **Super + arrows** to switch windows, add **Shift** to move a window and press **Super + J** to flip its split. **Super + P** pauses the island and game audio while your apps run. **Super + K** opens Keyboard shortcuts. In WSLg try **Ctrl + left Alt** in place of Super and **Ctrl + left Alt + /** for the shortcut guide.

On Linux, **Super + Shift + F** opens [Files](docs/Linux.md#files-inside-the-game). For [fullscreen app work](docs/LinuxPerformance.md#fullscreen-apps-at-3840--1600), use **F11** on the island, then **Super + F** on a window and **Super + P** for Focus.

**Develop on Windows with Linux apps** · Launch **Nooken** from Start on the configured PC or use [scripts/launch/windows/Wayland.cmd](scripts/launch/windows/Wayland.cmd) in WSL2. The island, Rust bridge and apps run together in Linux. [Linux performance](docs/LinuxPerformance.md) covers WSLg graphics and high-refresh setup. The [Windows presenter](docs/HighRefresh.md) remains available as a separate experiment.

## Agents on the island

Open your configured agent from a computer or the **Launcher**. Send prompts, choose models and manage conversations inside your harness. On Linux, supported apps can show their activity through island characters. Click a character or press **E** nearby to return to its app. [Working agents](docs/WorkingAgents.md)

Ask an agent to design a sofa, a bicycle, or a character figure and add it to your Builder. Local agents can import or extend 3D collections through MCP and install or update ZIP add-ons while you play. The [agent authoring guide](platform/linux/mcp/README.md#author-assets-and-plugins) covers formats, placement, and plugin permissions.

Install a character ZIP, then open its entry in **Settings → Integrations → Plugins** to preview and select the character. The [playable character guide](docs/Plugins.md#playable-characters) includes a ready-to-install robot and the manifest for making your own.

## Game configuration

Open the [interactive game preview](docs/ui-preview.html) from the checkout to explore the menus, HUD, widgets and settings with sample data. It loads local scripts, styles, artwork and fonts directly in the browser. Choose [UI guide](docs/ui-preview.html#guide) in the same preview to explore the [kitchen sink](docs/ui-preview.html#kitchen-sink) and [look up Paint variables](docs/ui-preview.html#guide-variables). Override individual [metrics](game/config.d/ui-metrics.toml) in `[ui.metrics]` or change a family multiplier in `[ui.sizing]`. Saving updates open bound controls. Reopen views that measure content only on creation.

Use [Screen patterns](docs/ui-preview.html#guide-composition) to try the spacing, button and navigation rules in a working example. The [interface audit](docs/UiAudit.md) explains the decisions and how to check a new screen.

For each UI change, update the [preview sources](docs/ui-preview/) with the game. Run `python3 scripts/ui_guide.py` to rebuild the preview and `python3 scripts/ui_guide.py --check` to verify it with Python 3.11 or newer. Run `python3 -m tests.ui.smoke_preview` with Chrome, Chromium or Edge installed to exercise the offline preview. Compare changed interactions in light and dark appearances at desktop and compact sizes. The [end-to-end test](tests/game/ui_reference_test.gd) exercises those paths in Godot.

In **Settings → Island HUD → Edit HUD → Widgets**, change the column width, visibility, order and theme. You can also drag a widget by its face, use Alt + Up or Down when focused, or drag the column’s right edge. The printer appears when paired and the watch appears when worn.

Use **Settings → System → Stock settings** to search the defaults, edit values and apply or reset changes for the current profile. Type `$` in a supported color field to select a named color. Apply saves the profile’s changes in `stock-settings.toml`. The game loads that file after the stock configuration and before manual overrides. Saved preferences still take priority for settings that follow the profile.

Gameplay, layout, animation, and controls start in [game/game.toml](game/game.toml). The game then merges every `.toml` file directly in [game/config.d](game/config.d/) in alphabetical filename order. Later values take precedence for the same key. Adding, editing, renaming, or removing a file reloads those settings in about a second. A malformed edit leaves the last good settings active and reports the filename and error in the game log.

Set `lighting = "Night"` under `[preferences.world]` to change the island light on save. Use `"saved"` to return to the island’s saved lighting choice.

The `ui-*.toml` fragments separate light, dark, shared, badge, and widget colors. Appearance in Settings selects the active palette. `[ui.palette.shared]` supplies role defaults to both modes. A role in `[ui.palette]` overrides it in both modes.

Define reusable colors by their purpose under `[ui.colors]`. A role can use a reference such as `paper = "$dialog_surface"` or an explicit hex value such as `paper = "#fff9e9"`. Use `[ui.colors.light]` or `[ui.colors.dark]` to override a variable for one appearance. Saving a variable repaints its roles already on screen. [ui-colors.toml](game/config.d/ui-colors.toml)

For a machine or agent session, use `game/game.local.toml` or point `NOOKEN_GAME_CONFIG` at an absolute TOML path. The local patch applies last. You can also split local settings into `*.local.toml` fragments in `config.d`. Packaged builds merge their bundled settings first, then look for `game.toml`, `config.d`, and a local patch beside the executable or macOS app bundle. Saved player choices take precedence by default. Set `override_saved_preferences = true` under `[profile]` to use file values for supported preferences while retaining the saved choices.

## Play on Windows

Open **[scripts/launch/windows/Play.cmd](scripts/launch/windows/Play.cmd)**. It starts `dist/Nooken.exe` or builds it on the first launch in a source checkout. Keep the executable, PCK and Rust extension together. This edition runs locally as a Windows application. It has no game server or browser URL.

**To try real Windows apps on 3D monitors**, launch [scripts/launch/windows/Desktop.cmd](scripts/launch/windows/Desktop.cmd). See [controls and capture limits](docs/WindowsDesktop.md). Press **F8**, choose a numbered slot and select a running window. Use **VR** to wear the headset and show the window in 3D. Choose **Calculator** to launch and connect a fresh instance. Drag a screen to move it, scroll during the drag for depth, drag its edges to scale and right-drag to rotate. Click for a flat window. Drag its title bar or resize from the outline. **Esc** returns you to the island without changing your headwear. **F9** shows performance. Keep source windows restored on a connected display. Edits and saves affect the real app. Closing a screen leaves its app running.

The regular build uses Windows x64 and Vulkan. PDFs open in the system’s default PDF app. Desktop.cmd selects Direct3D 12 for GPU capture. Local movies and music use the libmpv runtime installed by Setup. The game can start offline. Browsing the web and contacting other devices depend on your connections and accounts.

Nooken remembers the island window and the two picture-in-picture players separately. If a display is disconnected, it fits the restored window to an available screen. To clear saved positions and full screen, close the game and run `.\dist\Nooken.exe -- --reset-windows` from this folder.

## Try a project

1. Press **B** and use Build to place a desk and computer. Open the computer to access apps or use **Ctrl + L** to open the [browser](docs/Browser.md).
2. Copy a page address and choose **Paste** in Pockets to keep the link. Add a **Web link** to save a reference on the Research board.
3. Use **Project files** at a desk to find local files and make [source pins](docs/IslandGuide.md#leave-a-source-pin). Drop an image on a shelf or frame to keep an island copy.

## Explore and build

| Input on the island | What happens |
| --- | --- |
| WASD, arrows or click open ground | Walk. Hold Shift to run. A held item changes ground clicks to placement. |
| Right drag, wheel, middle click | Orbit, zoom and reset the camera |
| Click or E · right click or F | Use a prop or inspect its other actions |
| Drag an item · R · Esc | Move a [portable item](docs/IslandGuide.md#drag-a-file), rotate it or cancel the move. Ctrl + Z / Y undoes or redoes a move. |
| F1 · Esc | Open the guide or go back. Esc on the island opens Settings with empty hands. |
| H | Check [Nooken Watch](docs/IslandGuide.md#nooken-watch) and wear it to show CPU, memory and free disk space |
| I · 1–0 · X | Open Pockets, hold a quick item or place it |
| Ctrl + Alt + K | The [Launcher](docs/Corners.md#quick-find) searches across projects. It also works inside hosted Linux apps. |
| Ctrl + O · Ctrl + F | Bring in real files or find things anywhere in the world |
| Ctrl + V | [Paste clipboard contents](docs/IslandGuide.md#paste-into-pockets) as a file, picture, text copy or web link |
| B · T | Build or visit another island |

Choose **Homes → Quick room** or build walls, windows, doors and roofs yourself. In Builder, drag a piece to move it or drag over open ground to select a group. **Shift + drag** adds objects to the selection, and **Shift + click** toggles the piece or group under the pointer. Hold **Alt** to bypass a tabletop. **G** changes the grid, **H** toggles roofs and **Shift + R** rotates by 15°. **Ctrl + D** duplicates a layout. **Ctrl + S** keeps a reusable furniture set. Use **Ctrl + Z** to undo and **Ctrl + Y** to redo.

## Listen

Hold an imported record and use a stereo, or hold a tape and use a TV. Open **Settings → Audio** to adjust effects and ambience. [Movies, music and desk sounds](docs/Playback.md)

## Where things live

An island file has a stable identity. A loose file stores its position and orientation in an island or room. On a table or [display rack](docs/IslandGuide.md#make-an-open-display) it keeps a local position, including shelf height and depth. Inside a case, frame, drive or device it follows the owner’s slot. The Rust extension validates the whole move, checks collisions and saves the revision before the scene updates. A USB prop is portable island storage. To transfer files to or from a real removable drive, use an import, export or linked project folder.

Use **Settings → System → Settings backups** to save or restore your game preferences and Stock settings on Windows, macOS, Linux and WSL. Read the [settings backup guide](docs/Backups.md).

The Windows save lives at `%APPDATA%\GameOS\Nooken`. Keep this directory private. It includes the island index and previous revision, managed files, local projects, device settings, conversations and work history. **Archive** puts files away and keeps their contents on disk. The standalone [Backup.cmd](scripts/launch/windows/Backup.cmd) makes a checked copy of the whole Windows island with the game closed. [Restore.cmd](scripts/launch/windows/Restore.cmd) can restore to the same account and save path. Archives are unencrypted. Back up linked folders separately.

## Guides

| To do this | Read |
| --- | --- |
| Move around, store, restore and display files | [Island guide](docs/IslandGuide.md) |
| Resume a computer and find open windows | [Desk profiles](docs/Corners.md) |
| Manage sites, favorites, tabs, uploads, downloads and PiP | [Browser](docs/Browser.md) |
| Send tasks and connect project tools | [Agents and devices](docs/Connections.md) |
| Watch local films, add captions or open spreadsheets | [Playback](docs/Playback.md) and [Spreadsheets](docs/Tables.md) |
| Recover work, check archive contents and understand exclusions | [Backups](docs/Backups.md) |
| Install, manage, or write add-ons | [Plugins](docs/Plugins.md) |
| Design and publish a plugin interface | [Browser UI guide](docs/ui-preview.html#guide-plugins) and [publishing checklist](docs/ui-preview/README.md#publish-a-ui-plugin-guide) |

## Build and verify from source

Use an x64 Windows development environment with Rust 1.94 or later targeting MSVC, the Visual Studio C++ tools and Windows SDK, Node.js 22.18 or later and npm. The full test suites also use FFmpeg on PATH. Existing game assets are ready to use. Blender is needed only to regenerate the modeled assets.

From the project root in PowerShell, run the command that matches your task.

```powershell
.\scripts/launch/windows/Setup.cmd
.\scripts/launch/windows/Setup.cmd --dev
.\scripts/launch/windows/Setup.cmd --check
node tests/run-windows.mjs --compact
```

- Setup installs pinned Godot 4.8 tools and libmpv under `%LOCALAPPDATA%\GameOSTools`, plus the Windows templates under the Godot configuration directory. It compiles the Rust GDExtension and backup helper, imports assets and checks a staged export before publishing to `dist`.
- **--dev** stops at an editor-ready [project.godot](game/project.godot). The bridge uses godot-rust with the 4.7 API on the 4.8 runtime. **--refresh-art** re-renders inventory miniatures, home previews and furnished room plans from real meshes.
- **--check** adds Rust tests, formatting, Clippy and native integration suites. Add **--compact** to test at 1000 × 654. **--offline** uses previously installed tools and cached dependencies. Close the running build and editor before updating their DLLs.
- **tests/run-windows.mjs** uses disposable profiles. **--compact** selects 1000 × 654. Logs and JSON reports are in `target/godot/checks`. Failed runs retain their isolated profiles. Use **--keep-profiles** to keep successful test data for debugging. The suites skip signed-in agent sessions and physical device commands.
- **node scripts/tour/record.mjs** records the [guided walkthrough](scripts/tour/README.md) with in-engine audio and a disposable character, project and island.
- A packaged self-check is available by running `dist\Nooken.exe -- --verify-island`. It uses a disposable profile and exits. Append `--measure` for an uncapped walking benchmark and `--stress` to measure Ultra quality in rain. Performance depends on your graphics driver, resolution and scene.

The game and UI live under [island](game/). [bridge](platform/bridge/) contains native services for persistence, desktop windows, playback, coding and hardware. [backup](platform/windows/backup/) contains the offline backup tool. The release includes notices and `SHA256SUMS.txt`.

Run `node scripts/format-bridge.mjs --check` from the checkout to check Rust names in the window manager, compositor, screen sharing helper and output service. The same command checks the shared, Windows, Linux and macOS bridges with [rustfmt at 140 columns](platform/bridge/rustfmt.toml) followed by [bclippy](https://github.com/milewski/bclippy) block padding. Use `--fix` to apply bridge whitespace changes. Rename flagged declarations and their uses together. Windows Setup `--check` runs the same checks.

The [Rust checker](scripts/rust-checks/Cargo.toml) pins bclippy as a development tool with its own Cargo lockfile. The first run fetches its dependencies. Add `--offline` to the Node command to reuse the Cargo cache. Player builds have no dependency on the checker.
