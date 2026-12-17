# Puffin Bay in Unreal Engine 5.9

The [Windows launcher](../Unreal.cmd) runs the Win64 Unreal renderer with Linux apps on the private Wayland compositor in the PuffinBay WSL2 distribution. It prefers the most recent verified Development package. Use `-WindowsApps` to select Windows capture explicitly. The [native Linux launcher](../UnrealWayland.cmd) requires a separate Linux Unreal Engine installation. The [original game](../Play.cmd) remains available.

## Run with Wayland

The Unreal clients use the same [wlroots compositor](../linux/compositor/README.md), [app registry](../linux/bridge/src/desktop/registry.rs) and [session profiles](../linux/bridge/src/session.rs) as the Linux Godot game. Each launched app gets a private display. The game receives the app's submitted buffers, dispatches input to its Wayland seat and handles new top-level windows. Save documents before quitting. Exiting the game disconnects the session.

Prepare the PuffinBay distribution using the [Linux prerequisites](Linux.md#build-on-linux), including the installed apps, a populated Cargo cache, wlroots 0.17, rsync and the Linux Godot executable for asset import. The configured account is `puffin`. From Windows, these commands prepare and launch the Windows renderer with a Linux desktop.

```powershell
.\Unreal.cmd -SetupWayland
.\Unreal.cmd
```

The setup tool sends a tar stream of tracked game sources and assets into `~/.cache/puffin/unreal/source` on ext4. It preserves the existing Linux checkout, saves and local Linux build directories. The Windows renderer loads its own cooked Windows assets. Its private stdin/stdout connection to WSL sends changed BGRA rectangles and full buffers after a resize or rebind. There is no TCP listener or Windows window capture for Linux apps. The two renderers use separate island profiles.

The native Linux renderer is experimental. The WSL compositor and Linux shared library have been tested with live clients. The end-to-end Unreal tests so far used the Windows renderer.

Extract Epic's `Linux_Unreal_Engine_5.9.0.zip` into `~/.local/opt/UnrealEngine-5.9.0` in WSL, or set `UE_5_9_ROOT` in the Linux shell. Fab and Bridge are optional. The directory must contain `Engine/Binaries/Linux/UnrealEditor`. The following commands import assets with Linux Godot, build the Rust shared library, compile the Unreal module inside WSL and run the game. The Linux renderer receives buffers directly from wlroots in the same process.

```powershell
.\UnrealWayland.cmd --setup
.\UnrealWayland.cmd --build
.\UnrealWayland.cmd --verify
.\UnrealWayland.cmd --test-wayland
.\UnrealWayland.cmd
```

Run `--setup` and `--build` again after changing tracked sources. Use `--package` to cook a Linux Development package. The launcher uses the latest local package when it is newer than the editor module. To force the editor game, use `--editor`. The [Linux script](../unreal/RunLinux.sh) selects Vulkan SM5 and the project's private Dozen driver when available on WSLg. Dozen supports 1× and 4× MSAA here, so Light and Balanced use 1×, and High and Ultra use 4×. Linux saves live under `$XDG_DATA_HOME/puffin-bay/island-unreal` or `~/.local/share/puffin-bay/island-unreal` by default.

To test the Linux library alone after setup, run `python3 ~/.cache/puffin/unreal/source/linux/bridge/test_unreal.py` in the distribution. It checks two private app sockets, input, full and partial frames, resize, suspension, resume and teardown with temporary user data.

## Choose your island before first play

The Windows renderer saves its island in `%APPDATA%\GameOS\Puffin Bay Unreal`. Verification and benchmarks create a separate profile under the game's `Saved/QA` directory.

To start from your existing Windows island, close both games and run the following **before starting the Unreal version for the first time**.

```powershell
.\Unreal.cmd -CopyIsland
```

The [copy tool](../unreal/Tools/CopyIsland.ps1) reads the closed Godot profile under `%APPDATA%\GameOS\Puffin Bay`. It copies the island index, previous revision, managed objects and versions, patterns, journal, and selected gameplay and audio settings, including the watch band, headset, tutorial hints and radio positions. It refuses an existing destination, a locked source or links inside copied folders. The original and the copy then evolve independently. The copy includes private managed files. Browser data, accounts, device connections, project folders, conversations, and files outside the managed store stay behind. Reconnect work corners as needed. The original backup and restore commands target the Godot profile.

## Build from a checkout

Use Windows x64 with the [Windows development prerequisites](../README.md), Visual Studio 2022 C++ tools, Windows SDK and Unreal Engine 5.9. Set `UE_5_9_ROOT` when Unreal is outside its usual Epic Games or registered installation directories. Run from the repository root.

```powershell
.\Setup.cmd
.\Unreal.cmd -Build -Package -Verify -MediaTest
```

Setup prepares the Godot tools, game assets, Workbench and local video runtime. The Unreal build compiles the shared [Rust services](../bridge/src/unreal.rs) without the Godot feature, [exports the original art](../unreal/Tools/Bake.gd) using headless Godot, compiles Unreal C++, generates materials, cooks content, and verifies the packaged game. The package runs independently of Godot and the Unreal editor. WebView2 and the libmpv runtime from Setup are needed for the corresponding apps.

The interface uses the [Godot app illustrations](../island/badges) and the [line icons](../island/ui/ink.gd). The exporter packs them and the record covers into a shared texture. The two [Nunito faces](../unreal/Content/Interface) are static weights 700 and 900 from the [original variable font](../island/art/fonts/Nunito.ttf), distributed with its [license](../unreal/Content/Interface/Nunito-OFL.txt).

The launcher prints the location of `Package\Windows\PuffinBay.exe` under `unreal\Saved\Runs`. Keep the Windows directory together. Builds, generated content, profiles and captures are local. A new checkout needs its own build.

| Command | Purpose |
| --- | --- |
| `.\Unreal.cmd` | Play a verified package or prepare and run the editor game target |
| `.\Unreal.cmd -BuildOnly` | Refresh the bridge, content and editor module before opening [PuffinBay.uproject](../unreal/PuffinBay.uproject) |
| `.\Unreal.cmd -EditorGame` | Play the editor game target directly |
| `.\Unreal.cmd -Verify -MediaTest` | Run offline integration checks on the editor game target and decode a bundled movie |
| `.\Unreal.cmd -Build -Offline -Package -Verify -MediaTest` | Rebuild and retest from previously cached dependencies |
| `.\Unreal.cmd -ResetWindows` | Reset the play window layout |
| `.\Unreal.cmd -DX11` | Select the Direct3D 11 fallback |
| `.\Unreal.cmd -SystemScheduling` | Leave the CPU choice entirely to Windows for this launch |

On a Ryzen 9 9950X3D with all 32 logical processors available, the launcher starts the packaged game on one hardware thread per core on the first eight physical cores. This reduced time spent waiting between the game, rendering and graphics driver threads on the test machine. The option affects this process tree only. Other CPU models keep Windows defaults. Launch through `Unreal.cmd` to use the measured settings.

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

The [island checks](../unreal/Source/PuffinBay/BayChecks.cpp) run in the Unreal renderer with fresh saves. They check catalogue models, shoreline, collision, invalid placements, pockets, storage, archive, undo, redo, room travel, save revisions, camera, audio decoding, quick slots, lamps and the menu sequence. Builder checks cover furnished houses, sets, layouts, wall pieces and tile strokes. Studio checks cover patterns, clothing and PNG exports.

[Workspace checks](../unreal/Source/PuffinBay/BayWorkspaceChecks.cpp) exercise managed files, spreadsheet changes, version recovery, browser state, simulated Pip questions, OBJ previews and miniatures, storage routing, the file tray, ZIP round trips and photo printing. The offline tests include synthetic panes. The [Wayland test](../unreal/Source/PuffinBay/BayWaylandTest.cpp) sends controller events into the live Unreal launcher, clicks real Linux applications, checks rendered text in a screenshot, exercises the title bar and dock, and returns to an unsaved document from the headset. It uses temporary client profiles. The offscreen run uses Unreal benchmark mode for viewport focus and does not move the host pointer. Run these checks against the Windows Development package after building it.

```powershell
$stamp = Get-Content .\unreal\Saved\VerifiedWindows.txt -First 1
$game = ".\unreal\Saved\Runs\$stamp\Package\Windows\PuffinBay.exe"
.\Unreal.cmd -TestWayland -PackagedGame $game
.\unreal\Tools\TestWindowHandle.ps1 -PackagedGame $game
```

The HWND check uses an unissued selection token to exercise the real Windows ownership guard without enumerating personal windows. A separate opt-in Windows test starts two isolated processes and checks capture, resizing, input isolation and restoration on disconnect.

```powershell
cargo test --manifest-path bridge/Cargo.toml --lib --no-default-features --locked two_window_launch -- --ignored
```

Media verification checks a silent movie frame, GPU upload, pause and release. To review the rendered menus, pass `-BayGallery` alongside `-BayVerify` and `-BayCapture="<absolute path to a PNG>"` to the Development executable. Use `-BayPanel=Windows` to render a three-pane desktop with sample images at the end. The test writes one PNG per menu beside the requested capture and checks that the main buttons receive clicks at their centers.

The island MCP interface remains in the original game. Some browser and editor layouts, picture-in-picture, Pip and board controls, table selections, playlist editing and decorative animation still differ. WebView2, Windows file drag-out and Windows credential-store integration are platform-specific. Linux apps use their own dialogs. The test suite does not cover every installed app, logged-in accounts, external agents, audio output or hardware control.

## Performance

Use the full Development package for measurements. With a verified package and the Godot build from Setup, run the following commands from PowerShell.

```powershell
$run = Get-Content .\unreal\Saved\VerifiedWindows.txt -TotalCount 1
$game = ".\unreal\Saved\Runs\$run\Package\Windows\PuffinBay.exe"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\unreal\Tools\Compare.ps1 -Rounds 3 -PackagedGame $game -RequireParity
```

The [comparison](../unreal/Tools/Compare.ps1) alternates the Godot Windows release and Unreal Development build. It checks the GPU, actual client size, walk distance and diagnostic results. Each measured walk lasts about 6.95 seconds and covers roughly 17.8 metres, including running and camera turns. Unreal waits for warm-up and drains the GPU at both ends. The results directory under `unreal\Saved\Comparisons` contains every run, the medians, captures and log paths.

To check migration, [TestCopyIsland.ps1](../unreal/Tools/TestCopyIsland.ps1) exercises the lock and no-overwrite rules. [TestPlay.ps1](../unreal/Tools/TestPlay.ps1) reuses a Godot diagnostic save from a completed comparison, copies its managed island into an isolated AppData directory, then opens and closes the packaged Unreal game twice with normal gameplay enabled.

```powershell
$comparison = Get-ChildItem .\unreal\Saved\Comparisons -Directory | Sort-Object Name | Select-Object -Last 1
$log = Join-Path $comparison.FullName '1600x960-clear-1.log'
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\unreal\Tools\TestCopyIsland.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\unreal\Tools\TestPlay.ps1 -GodotLog $log -PackagedGame $game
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
