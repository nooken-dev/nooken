# Puffin Bay · GameOS

Puffin Bay is a third-person workspace for Linux and Windows. A computer opens a work corner. On Linux each computer keeps its own app sessions, even when two desks share the same project. Photos, recordings, code and documents have their own places in the world.

![The player at a sunny island desk with a computer, printer, television, storage chest and two neighbours](docs/evidence/native/arrival.png)

[Watch a minute in the game with sound](docs/evidence/native/A-morning-in-Puffin-Bay.mp4) · [Listen to Cove Radio](docs/evidence/native/Cove-Radio.mp3)

## Repository layout

| Folder | Contents |
| --- | --- |
| [game/](game/) | Godot project, game configuration, runtime, world, gameplay features, interface, and bundled plugins |
| [plugins/](plugins/) | Independently packaged Christmas, Office, Moon, Snapmaker U1, and Tailscale extensions, plus installable themes |
| [platform/](platform/) | Native bridge and Linux, Windows, and macOS integrations |
| [scripts/](scripts/) | Launchers, builds, releases, and asset generation |
| [tests/](tests/) | Game and platform suites, UI checks, and plugin fixtures |
| [website/](website/) | Localized Astro site, documentation, marketplace preview, and trial links |
| [experiments/](experiments/) | Meridian, Unreal, the earlier web and Bevy builds, and the Workbench experiment |
| [docs/](docs/) and [assets/](assets/) | Guides, offline preview, reference captures, and editable source artwork |

Build the site and its Mac, Windows and Web trials with the [website guide](docs/Website.md).

## Play on Linux

Install on **Omarchy, Ubuntu or Arch Linux** with `bash platform/linux/install.sh` from a Linux checkout. At first launch, choose whether to keep your desktop or boot into Puffin Bay with its own lock screen. [Linux installation and recovery](docs/LinuxInstall.md)

