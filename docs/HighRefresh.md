# Optional Windows presenter experiment

For a Linux desktop, start with [the Linux player](LinuxPerformance.md). It runs the island and applications together, including during WSLg development.

This optional comparison path presents Puffin Bay directly on the Windows display while the island save, file services, agents, Wayland compositor and applications run in Linux. This is a development option for WSL2. On a Linux desktop, use [the native Wayland player](Linux.md).

## Play on the configured PC

Open `scripts/launch/windows/HighRefresh.cmd` to play with agent tools off. To enable the local MCP tools, run this from PowerShell.

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS --exec /bin/bash scripts/launch/linux.sh --high-refresh
```

Set `game.session.agent_tools_enabled` to `false` in [game.toml](../game/game.toml) to keep the local agent tools off. See [MCP permissions and setup](../platform/linux/mcp/README.md). The existing `scripts/launch/windows/Wayland.cmd` and `bash scripts/launch/linux.sh` still run the Linux executable through the parent Wayland display. Save your work and quit one player before starting the other. Both use the same Linux island and enforce its exclusive lock. They do not open the original Windows save.

- Press **F8** to open a Linux app. Click it to focus. Use **Esc** to walk away, **Ctrl + T** for T3 Code, **Ctrl + L** for Firefox and **Ctrl + F8** to switch.
- Press **V** on the island or click the headset button to show or hide virtual screens. **VR** in a window title puts on the headset. **Esc** leaves the headset as it was. Apps and their dock still work with it off.
- Use **+** to add another window and **−** to minimize. Click the layout icon beside the island button to arrange windows. Click the desk name to switch workspaces. See the [window controls](Linux.md#working-with-windows).
- Press **F9** for game FPS and individual app updates. A static window can show zero updates while the island is moving smoothly.
- The host view starts with VSync enabled. Its toggle is independent of the WSLg setting. Both players share graphics quality and island data. Keep VSync on for a paced comparison with the physical display.
- Save documents before quitting. Quitting disconnects the private Wayland clients. A detached screen remains available in the app picker for this session.

## How it works

The Windows Godot 4.8 process runs the same scene, shaders, GDScript, input and D3D12 Forward+ renderer used to draw the island. A small [Rust extension](../platform/linux/presenter/src/lib.rs) starts a private `wsl.exe` child. Inside the distribution, [headless Linux Godot](../game/desktop/linux_backend.gd) owns the same Rust IslandBridge, save lock, jobs, media and wlroots displays used by the native Linux player. Godot serializes typed calls over private pipes with object deserialization disabled. The bridge checks permitted methods and requires configuration before accepting work. No network listener, remote desktop, Windows app capture, additional VM or GPU assignment is required.

The island itself never crosses a display pipe. Only changed Wayland app buffers make the trip. Each screen requests one outstanding frame at a time. A dedicated writer sends packed RGBA pixels over a separate channel from control replies. A background reader publishes the latest surface. A binding generation rejects old pixels if a monitor changes apps. Game frames can reuse a texture while a newer one is still arriving. A full queue coalesces updates by screen. The Windows extension joins its workers before unloading.

This is a CPU copy path. Pixman composites into Linux shared memory. The service copies each new surface into an owned buffer, WSL moves those bytes through the private pipe, and Godot uploads the received pixels to the GPU. The client maintains its native resolution. A single changing 1920 × 1080 RGBA surface needs about 475 MiB/s at 60 updates per second. Large, continuously moving surfaces can reach the pipe limit before the GPU is busy. Other calls, including file operations, movement queries and the separate media player, can still wait on Linux. Clocked application callbacks and game draws do not have a one-to-one relationship.

F9's CPU field covers the Linux service in this mode. NVIDIA GPU and VRAM counters are device-wide. The transfer field covers CPU work copying and submitting the texture, excluding transport time. The overlay leaves client latency blank when the client supplies no timestamp.

## Build and runtime files

Follow [the Linux prerequisites](Linux.md#build-on-linux) first. Add a cross-compiler in WSL.

```sh
sudo apt install gcc-mingw-w64-x86-64-posix
rustup target add x86_64-pc-windows-gnu
bash scripts/launch/linux.sh --high-refresh --prepare
```

The launcher expects Windows Godot 4.8 at `%LOCALAPPDATA%\GameOSTools\Godot_v4.8-stable_win64_console.exe`. Set `PUFFIN_HOST_GODOT` to its `/mnt/c/...` path for other installations. Set `GODOT` separately for the Linux executable. WSL interop must be enabled.

All source, Cargo targets, imports and packing stay on the Linux filesystem. The presenter has its own disposable cache at `~/.cache/puffin-fast/puffin`. Godot generates a local developer pack with the current distribution's DLL path. The launcher stages one temporary copy of that pack on Windows to avoid thousands of slow cross-filesystem reads and unlinks it on exit. Set `PUFFIN_STAGE_PACK=0` to read it directly from Linux. Saves and app profiles are outside the pack. Launch logs stay in the per-session directory printed by the launcher. The renderer has a separate Godot cache from the original Windows player.

## Earlier measurements with WSLg at 60 Hz

Windows 11 Pro, RTX 5090, Godot 4.8, Ubuntu 24.04 under WSL2. The active Windows display signal was 3840 × 1600 at 160 Hz. WSLg advertised 60 Hz. The [walking test](../tests/game/high_refresh.gd) walks the same lane using input events before and after opening Calculator, GTK Fishbowl and Mousepad on three visible screens. It checks that the character moves and Fishbowl updates. See the [recorded samples](evidence/desktop/high-refresh.json).

| Player and scene | Resolution | Quality | Game FPS | p95 frame | p99 frame |
| --- | --- | --- | ---: | ---: | ---: |
| WSLg Vulkan, VSync, three apps | 1600 × 960 | High, 4× | 60.53 | 18.67 ms | 23.47 ms |
| WSLg Vulkan, mailbox, three apps | 1600 × 960 | High, 4× | 79.75 | 13.29 ms | 14.32 ms |
| Host D3D12, VSync, three apps at 60 Hz | 1600 × 960 | High, 4× | 159.99 | 6.39 ms | 6.43 ms |
| Host D3D12, VSync, three apps at 160 Hz | 1600 × 960 | High, 4× | 160.00 | 6.40 ms | 6.43 ms |
| Host D3D12, VSync, three apps at 160 Hz | 1600 × 960 | Ultra, 8× | 160.00 | 6.40 ms | 6.46 ms |
| Host D3D12, VSync, island | 3840 × 1600 | Ultra, 8× | 159.99 | 6.39 ms | 6.44 ms |
| Host D3D12, VSync, three apps | 3840 × 1600 | Ultra, 8× | 159.99 | 6.38 ms | 6.43 ms |

The app rates in the table are requested Wayland callback rates. The 1600 × 960 walks each lasted six seconds. The 3840 × 1600 walks each lasted 30 seconds. With three apps at 3840 × 1600, 4,799 of 4,800 measured intervals were under 10 ms. The worst took 17.10 ms. The 640 × 480 animated app delivered 132.18 updates/s. In a separate five-second workspace test with T3 Code and Xfce Terminal open, scrolling a local page in 1220 × 790 Firefox yielded 105.52 app updates/s at 160.08 game FPS.

The walk measures engine cadence via `RenderingServer.frame_post_draw` and a monotonic clock. Windows denied the ETW permission needed by PresentMon. Physical scanout, compositor drops and click-to-photon latency are unmeasured. WSLg and the host view differ in graphics API, presentation path and application callback rate. This experiment cannot attribute the entire difference to a single cause or predict native Linux performance.

See the [work corner tests](CornerEvaluation.md#multitasking-performance) for measured Firefox updates with three, five and ten clients.

## Repeat the checks

Run inside the Linux checkout with the other player closed. The tests use fresh disposable profiles and do not send prompts.

```sh
bash scripts/launch/linux.sh --walk
bash scripts/launch/linux.sh --walk --walk-unlocked
bash scripts/launch/linux.sh --high-refresh --test-link
bash scripts/launch/linux.sh --high-refresh --test-wayland
bash scripts/launch/linux.sh --high-refresh --test-workspace
bash scripts/launch/linux.sh --high-refresh --test-profiles
bash scripts/launch/linux.sh --high-refresh --test-corners
bash scripts/launch/linux.sh --high-refresh --test-windows
bash scripts/launch/linux.sh --high-refresh --walk
bash scripts/launch/linux.sh --high-refresh --walk --walk-ultra --walk-long --walk-exclusive
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib
cargo test --locked --manifest-path platform/linux/presenter/Cargo.toml
```

The exclusive test briefly fills the monitor to measure its exact resolution. Set `PUFFIN_APP_HZ` to an integer from 30 to 240 to override the virtual displays' target. By default the Windows view uses the display refresh at startup and the native player requests 60 Hz.

## Why this PC uses a host player

[Microsoft's Hyper-V support matrix](https://learn.microsoft.com/en-us/troubleshoot/windows-server/virtualization/troubleshoot-hyper-v-gpu-assignment-partitioning-passthrough-issues) excludes Windows 11 Pro as a supported host for Discrete Device Assignment and GPU partitioning. [NVIDIA's GeForce passthrough note](https://nvidia.custhelp.com/app/answers/detail/a_id/5173) covers a Linux host and a Windows guest. On this PC the RTX 5090 already drives the 160 Hz display. Giving it exclusively to a guest would also require another display path for the host. CUDA availability alone says nothing about the final presentation cadence. For the eventual Linux desktop, benchmark native NVIDIA Vulkan on a physical high-refresh display and prioritize DMA-BUF import for the busiest app surfaces.
