# Optional Windows presenter experiment

For a Linux desktop, start with [the Linux player](LinuxPerformance.md). It runs the island and applications together, including during WSLg development.

This launcher presents Landside directly on the Windows display while the island save, file services, agents, Wayland compositor and applications run in Linux. This is a development option for WSL2. On a Linux desktop, use [the native Wayland player](Linux.md).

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
- The host view starts with VSync enabled. Its toggle is independent of the WSLg setting. Both players share graphics quality and island data. Keep VSync on to pace the game to the physical display.
- Save documents before quitting. Quitting disconnects the private Wayland clients. A detached screen remains available in the app picker for this session.

## How it works

The Windows Godot 4.8 process runs the same scene, shaders, GDScript, input and D3D12 Forward+ renderer used to draw the island. A small [Rust extension](../platform/linux/presenter/src/lib.rs) starts a private `wsl.exe` child. The presenter registers the same [Rust window manager](../platform/window-manager/README.md) as the native builds. Inside the distribution, [headless Linux Godot](../game/desktop/linux_backend.gd) owns the same Rust IslandBridge, save lock, jobs, media and Smithay displays used by the native Linux player. Godot serializes typed calls over private pipes with object deserialization disabled. The bridge checks permitted methods and requires configuration before accepting work. No network listener, remote desktop, Windows app capture, additional VM or GPU assignment is required.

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

## Repeat the checks

Run inside the Linux checkout with the other player closed. The tests use fresh disposable profiles and do not send prompts.

```sh
bash scripts/launch/linux.sh --walk
bash scripts/launch/linux.sh --walk --walk-unlocked
bash scripts/launch/linux.sh --high-refresh --test-link
bash scripts/launch/linux.sh --high-refresh --test-wayland
bash scripts/launch/linux.sh --high-refresh --test-workspace
bash scripts/launch/linux.sh --high-refresh --test-profiles
bash scripts/launch/linux.sh --high-refresh --test-windows
bash scripts/launch/linux.sh --high-refresh --walk
bash scripts/launch/linux.sh --high-refresh --walk --walk-ultra --walk-long --walk-exclusive
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib
cargo test --locked --manifest-path platform/linux/presenter/Cargo.toml
```

The exclusive test briefly fills the monitor to measure its exact resolution. Set `PUFFIN_APP_HZ` to an integer from 30 to 240 to override the virtual displays' target. By default the Windows view uses the display refresh at startup and the native player requests 60 Hz.