Press **Ctrl + Alt + A** for **All apps** or **F8** for open windows. Launch installed Linux applications, including **T3 Code**, **Firefox** and **Google Chrome**. Choose a browser for each computer at the bottom of All apps. Click to work at full resolution, press **Esc** to go back to the island and **Ctrl + F8** to switch apps. **F9** shows live performance. The [optional MCP server](platform/linux/mcp/README.md) lets an agent change the weather, arrange windows, open apps, build, travel, [prepare meetings](platform/linux/mcp/README.md#prepare-a-meeting) and report progress. The game tools are on by default and follow `game.session.agent_tools_enabled` in [game.toml](game/game.toml).

**VR headset** · Press **V** while walking or click the headset in the upper right. With it on, your running apps appear as movable 3D screens. Take it off to clear the island while keeping your apps open. Try it in **Phone → Island → Outfits** or turn off the feature in **Settings → Integrations → Plugins**. Flat windows and the dock work either way.

**Work corners** · Press **M** to pick a project and its computer. Choose **Settings** to review what each desk shares and set Pip’s model and effort. Choose **Set up apps** to save a Dwindle, Tiled or Floating app set. **Ctrl + Alt + K** finds windows and Pip chats across projects, even from inside Firefox. See the [walkthrough](docs/Corners.md) and [what is isolated and tested](docs/CornerEvaluation.md).

**Working with several windows** · Select a computer on the island, open Firefox, then choose **New** in the dock to open another app. **Layout** offers **Dwindle** for splits, **Tiled** for a grid and **Floating** for free placement. Set the default layout and dock position in **Settings → Desktop & HUD → Window layout**. With the dock at the bottom, the numbered pockets move to the top. Change this with **Pockets position** in **Settings → Desktop & HUD**. Click the active app in the dock to minimize it, then click it again to restore it. See [window controls and session storage](docs/Linux.md#working-with-windows).

**Keyboard desktop** · **Super + Space** opens [Launcher](docs/DesktopKeys.md). Use **Super + arrows** to focus a neighbor, add **Shift** to move the window and press **Super + J** to flip its split. **Super + P** pauses the island and game audio while your apps run. In WSLg try **Ctrl + left Alt** in place of Super. **Ctrl + Alt + /** shows the shortcut guide.

On Linux, **Super + Shift + F** opens [Files](docs/Linux.md#files-inside-the-game). For [fullscreen app work](docs/LinuxPerformance.md#fullscreen-apps-at-3840--1600), use **F11** on the island, then **Super + F** on a window and **Super + P** for Focus.

**Develop on Windows with Linux apps** · Launch **Puffin Bay** from Start on the configured PC or use [scripts/launch/windows/Wayland.cmd](scripts/launch/windows/Wayland.cmd) in WSL2. The island, Rust bridge and apps run together in Linux. [Linux performance](docs/LinuxPerformance.md) covers the 160 Hz WSLg setup and measurements at each display stage. The [Windows presenter](docs/HighRefresh.md) remains available as a separate experiment.

## Agents on the island

Press **Ctrl + J**, send Pip a task and walk away from the desk. Watch the otter look for files, carry folders to a desk and work at a laptop as Codex reports progress. If Pip needs a decision, the otter comes to find you. Click the worker or press **E** nearby to open the right conversation. **Later** gives you a quiet minute.

[Watch Pip find a ferry brief and ask about the paint](docs/evidence/desktop/pip-at-work.mp4) · [See which agents report live activity](docs/WorkingAgents.md)

Ask an agent to design a sofa, a bicycle, or a character figure and add it to your Builder. Local agents can import or extend 3D collections through MCP and install or update ZIP add-ons while you play. The [agent authoring guide](platform/linux/mcp/README.md#author-assets-and-plugins) covers formats, placement, and plugin permissions.

Install a character ZIP, then switch characters in **Phone → Island → Outfits**. The [playable character guide](docs/Plugins.md#playable-characters) includes a ready-to-install robot and the manifest for making your own.

## Game configuration

Open the [interactive game preview](docs/ui-preview.html) from the checkout to explore the menus, HUD, widgets and settings with sample data. It loads local scripts, styles, artwork and fonts directly in the browser. Choose [UI guide](docs/ui-preview.html#guide) in the same preview to explore the [kitchen sink](docs/ui-preview.html#kitchen-sink) and [look up Paint variables](docs/ui-preview.html#guide-variables). Override individual [metrics](game/config.d/ui-metrics.toml) in `[ui.metrics]` or change a family multiplier in `[ui.sizing]`. Saving updates open bound controls. Reopen views that measure content only on creation.

For each UI change, update the [preview sources](docs/ui-preview/) with the game. Run `python3 scripts/ui_guide.py` to rebuild the preview and `python3 scripts/ui_guide.py --check` to verify it with Python 3.11 or newer. Run `python3 -m tests.ui.smoke_preview` with Chrome, Chromium or Edge installed to exercise the offline preview. Compare changed interactions in light and dark appearances at desktop and compact sizes. The [end-to-end test](tests/game/ui_reference_test.gd) exercises those paths in Godot.

In **Settings → Desktop & HUD → Edit HUD → Widgets**, change the column width, visibility, order and theme. You can also drag a widget by its face, use Alt + Up or Down when focused, or drag the column’s right edge. The printer appears when paired and the watch appears when worn.

Use **Settings → System → Stock settings** to search the defaults, edit values and apply or reset changes for the current profile. Type `$` in a supported color field to select a named color. Apply saves the profile’s changes in `stock-settings.toml`. The game loads that file after the stock configuration and before manual overrides. Saved preferences still take priority for settings that follow the profile.

Gameplay, layout, animation, and controls start in [game/game.toml](game/game.toml). The game then merges every `.toml` file directly in [game/config.d](game/config.d/) in alphabetical filename order. Later values take precedence for the same key. Adding, editing, renaming, or removing a file reloads those settings in about a second. A malformed edit leaves the last good settings active and reports the filename and error in the game log.

Set `lighting = "Night"` under `[preferences.world]` to change the island light on save. Use `"saved"` to return to the island’s saved lighting choice.

The `ui-*.toml` fragments separate light, dark, shared, badge, and widget colors. Appearance in Settings selects the active palette. `[ui.palette.shared]` supplies role defaults to both modes. A role in `[ui.palette]` overrides it in both modes.

Define reusable colors by their purpose under `[ui.colors]`. A role can use a reference such as `paper = "$dialog_surface"` or an explicit hex value such as `paper = "#fff9e9"`. Use `[ui.colors.light]` or `[ui.colors.dark]` to override a variable for one appearance. Saving a variable repaints its roles already on screen. [ui-colors.toml](game/config.d/ui-colors.toml)

For a machine or agent session, use `game/game.local.toml` or point `PUFFIN_GAME_CONFIG` at an absolute TOML path. The local patch applies last. You can also split local settings into `*.local.toml` fragments in `config.d`. Packaged builds merge their bundled settings first, then look for `game.toml`, `config.d`, and a local patch beside the executable or macOS app bundle. Saved player choices take precedence by default. Set `override_saved_preferences = true` under `[profile]` to use file values for supported preferences while retaining the saved choices.

## Play on Windows

**Unreal Engine 5.9** · [scripts/launch/windows/UnrealWayland.cmd](scripts/launch/windows/UnrealWayland.cmd) runs the Linux game, private Wayland compositor and apps together inside PuffinBay WSL2. [scripts/launch/windows/Unreal.cmd](scripts/launch/windows/Unreal.cmd) runs the Windows renderer. **F8** opens apps and manages windows, **Tab** opens the phone, **H** the watch and **V** the headset. See the [Unreal guide](docs/Unreal.md) for [Wayland setup](docs/Unreal.md#run-with-wayland), Windows capture, controls and performance measurements.

Open **[scripts/launch/windows/Play.cmd](scripts/launch/windows/Play.cmd)**. It starts **[dist/GameOS.exe](dist/GameOS.exe)** or builds it on the first launch in a source checkout. Keep the executable, PCK and Rust extension together. This edition runs locally as a Windows application. It has no game server or browser URL. The earlier [Three.js game](docs/Mossfall.md) and [Bevy project](experiments/native/Cargo.toml) have separate saves.

**To try real Windows apps on 3D monitors**, launch [scripts/launch/windows/Desktop.cmd](scripts/launch/windows/Desktop.cmd). See [controls, test results and limits](docs/WindowsDesktop.md). Press **F8**, choose a numbered slot and select a running window. Use **VR** to wear the headset and show the window in 3D. Choose **Calculator** to launch and connect a fresh instance. Drag a screen to move it, scroll during the drag for depth, drag its edges to scale and right-drag to rotate. Click for a flat window. Drag its title bar or resize from the outline. **Esc** returns you to the island without changing your headwear. **F9** shows performance. Keep source windows restored on a connected display. Edits and saves affect the real app. Closing a screen leaves its app running.

The regular build uses Windows x64, Vulkan and Microsoft Edge WebView2. Desktop.cmd selects Direct3D 12 for GPU capture. Local movies and music use the libmpv runtime installed by Setup. The game can start offline. Browsing the web, contacting other devices and sending Codex prompts depend on your connections and accounts.

Puffin Bay remembers the island window and the two picture-in-picture players separately. If a display is disconnected, it fits the restored window to an available screen. To clear saved positions and full screen, close the game and run `.\dist\GameOS.exe -- --reset-windows` from this folder.

## Try a project

For Linux, follow the [two-project walkthrough](docs/Corners.md#try-two-projects-on-linux). The steps below use the Windows Godot client.

1. **Make a desk.** Press **M → New corner**. Give it a name. Leave the folder blank for a private local project or link a folder on this computer. Keep shared [website sign-ins](docs/Browser.md#website-sign-ins) or use **Separate** for a different account. Choose **Build workstation** for just a desk, or **Build home** for a furnished study, workshop or media room. Preview a plot, rotate with **R**, then click the ground or choose **Build here**. Leave Builder with **B**.
2. **Collect references.** Press **Ctrl + L**, visit a page and select a passage. The browser menu can pin it to the corner’s research board with its title and URL. Press **Ctrl + Shift + X** to [crop a picture](docs/Browser.md#take-a-page-photo) and keep it in a frame. **Ctrl + Shift + S** compares two pages. Personalize a new tab with this project’s shortcuts and an island photograph.
3. **Write and test.** Press **Ctrl + K** from the island to open your installed text editor. Select files in **Project files** to put [source pins](docs/IslandGuide.md#leave-a-source-pin) on your desk. **Ctrl + Shift + J** opens Codex beside the browser. Review any attached passages before sending.
4. **Come back later.** Use **Ctrl + Shift + Q** to return to the island from the browser. **Ctrl + Space** resumes your last work view. Assign other projects to **Ctrl + 1–6** in Work corners. Add **Shift** to switch and resume work in one step.

**Linked folders are live.** Your desktop editor saves changes directly to the linked folder. Source pins open the live files. Dropping a file on the island makes a separate managed copy. Try dropping a single picture onto a table or shelf. Dropping a folder offers to link it. Moving a prop changes its place in Puffin Bay.

## Explore and build

| Input on the island | What happens |
| --- | --- |
| WASD, arrows or click open ground | Walk. Hold Shift to run. A held item changes ground clicks to placement. |
| Right drag, wheel, middle click | Orbit, zoom and reset the camera |
| Click or E · right click or F | Use a prop or inspect its other actions |
| Drag an item · R · Esc | Move a [portable item](docs/IslandGuide.md#drag-a-file), rotate it or cancel the move. Ctrl + Z / Y undoes or redoes a move. |
| Tab · F1 · Esc | Open your phone, see the guide or go back. Esc on the island opens Settings with empty hands. |
| H | Check [Puffin Watch](docs/IslandGuide.md#puffin-watch) and wear it to show CPU, memory and free disk space |
| I · 1–6 · X | Open Pockets, hold a quick item or place it |
| Ctrl + Alt + K | [Quick find](docs/Corners.md#quick-find) searches across projects. It also works inside the game browser and hosted Linux apps. |
| Ctrl + O · Ctrl + F | Bring in real files or find things anywhere in the world |
| Ctrl + V | [Preview clipboard contents](docs/IslandGuide.md#paste-into-pockets) as a picture, editable note or web compass |
| B · T · C | Build, visit another island or take an in-game photograph |
| Alt + 0 · Alt + 1–9 | View and run the project’s programmable desk keys |
| Ctrl + J | Prompt Pip using the installed Codex CLI |

Choose **Homes → Quick room** or build walls, windows, doors and roofs yourself. In Builder, drag a piece to move it or drag over open ground to select a group. **Shift + drag** adds objects to the selection, and **Shift + click** toggles the piece or group under the pointer. Hold **Alt** to bypass a tabletop. **G** changes the grid, **H** toggles roofs and **Shift + R** rotates by 15°. **Ctrl + D** duplicates a layout. **Ctrl + S** keeps a reusable furniture set. Use **Ctrl + Z / Y** to undo and redo.

## Listen

Press **Tab** and tap the music strip for [Cove Radio](docs/Playback.md#cove-radio). Choose a station, take a record to play on the stereo or turn a sleeve into a framed picture. The radio pauses for audible websites, movies and your work apps. **Play at work** lets you choose which projects have music. **Own station** remembers the station, track and listening position for one project. Open **Settings → Audio** for separate effects, ambience and music levels. Directional sound turns nearby water, printing and garden chimes with the camera. **Footsteps & desk keys** adjusts footfalls independently and lets you audition four desk keypad sounds. The keypad starts silent in each work corner.

[Listen to a short sampler](docs/evidence/native/Cove-Radio.mp3) · [See the 13 original sleeves](scripts/record_art/README.md)

## Where things live

An island file has a stable identity. A loose file stores its position and orientation in an island or room. On a table or [display rack](docs/IslandGuide.md#make-an-open-display) it keeps a local position, including shelf height and depth. Inside a case, frame, drive or device it follows the owner’s slot. The Rust extension validates the whole move, checks collisions and saves the revision before the scene updates. A USB prop is portable island storage. To transfer files to or from a real removable drive, use an import, export or linked project folder.

Use **Settings → System → Settings backups** to save or restore your game preferences and Stock settings on Windows, macOS, Linux and WSL. Read the [settings backup guide](docs/Backups.md).

The Windows save lives at `%APPDATA%\GameOS\Puffin Bay`. Keep this directory private. It includes the island index and previous revision, managed files, local projects, browser data, device settings, conversations and work history. **Archive** puts files away and keeps their contents on disk. The standalone [Backup.cmd](scripts/launch/windows/Backup.cmd) makes a checked copy of the whole Windows island with the game closed. [Restore.cmd](scripts/launch/windows/Restore.cmd) can restore to the same account and save path. Archives are unencrypted. Back up linked folders separately.

## Guides

| To do this | Read |
| --- | --- |
| Move around, store, restore and display files | [Island guide](docs/IslandGuide.md) |
| Switch projects, assign shortcuts, put away finished work | [Work corners](docs/Corners.md) |
| Manage sites, favorites, tabs, uploads, downloads and PiP | [Browser](docs/Browser.md) |
| Send tasks and connect project tools | [Codex and devices](docs/Connections.md) |
| Program desk shortcuts | [Desk keys](docs/Keypad.md) |
| Watch local films, add captions or edit CSV data | [Playback](docs/Playback.md) and [Tables](docs/Tables.md) |
| Connect lights and fans | [Home Assistant](docs/SmartHome.md) |
| Recover work, check archive contents and understand exclusions | [Backups](docs/Backups.md) |
| Install, manage, or write add-ons | [Plugins](docs/Plugins.md) |
| Design and publish a plugin interface | [Browser UI guide](docs/ui-preview.html#guide-plugins) and [publishing checklist](docs/ui-preview/README.md#publish-a-ui-plugin-guide) |

## Build and verify from source

Use an x64 Windows development environment with Rust 1.94 or later targeting MSVC, the Visual Studio C++ tools and Windows SDK, Node.js 22.18 or later, npm and the WebView2 Runtime. The full test suites also use FFmpeg on PATH. Existing game assets are ready to use. Blender is needed only to regenerate the modeled assets.

From the project root in PowerShell, run the command that matches your task.

```powershell
.\scripts/launch/windows/Setup.cmd
.\scripts/launch/windows/Setup.cmd --dev
.\scripts/launch/windows/Setup.cmd --check --verify-web
node tests/run-windows.mjs --public --compact
```

- Setup installs pinned Godot 4.8 tools and libmpv under `%LOCALAPPDATA%\GameOSTools`, plus the Windows templates under the Godot configuration directory. It compiles the Rust GDExtension and backup helper, imports assets and checks a staged export before publishing to `dist`.
- **--dev** stops at an editor-ready [project.godot](game/project.godot). The bridge uses godot-rust with the 4.7 API on the 4.8 runtime. **--refresh-art** re-renders inventory miniatures, home previews and furnished room plans from real meshes.
- **--check** adds Rust tests, formatting, Clippy and native integration suites. **--verify-web** checks example.org from the exported game and includes public web tests with **--check**. The **--compact** and **--web-audio** options also work with **--check**. **--offline** uses previously installed tools and cached dependencies. Close the running build and editor before updating their DLLs.
- **verify.mjs** uses disposable profiles and local browser fixtures. **--public** includes live public web pages. **--compact** selects 1000 × 654. **--web-audio** also plays a quiet local movie through WebView2 to check music ducking. Logs and JSON reports are in `target/godot/checks`. **--native-windows** adds a two-launch check with the real island, browser and movie windows. Failed runs retain their isolated profiles. Use **--keep-profiles** to keep successful test data for debugging. The suites skip signed-in Codex tasks and physical device commands.
- **node scripts/tour/record.mjs** records the [guided walkthrough](scripts/tour/README.md) with in-engine audio and a disposable character, project and island.
- A packaged self-check is available by running `dist\GameOS.exe -- --verify-island`. It uses a disposable profile and exits. Append `--measure` for an uncapped walking benchmark and `--stress` to measure Ultra quality in rain. Performance depends on your graphics driver, resolution and scene.

The game and UI live under [island](game/). [bridge](platform/bridge/) contains native services for persistence, browser windows, playback, coding and hardware. [backup](platform/windows/backup/) contains the offline backup tool. The release includes notices and `SHA256SUMS.txt`.

Format the shared, Windows, Linux and macOS bridge sources with `node scripts/format-bridge.mjs --fix`. The script uses [rustfmt's 140-column configuration](platform/bridge/rustfmt.toml) and then applies the pinned [bclippy](https://github.com/milewski/bclippy) formatter. `node scripts/format-bridge.mjs --check` and Windows Setup `--check` verify the combined output. The first run installs bclippy into `target/bridge-format` as a development tool.
