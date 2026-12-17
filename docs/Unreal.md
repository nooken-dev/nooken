# Puffin Bay in Unreal Engine 5.9

The [Windows launcher](../Unreal.cmd) starts the Unreal version. It uses the most recent verified Development package on this machine when available. The [original game](../Play.cmd) remains available.

## Choose your island before first play

A normal launch creates a fresh island in `%APPDATA%\GameOS\Puffin Bay Unreal`. Verification and benchmarks always create a separate temporary profile under the game's `Saved\QA` directory.

To start from your existing Windows island, close both games and run the following **before starting the Unreal version for the first time**.

```powershell
.\Unreal.cmd -CopyIsland
```

The [copy tool](../unreal/Tools/CopyIsland.ps1) reads the closed Godot profile under `%APPDATA%\GameOS\Puffin Bay`. It copies the island index, previous revision, managed objects and versions, patterns, journal, and selected gameplay and audio settings. It refuses an existing destination, a locked source or links inside copied folders. The original and the copy then evolve independently. The copy includes private managed files. Browser data, accounts, device connections, project folders, conversations, and files outside the managed store stay behind. Reconnect work corners as needed. The original backup and restore commands target the Godot profile.

## Build from a checkout

Use Windows x64 with the [Windows development prerequisites](../README.md), Visual Studio 2022 C++ tools, Windows SDK and Unreal Engine 5.9. Set `UE_5_9_ROOT` when Unreal is outside its usual Epic Games or registered installation directories. Run from the repository root.

```powershell
.\Setup.cmd
.\Unreal.cmd -Build -Package -Verify -MediaTest
```

Setup prepares the Godot tools, game assets, Workbench and local video runtime. The Unreal build compiles the shared [Rust services](../bridge/src/unreal.rs) without the Godot feature, [exports the original art](../unreal/Tools/Bake.gd) using headless Godot, compiles Unreal C++, generates materials, cooks content, and verifies the packaged game. The package runs independently of Godot and the Unreal editor. WebView2 and the libmpv runtime from Setup are needed for the corresponding apps.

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
| Connect Windows apps, wear headset | F8, V |
| Camera | C, left drag to pan, G for guides, Space for a snapshot |
| Frame rate, fullscreen, back | F9, F11, Esc |

Desktop input goes to real applications. Bind only windows you want to control. Screen placement and bindings last for the current session.

## What has been exercised

The [island checks](../unreal/Source/PuffinBay/BayChecks.cpp) run in the Unreal renderer with fresh saves. They check catalogue models, shoreline, collision, invalid placements, pockets, storage, archive, undo, redo, room travel, save revisions, camera, audio decoding, quick slots, lamps and the menu sequence. Builder checks cover furnished houses, sets, layouts, wall pieces and tile strokes. Studio checks cover patterns, clothing and PNG exports.

[Workspace checks](../unreal/Source/PuffinBay/BayWorkspaceChecks.cpp) exercise managed files, spreadsheet changes, version recovery, offline tabs, simulated Pip questions, OBJ previews and miniatures, storage routing, the file tray, ZIP round trips and photo printing. Screen tests use synthetic images. Media verification checks a silent movie frame, GPU upload, pause and release.

This is a Windows port. The Linux Wayland desktop and the island MCP tool interface remain in the original game. The two versions differ in some advanced browser and editor layouts, picture-in-picture, Pip and board controls, table selections, playlist editing and decorative animation. Windows capture currently moves frames through CPU memory. Live app input, logged-in browsing, external agent sessions, audio output, hardware control and the full set of desktop workflows have not been verified here. Automated checks do not contact personal accounts or control real devices.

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
| 1600 × 960 | Clear day, 4× | 764.7 | 949.4 | 1.239 / 1.033 | 1.791 / 1.277 | 2.009 / 1.394 |
| 1600 × 960 | Sunset rain, 8× | 708.3 | 897.7 | 1.367 / 1.087 | 1.781 / 1.365 | 1.969 / 1.561 |
| 3840 × 1581 | Clear day, 4× | 409.9 | 708.5 | 2.442 / 1.400 | 2.754 / 1.728 | 2.949 / 1.946 |
| 3840 × 1581 | Sunset rain, 8× | 341.7 | 459.8 | 2.937 / 2.145 | 3.285 / 2.726 | 3.508 / 3.055 |

Across the twelve final runs per engine, the single longest frame was 9.33 ms in Unreal and 12.23 ms in Godot. Individual peaks varied. In clear ultrawide runs Unreal peaked at 5.90 ms and Godot at 5.38 ms. All paired routes differed by at most 0.02 metres.

The native renderer uses cached mesh draw commands, grouped HUD draws, forward shading and full resolution. Rendering the small passes serially reduces task scheduling overhead. Visibility results are buffered for two frames. With queries disabled, the CPU could run far ahead of the GPU during offscreen ultrawide rain tests, including a 106 ms stall that shortened one walk enough for the comparison to reject it.

The engines differ in shading, shadow coverage and post-processing. Godot runs in a hidden window and Unreal renders offscreen. Both have sound and vertical sync disabled for the walk. The results apply to this route and hardware. They do not measure desktop capture, open workspaces, input latency, editor speed or end-to-end monitor presentation.
