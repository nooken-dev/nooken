# Puffin Bay in Unreal Engine 5.9

Use [scripts/launch/windows/UnrealWayland.cmd](../scripts/launch/windows/UnrealWayland.cmd) to run the Linux game and its desktop together inside PuffinBay WSL2. After setup, launch it without arguments and press **F8** to open apps. The [Windows renderer](../scripts/launch/windows/Unreal.cmd) and [original Godot game](../scripts/launch/windows/Play.cmd) remain available.

## Run with Wayland

The Unreal clients use the same [wlroots compositor](../platform/linux/compositor/README.md), [app registry](../platform/linux/bridge/src/desktop/registry.rs) and [session profiles](../platform/linux/bridge/src/session.rs) as the Linux Godot game. Each launched app gets a private display. The game receives the app's submitted buffers, dispatches input to its Wayland seat and handles new top-level windows. Save documents before quitting. Exiting the game disconnects the session.

Prepare the PuffinBay distribution using the [Linux prerequisites](Linux.md#build-on-linux), including the installed apps, a populated Cargo cache, wlroots 0.20.3, rsync and the Linux Godot executable for asset import. The configured account is `puffin`. On WSLg, install the dependencies listed in [build-dzn.sh](../platform/linux/build-dzn.sh) and `wayland-utils` for display refresh detection.

Extract Epic's `Linux_Unreal_Engine_5.9.0.zip` into `~/.local/opt/UnrealEngine-5.9.0` in WSL, or set `UE_5_9_ROOT` in the Linux shell. Fab and Bridge are optional. The directory must contain `Engine/Binaries/Linux/UnrealEditor`. The following commands import assets with Linux Godot, build the Rust shared library, compile the Unreal module inside WSL and run the game. The Linux renderer receives buffers directly from wlroots in the same process.

```powershell
.\scripts/launch/windows/UnrealWayland.cmd --setup
.\scripts/launch/windows/UnrealWayland.cmd --package
.\scripts/launch/windows/UnrealWayland.cmd --verify
.\scripts/launch/windows/UnrealWayland.cmd --test-wayland
.\scripts/launch/windows/UnrealWayland.cmd
```

The [setup tool](../experiments/unreal/Tools/SetupWayland.mjs) streams tracked sources and assets into `~/.cache/puffin/unreal/source` on ext4. Imports, compilation, packaging and gameplay run on the Linux filesystem. Keep edits in the checkout. Running `--setup` again replaces this snapshot while preserving build directories and saves. Follow it with `--package` for a Linux Development build or `--build` for the editor module alone. The launcher uses the latest local package when it is newer than the editor module. Use `--editor` to run the editor game. Linux saves live under `$XDG_DATA_HOME/puffin-bay/island-unreal` or `~/.local/share/puffin-bay/island-unreal` by default.

On WSLg the [Linux launcher](../experiments/unreal/RunLinux.sh) selects Vulkan SM5 and builds a [private Mesa Dozen driver](../experiments/unreal/Tools/BuildDozen.sh) under `~/.cache/puffin/unreal/driver`. System Mesa and Godot keep their own drivers. The [Unreal patch](../platform/linux/dzn-wsl-unreal.patch) exposes host query reset to Vulkan 1.1 clients and fixes alignment for device-address buffers. Dozen is experimental. The launcher disables speculative pipeline creation, GPU crash markers and dynamic global uniform buffers on this path. Dozen supports 1× and 4× MSAA here. Light and Balanced use 1×, High and Ultra use 4×. The compositor follows the current display mode reported by `wayland-info`, up to 240 Hz, with a 60 Hz fallback. Set `PUFFIN_APP_HZ` in Linux to override it.

On Wayland displays above 60 Hz, normal play and `--editor` use the detected refresh rate as the FPS limit, up to 240 Hz. The launcher disables Unreal 5.9's extra 60 Hz Vulkan CPU wait and preserves your VSync setting. The measurement modes keep their own timing settings.

Drag the green **Puffin Bay** title bar to move the WSLg game window. Its controls minimize, maximize, restore and close the game. **F11** hides the bar in fullscreen and brings it back in windowed mode. The game reads the pointer position from the Linux viewport so clicks work even when WSL exposes no physical mouse device.

Run `.\scripts/launch/windows/UnrealWayland.cmd --test-window` from Windows to check the full input path through WSLg. This test opens an isolated game profile and moves the Windows pointer. Leave the game in front and the mouse still until it finishes. It clicks the app grid, checks the rendered launcher, drags the game window and exercises all title bar controls before closing its test window.

Keep the game in focus for `--test-wayland`. The test launches Mousepad and Galculator, types and clicks, resizes the windows, exercises title bars and the dock, moves a live window into the headset and resumes the unsaved editor. It uses temporary client profiles and checks the captured images for blank frames. Logs and PNGs go to the per-run directory printed by the launcher.

To test the Linux library alone after setup, run `python3 ~/.cache/puffin/unreal/source/tests/linux/test_unreal.py` in the distribution. It checks two private app sockets, input, full and partial frames, resize, suspension, resume and teardown with temporary user data.

### Windows renderer with Linux apps

Run `.\scripts/launch/windows/Unreal.cmd -SetupWayland` followed by `.\scripts/launch/windows/Unreal.cmd` from Windows. This renderer prefers the most recent verified Windows Development package, loads its own cooked assets and exchanges changed BGRA rectangles with the WSL backend over a private stdin/stdout connection. It receives full buffers on resize or rebind. There is no TCP listener or Windows window capture for Linux apps. Use `-WindowsApps` to select Windows capture explicitly. The renderers use separate island profiles.

## Choose your Windows island before first play

The Windows renderer saves its island in `%APPDATA%\GameOS\Puffin Bay Unreal`. Verification and benchmarks create a separate profile under the game's `Saved/QA` directory.

To start from your existing Windows island, close both games and run the following **before starting the Unreal version for the first time**.

```powershell
.\scripts/launch/windows/Unreal.cmd -CopyIsland
```

The [copy tool](../experiments/unreal/Tools/CopyIsland.ps1) reads the closed Godot profile under `%APPDATA%\GameOS\Puffin Bay`. It copies the island index, previous revision, managed objects and versions, patterns, journal, and selected gameplay and audio settings, including the watch band, headset, tutorial hints and radio positions. It refuses an existing destination, a locked source or links inside copied folders. The original and the copy then evolve independently. The copy includes private managed files. Browser data, accounts, device connections, project folders, conversations, and files outside the managed store stay behind. Reconnect work corners as needed. The original backup and restore commands target the Godot profile.

## Build from a checkout

Use Windows x64 with the [Windows development prerequisites](../README.md), Visual Studio 2022 C++ tools, Windows SDK and Unreal Engine 5.9. Set `UE_5_9_ROOT` when Unreal is outside its usual Epic Games or registered installation directories. Run from the repository root.

```powershell
.\scripts/launch/windows/Setup.cmd
.\scripts/launch/windows/Unreal.cmd -Build -Package -Verify -MediaTest
```

Setup prepares the Godot tools, game assets and local video runtime. The Unreal build bundles [Workbench](../experiments/workbench/README.md), compiles the shared [Rust services](../platform/bridge/src/unreal.rs) without the Godot feature, [exports the original art](../experiments/unreal/Tools/Bake.gd) using headless Godot, compiles Unreal C++, generates materials, cooks content, and verifies the packaged game. The package runs independently of Godot and the Unreal editor. WebView2 and the libmpv runtime from Setup are needed for the corresponding apps.

The interface uses the [Godot app illustrations](../game/assets/badges) and the [line icons](../game/ui/ink.gd). The exporter packs them and the record covers into a shared texture. The two [Nunito faces](../experiments/unreal/Content/Interface) are static weights 700 and 900 from the [original variable font](../game/assets/art/fonts/Nunito.ttf), distributed with its [license](../experiments/unreal/Content/Interface/Nunito-OFL.txt).

The launcher prints the location of `Package\Windows\PuffinBay.exe` under `experiments\unreal\Saved\Runs`. Keep the Windows directory together. Builds, generated content, profiles and captures are local. A new checkout needs its own build.

| Command | Purpose |
| --- | --- |
| `.\scripts/launch/windows/Unreal.cmd` | Play a verified package or prepare and run the editor game target |
| `.\scripts/launch/windows/Unreal.cmd -BuildOnly` | Refresh the bridge, content and editor module before opening [PuffinBay.uproject](../experiments/unreal/PuffinBay.uproject) |
| `.\scripts/launch/windows/Unreal.cmd -EditorGame` | Play the editor game target directly |
| `.\scripts/launch/windows/Unreal.cmd -Verify -MediaTest` | Run offline integration checks on the editor game target and decode a bundled movie |
| `.\scripts/launch/windows/Unreal.cmd -Build -Offline -Package -Verify -MediaTest` | Rebuild and retest from previously cached dependencies |
| `.\scripts/launch/windows/Unreal.cmd -ResetWindows` | Reset the play window layout |
| `.\scripts/launch/windows/Unreal.cmd -DX11` | Select the Direct3D 11 fallback |
| `.\scripts/launch/windows/Unreal.cmd -SystemScheduling` | Leave the CPU choice entirely to Windows for this launch |

On a Ryzen 9 9950X3D with all 32 logical processors available, the launcher starts the packaged game on one hardware thread per core on the first eight physical cores. This reduced time spent waiting between the game, rendering and graphics driver threads on the test machine. The option affects this process tree only. Other CPU models keep Windows defaults. Launch through `scripts/launch/windows/Unreal.cmd` to use the measured settings.

## Controls

| Action | Controls |
| --- | --- |
| Walk, run, click to move | WASD or arrows, Shift, left click on land |
| Orbit, zoom, reset | Right drag, wheel, middle click |
| Use, inspect, hold, place | E, F, 1–6, X |
| Phone, pockets, building, travel | Tab, I, B, T |
| Work corners, browser, Workbench, Pip | M, Ctrl+L, Ctrl+K, Ctrl+J |
| Import, system watch, help | Ctrl+O, H, F1 |
| All apps, T3 Code, VR headset | F8, Ctrl+T, V |
| Switch work corner, resume its last app, desk keys | Ctrl+1–6, Ctrl+Shift+1–6, Alt+0 |
| Camera | C, left drag to pan, G for guides, Space for a snapshot |
| Frame rate, fullscreen, back | F9, F11, Esc |

## Open apps and arrange windows

Press **F8** on the island or use the grid button beside the camera. Type to filter the app library. **Open or resume** returns to an app on this computer. **New window** asks for a separate instance. The **Windows** tab reconnects running windows from the private Linux session. In `-WindowsApps` mode it lists Windows applications, and the launcher discovers traditional programs through argument-free Start Menu shortcuts.

**Tab** opens the phone. It offers Linux app shortcuts when using Wayland. Use the computer at a desk to open its own menu, assign a work corner or change its startup app. Inspect the computer with **F** to change a saved startup choice.

Drag a title bar to move a floating window or swap tiles. Drag between tiles to adjust a split. Double-click a title to maximize or restore. In the dock, select a window to bring it forward or click its active icon to minimize it. On Wayland, **×** asks the client to close, so an app with unsaved changes can open its confirmation dialog. In Windows capture mode it disconnects the window and leaves the application running. The game must have foreground focus to forward input.

| While working at a desktop | Shortcut |
| --- | --- |
| Open the app library or choose a running window | Ctrl+Left Alt+A or F8 |
| Cycle Dwindle, Floating and Tiled layouts | Ctrl+Left Alt+L |
| Flip a split, float one pane, minimize | Ctrl+Left Alt+J, T or M |
| Select a neighbor, swap places | Ctrl+Left Alt+arrow, add Shift to swap |
| Adjust a split | Ctrl+Left Alt+minus or equals, add Shift for height |
| Switch workspace, move the active pane | Ctrl+Left Alt+1–0, add Shift to move |
| Cycle panes | Ctrl+Left Alt+[ or ] |
| Fullscreen, quiet mode, shortcuts | Ctrl+Left Alt+F, P or / |
| Close a Linux window or detach a Windows window | Ctrl+Left Alt+W |
| Dismiss an overlay, leave fullscreen or return to the island | Esc |

The desktop remembers layout preferences per computer. Live connections last for the session. Wear the headset with **V** to place screens around the island. **H** opens the watch, which can also be worn for a live view of system activity.

## What has been exercised

The [island checks](../experiments/unreal/Source/PuffinBay/BayChecks.cpp) run in the Unreal renderer with fresh saves. They check catalogue models, shoreline, collision, invalid placements, pockets, storage, archive, undo, redo, room travel, save revisions, camera, audio decoding, quick slots, lamps and the menu sequence. Builder checks cover furnished houses, sets, layouts, wall pieces and tile strokes. Studio checks cover patterns, clothing and PNG exports.

[Workspace checks](../experiments/unreal/Source/PuffinBay/BayWorkspaceChecks.cpp) exercise managed files, spreadsheet changes, version recovery, browser state, simulated Pip questions, OBJ previews and miniatures, storage routing, the file tray, ZIP round trips and photo printing. The offline tests include synthetic panes. The [Wayland test](../experiments/unreal/Source/PuffinBay/BayWaylandTest.cpp) sends controller events into the live Unreal launcher, clicks real Linux applications, checks rendered text in a screenshot, exercises the title bar and dock, and returns to an unsaved document from the headset. It uses temporary client profiles. The offscreen run uses Unreal benchmark mode for viewport focus and does not move the host pointer. Run these checks against the Windows Development package after building it.

```powershell
$stamp = Get-Content .\experiments\unreal\Saved\VerifiedWindows.txt -First 1
$game = ".\experiments\unreal\Saved\Runs\$stamp\Package\Windows\PuffinBay.exe"
.\scripts/launch/windows/Unreal.cmd -TestWayland -PackagedGame $game
.\experiments\unreal\Tools\TestWindowHandle.ps1 -PackagedGame $game
```

The HWND check uses an unissued selection token to exercise the real Windows ownership guard without enumerating personal windows. A separate opt-in Windows test starts two isolated processes and checks capture, resizing, input isolation and restoration on disconnect.

```powershell
cargo test --manifest-path platform/bridge/Cargo.toml --lib --no-default-features --locked two_window_launch -- --ignored
```

Media verification checks a silent movie frame, GPU upload, pause and release. To review the rendered menus, pass `-BayGallery` alongside `-BayVerify` and `-BayCapture="<absolute path to a PNG>"` to the Development executable. Use `-BayPanel=Windows` to render a three-pane desktop with sample images at the end. The test writes one PNG per menu beside the requested capture and checks that the main buttons receive clicks at their centers.

The island MCP interface remains in the original game. Some browser and editor layouts, picture-in-picture, Pip and board controls, table selections, playlist editing and decorative animation still differ. WebView2, Windows file drag-out and Windows credential-store integration are platform-specific. Linux apps use their own dialogs. The test suite does not cover every installed app, logged-in accounts, external agents, audio output or hardware control.

## Performance

### Native WSL2

Run these separately after packaging. Keep the game in the foreground. The walk measures a 6.95-second route at 1600 × 960, High quality, full resolution and 4× MSAA. The desktop test requires `gtk3-demo` and measures five seconds of maximized Fishbowl animation after the window tests. It counts new Wayland buffers received by the game thread. Both tests disable sound and VSync. Normal play honors the saved VSync setting.

```powershell
.\scripts/launch/windows/UnrealWayland.cmd --measure
.\scripts/launch/windows/UnrealWayland.cmd --measure-wayland
```

On Dozen the first frame submits the island's draw states even for objects outside the camera view. This prepares materials that would otherwise compile on the first camera turn. The game restores frustum culling immediately after that frame. A single Vulkan RHI thread submits work to the WSL graphics queue. Unreal keeps its intermediate backbuffer for screenshots.

The following results are medians of three completed runs per engine on 17 December 2026 with WSLg, a GeForce RTX 5090 and a 160 Hz display. Both games ran from ext4. The walk covered 17.77–17.78 metres. Two extra Unreal desktop tests were interrupted during focus and visibility checks and produced no timing results.

| Measurement | Godot 4.8 | Unreal 5.9 |
| --- | ---: | ---: |
| Island walk, frames/s | 199.80 | 230.24 |
| Median frame time, ms | 4.918 | 4.298 |
| 95th percentile frame time, ms | 5.984 | 5.154 |
| 99th percentile frame time, ms | 6.456 | 5.701 |
| Desktop with Fishbowl, game frames/s | 112.92 | 168.59 |
| Live app updates/s | 112.72 | 147.99 |
| 95th percentile app update interval, ms | 9.669 | 10.606 |

The single longest walk frame across all runs was 11.522 ms in Godot and 14.481 ms in Unreal. Unreal received more app updates per second, with a slightly longer tail between updates. The dock left 1580 × 842 pixels for the Godot client and 1580 × 838 for Unreal. These counters measure game rendering and buffer delivery. Visible refresh is limited by WSLg and the display. The engines differ in shading and how they time the end of the walk.

### Windows comparison

Use the full Development package for measurements. With a verified package and the Godot build from Setup, run the following commands from PowerShell.

```powershell
$run = Get-Content .\experiments\unreal\Saved\VerifiedWindows.txt -TotalCount 1
$game = ".\experiments\unreal\Saved\Runs\$run\Package\Windows\PuffinBay.exe"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\experiments\unreal\Tools\Compare.ps1 -Rounds 3 -PackagedGame $game -RequireParity
```

The [comparison](../experiments/unreal/Tools/Compare.ps1) alternates the Godot Windows release and Unreal Development build. It checks the GPU, actual client size, walk distance and diagnostic results. Each measured walk lasts about 6.95 seconds and covers roughly 17.8 metres, including running and camera turns. Unreal waits for warm-up and drains the GPU at both ends. The results directory under `experiments\unreal\Saved\Comparisons` contains every run, the medians, captures and log paths.

To check migration, [TestCopyIsland.ps1](../experiments/unreal/Tools/TestCopyIsland.ps1) exercises the lock and no-overwrite rules. [TestPlay.ps1](../experiments/unreal/Tools/TestPlay.ps1) reuses a Godot diagnostic save from a completed comparison, copies its managed island into an isolated AppData directory, then opens and closes the packaged Unreal game twice with normal gameplay enabled.

```powershell
$comparison = Get-ChildItem .\experiments\unreal\Saved\Comparisons -Directory | Sort-Object Name | Select-Object -Last 1
$log = Join-Path $comparison.FullName '1600x960-clear-1.log'
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\experiments\unreal\Tools\TestCopyIsland.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\experiments\unreal\Tools\TestPlay.ps1 -GodotLog $log -PackagedGame $game
```

The pass condition uses the median of three runs for each metric in each scenario. Unreal must meet or exceed Godot's average FPS and match or reduce median, 95th and 99th percentile frame times. Comparing these frame times helps catch intermittent slow frames.

### Windows results on 17 December 2026

The packaged build passed all four scenarios on a Ryzen 9 9950X3D and GeForce RTX 5090. The original Windows client constrained a requested 3840 × 1600 window to 3840 × 1581. Unreal used the same measured size. In the frame time columns the first value is Godot and the second is Unreal. Smaller times are better.

| Pixels | Weather and MSAA | Godot FPS | Unreal FPS | Median ms | 95th ms | 99th ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 1600 × 960 | Clear day, 4× | 727.6 | 960.05 | 1.295 / 1.025 | 1.862 / 1.312 | 2.094 / 1.462 |
| 1600 × 960 | Sunset rain, 8× | 697.3 | 900.32 | 1.372 / 1.079 | 1.865 / 1.425 | 2.108 / 1.644 |
| 3840 × 1581 | Clear day, 4× | 408.7 | 710.54 | 2.436 / 1.396 | 2.767 / 1.781 | 3.123 / 1.956 |
| 3840 × 1581 | Sunset rain, 8× | 339.4 | 453.69 | 2.943 / 2.176 | 3.274 / 2.868 | 3.398 / 3.136 |

Across the twelve matched runs per engine, the longest frame was 11.315 ms in Unreal and 5.119 ms in Godot. In the first ultrawide rain run, the 99th percentile was 3.535 ms in Unreal and 3.409 ms in Godot. The other eleven pairs favored Unreal at that percentile. All paired routes differed by at most 0.02 metres. A separate attempt was rejected because the Godot route was shorter than the Unreal route. The table uses a complete new set of runs with the same checks.

The native renderer uses cached mesh draw commands, grouped HUD draws, forward shading and full resolution. Rendering the small passes serially reduces task scheduling overhead. Visibility results are buffered for two frames. With queries disabled, the CPU could run far ahead of the GPU during offscreen ultrawide rain tests, including a 106 ms stall that shortened one walk enough for the comparison to reject it.

The engines differ in shading, shadow coverage and post-processing. Godot runs in a hidden window and Unreal renders offscreen. Both have sound and vertical sync disabled for the walk. The results apply to this route and hardware. They do not measure desktop capture, open workspaces, input latency, editor speed or end-to-end monitor presentation.
