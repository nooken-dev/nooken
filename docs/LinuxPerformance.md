# Running the Linux player at high refresh

Use `bash scripts/launch/linux.sh` from a [Linux checkout](Linux.md#build-on-linux). The island, Rust extension, compositor and applications all run on Linux. A regular Linux Wayland desktop uses its system Vulkan driver. [scripts/launch/windows/Play.cmd](../scripts/launch/windows/Play.cmd) and [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd) use Windows applications on Windows. The [split presenter](HighRefresh.md) is a separate development experiment. Neither native launcher requires it.

## High on discrete Linux GPUs

On discrete Linux GPUs using Forward+, **High** keeps native resolution at 100% scale, full geometry, glow, contact shading and distance blur. It uses SMAA for windows of at least 1920 × 1080 pixels and 4× MSAA for smaller windows. The sun covers 41 metres with four cascades in a 4096-pixel shadow atlas. Godot filters one cascade per pixel with a wider soft edge.

**Ultra** concentrates the first cascade on the nearest six metres and keeps the same shadow atlas and overall range. Native Forward+ defaults to 32 samples per shadow on discrete GPUs. WSL with Dozen and Linux integrated graphics use 16 samples over the same area. Filtered skylight follows the weather and time of day. Ultra defaults to 8× MSAA, with the effective sample count limited by the driver.

For a high-refresh display, the local `[world.lighting]` section can set `ultra_render_scale`, `ultra_msaa` and `ultra_shadow_samples`. Forward+ uses FSR for a lower internal 3D scale and keeps the HUD and hosted apps at output resolution. The 16-tap shadow filter uses the same radius as the 32-tap filter. Cinematic still controls skylight and bokeh independently of these settings.

The patched Linux engine accepts `PUFFIN_WAYLAND_NATIVE_FIFO=1` at launch for a verified Vulkan driver and compositor combination. With VSync enabled, this uses the driver's FIFO swapchain on a compositor that lacks `wp_fifo_v1`. The dedicated Razer uses this path and lets FIFO pace the application with `--max-fps 0`. The stress fixture reports completed draw cadence and the share of intervals that exceed 1.5 screen periods.

Zoom in to see finer geometry and the detailed pear tree. It shares the regular tree’s wind, paint and cutaway effects. Zooming back out restores the regular model and the normal island geometry budget.

## Window manager measurements

The [paired test commands](../tests/linux/window_management/README.md#paired-measurements) compare the same workload in two builds. These results are from a Core i7-8750H laptop running Hyprland 0.57.2 with an RTX 2080 Max-Q and two physical displays. Each pair used fresh processes. The starting build alternated between pairs. The baseline was `62738c53` with GDScript layouts and wlroots. The packaged Rust build was `1a4ad2e7` with Smithay. The standalone tests used the same compositor and layout binaries as the corresponding game builds. The SHA-256 hashes matched. The tables give medians across runs. Times and rates are specific to this machine.

### Reflowing ten windows

Before timing, the [layout test](../tests/linux/window_layout_benchmark.py) checked the frames, split handles, columns and scroll positions at each of ten focus positions. Each of 11 pairs warmed up with 100 reflows per layout and then timed 6,000 reflows per layout. The work area was 1900 × 1060 with 10 px gaps. These measurements include the calls from Godot to the layout engine and exclude rendering.

| Layout | GDScript, µs per reflow | Rust, µs per reflow | Speedup |
| --- | ---: | ---: | ---: |
| Grid | 10.94 | 2.63 | 4.17× |
| Dwindle with nine dividers | 66.93 | 20.15 | 3.32× |
| Scrolling columns | 56.19 | 3.65 | 15.41× |

### Hosting animated clients

The compositor ran six pairs of eight-second samples per case with animated 960 × 540 GTK clients. FPS is the mean per client within each run. CPU is the host process's share of a single core. Poll p95 is the 95th percentile of calls that produced a changed frame. Each cell shows wlroots → Smithay.

| Target | Clients | FPS per client | CPU, % of one core | Poll p95, ms |
| ---: | ---: | ---: | ---: | ---: |
| 60 Hz | 1 | 60.12 → 59.99 | 5.30 → 5.10 | 0.241 → 0.351 |
| 60 Hz | 3 | 60.18 → 59.99 | 14.10 → 13.30 | 0.858 → 0.642 |
| 60 Hz | 10 | 60.17 → 59.99 | 49.70 → 40.30 | 2.211 → 1.135 |
| 144 Hz | 1 | 144.56 → 143.98 | 9.85 → 8.65 | 0.475 → 0.333 |
| 144 Hz | 3 | 145.21 → 143.98 | 30.85 → 26.80 | 1.279 → 0.571 |
| 144 Hz | 10 | 87.54 → 143.98 | 87.35 → 95.85 | 10.563 → 2.694 |

With one client at 60 Hz the p95 poll cost increased by 0.110 ms. Ten clients at 144 Hz used nearly a full CPU core to reach the target rate. This is a throughput test. Applications that repaint less often have a different cost.

### Rendering and moving between displays

The [rendered scenario](../tests/game/window_management_qa.gd) opened four real Wayland clients in Godot 4.8 Forward+ at High quality with VSync. It exercised splits, swaps, fullscreen reversal, dragging, resizing, scrolling, stacking, restore and workspace changes. The table shows four pairs per display, without recording. Interactive draws exclude the final close sequence. The motion columns measure the p95 interval between consecutive draws during each visible movement.

| Display | Interactive FPS | Draw p95, ms | Fullscreen p95, ms | Swap p95, ms | Scroll p95, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1920 × 1080, 144 Hz | 141.40 → 141.78 | 7.614 → 7.314 | 21.607 → 7.372 | 8.844 → 8.452 | 9.913 → 8.380 |
| 2560 × 1440, 60 Hz | 60.00 → 60.00 | 17.453 → 17.413 | 21.194 → 17.416 | 24.080 → 21.442 | 17.359 → 17.301 |

A Dwindle flip used to change position in one draw. The Rust layout animated it over 31 draw intervals in 211 ms at 144 Hz and 13 intervals in 217 ms at 60 Hz. The p95 interval during a 60 Hz swap fell from 24.080 ms to 21.442 ms. Both exceed the 16.67 ms refresh interval.

A second test moved the game to the other output and back. Four pairs started on each physical display, for 16 game launches in total. The timer stopped when Godot reported the target screen, fullscreen mode and its native resolution. The test then waited for all four clients to refit and checked focus, a keyboard shortcut and the exact clicked client pixel on each display.

| Starting display | Destination | Baseline, ms | Rust, ms | Rust range, ms |
| --- | --- | ---: | ---: | ---: |
| 1080p | 1440p | 259.50 | 24.02 | 12.11–28.42 |
| 1080p | 1080p on return | 211.39 | 53.25 | 51.32–55.14 |
| 1440p | 1080p | 214.27 | 53.89 | 52.58–54.60 |
| 1440p | 1440p on return | 219.03 | 22.78 | 13.32–31.26 |

The baseline drew a windowed frame on every move. The new path retargeted the existing fullscreen Wayland surface without a windowed draw on all 16 moves. Both builds used the same patched engine. Older engines without direct retargeting use the windowed fallback.

An earlier check on private Sway outputs measured a 1440 × 900 game viewport alone and with a 1280 × 800 companion. It recorded 60.00 and 60.01 FPS over 240 and 241 intervals respectively. The [multi-display scenario](../tests/linux/window_management/README.md#multiple-monitors-and-evidence) exercises negative coordinates, a disconnect and recovery without unplugging either physical display. These software measurements exclude display scanout and hardware input latency.

## Mixed desktop latency

Run `bash scripts/launch/linux.sh --test-desktop-load --resolution 1920x1080` in a Linux Wayland session with Google Chrome, Mousepad and FFmpeg. Add `--render-thread separate` to exercise the render-worker path on a compatible engine. The test uses a private workspace with a browser input field, a browser playing two clip loops and running two WebGL scenes, and a native editor. Browser telemetry and game timings record the active load.

For a repeatable run with isolated displays, use the [typing and desktop load runner](../tests/linux/window_management/README.md#typing-and-desktop-load).

The test reports keyboard dispatch to native painted glyphs, editor frame updates, drag motion to the next game draw, native buffers delivered during resize, and keyboard and mouse handoff when a visor screen opens flat. These software timings start at input injected into the test viewport. They exclude keyboard hardware and monitor scanout.

For a hardware profile where the island backdrop competes with flat apps, `[desktop.background]` can cap its internal resolution. Native app textures and desktop controls are still drawn at output resolution.

## 4K on integrated Intel graphics

Start with **Light** for walking and working at 4K. On integrated Linux hardware with Forward+, Light renders the island at up to 1536 × 864 pixels of detail. It uses FXAA and softer sun shadows. Balanced increases the budget to 1792 × 1008, adds ambient shading and glow, and uses SMAA. Both presets move some lighting calculations on scenery, paths and furniture to mesh vertices. The character, water, material textures and sun shadows keep per-pixel shading.

**High** restores per-pixel scenery lighting. It uses two soft sun-shadow cascades and FXAA within a budget of 1408 × 784 pixels of detail. The budget leaves room for the more expensive lighting on shared memory. Ambient occlusion, glow and distance blur are skipped in this preset. **Ultra** keeps full geometry and resolution, subject to the render scale.

The pixel budget follows the shape of the window. On displays above 1080p, Light reserves bandwidth for active flat apps by rendering the world behind them at up to 1344 × 756 pixels of detail. Minimizing the last app restores the exploration budget. Flat apps, the HUD and cursor keep their full pixel grid. Screens viewed in 3D through the visor are part of the world.

A saved quality preference takes precedence. New profiles start on Light for integrated GPUs and software rendering on Linux. Software rendering keeps the previous reduced budget. Discrete GPUs retain the 1920 × 1080 Light budget and 2× MSAA on Balanced.

Use **F11** for game fullscreen. **Super + F** fills the game with the selected app and skips covered 3D rendering. **Super + P** also suspends island simulation and audio and releases most 3D render targets. Apps keep running. See [the Linux controls](DesktopKeys.md) for the WSLg equivalents.

### Repeat the Intel checks

To reproduce, run these separately on the target desktop with the [patched Wayland engine](Linux.md#optional-godot-48-wayland-fixes). Each opens a disposable island. The browser measurements use a local scrolling page. The OpenCode test uses an offline draft and requires user and network namespaces.

```sh
bash scripts/launch/linux.sh --test-graphics
bash scripts/launch/linux.sh --test-graphics --fullscreen
PUFFIN_BENCH_BALANCED=1 bash scripts/launch/linux.sh --test-graphics
bash scripts/launch/linux.sh --test-fullscreen
PUFFIN_PACING_WINDOWED=1 bash scripts/launch/linux.sh --test-pacing
bash scripts/launch/linux.sh --test-pacing
bash scripts/launch/linux.sh --test-opencode-pacing
```

## On the PuffinBay development machine

Open **Landside** from the Windows Start menu, or run this in PowerShell for the same committed build with MCP.

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS --exec /bin/bash scripts/launch/play.sh
```

Keep the source, Cargo targets, imports and Linux native libraries in the Linux filesystem. **F8** opens apps and **V** shows their 3D screens. **F9** reports game and application update rates separately. A static window may have no updates.

For exploring the island on this RTX 5090 machine, the existing 1600 × 960 window works well at Ultra with **VSync off**. On Dozen this selects mailbox presentation, which can discard a superseded frame. The other presentation modes and saved quality settings are unchanged.

## Fullscreen apps at 3840 × 1600

For a long session, press **F11** while on the island to make the game fullscreen. Open the desired app, press **Ctrl + left Alt + F** to let it fill the game, then **Ctrl + left Alt + P** for Focus. On Linux use **Super + F** and **Super + P**. Focus independently pauses the island and mutes game audio. Press **Esc** to return to the desk. Hide **F9** when comparing speeds. The diagnostics panel requires normal composition.

### How the fullscreen path works

* Floating, tiled and 3D apps use [native-resolution textures](../game/desktop/window_texture.gd). Small changes to consecutive frames upload only the affected rectangle when supported. A resize, lost frame or texture replacement forces a complete update. See the [damage contract](../platform/linux/compositor/README.md#keyboard-and-texture-updates). Pixman now prefers the native BGRA layout. The bridge copies and swaps channels in one pass using AVX2 when available. It reuses a bounded staging array. Larger Godot upload tiles reduce the number of driver transfers. The private Dozen patch shortens large shared-memory transfers. Hidden windows continue receiving events without uploading covered images.
* When a focused app exactly covers the fullscreen game, the [direct display](../game/desktop/direct_display.gd) can skip redundant Godot draws. The [Rust presenter](../platform/linux/compositor/src/presenter.rs) lends its already painted shared-memory buffer to the same game surface. WSLg receives changed rectangles for consecutive frames and the whole frame after a skipped serial. Godot can report zero draws while app updates continue. The frame still needs CPU composition and processing by the host.
* Only the WSLg Wayland player with private Dozen uses this path by default. Both the game and the app must be fullscreen and match in pixels. Menus, the picker, F9, PiP, unsupported sizes, slow buffer returns and rendering transitions restore texture composition. The same seat retains input. Typing shortens the Focus polling interval to 1.5 ms for 150 ms, then idle pacing resumes. Direct display can also poll input faster between letters when no manual frame cap is set. The virtual monitor still uses its normal refresh. Unchanged frames need no redraw.
* To isolate costs, set `PUFFIN_DIRECT_WAYLAND=0`, `PUFFIN_NATIVE_PIXELS=0` or `PUFFIN_DZN_FAST_PRESENT=0` independently before launch. The last flag applies to the private Dozen build. Native Linux keeps its system driver.

### Repeat the fullscreen checks

These tests open temporary fullscreen windows. They require the [Linux setup](Linux.md#build-on-linux) and the application being tested. The typing test defaults to Google Chrome for Linux. The Firefox variant uses the Landside Firefox launcher. Set `PUFFIN_REQUIRE_PATCH=1` to verify that Chrome used at least one partial upload on a compatible platform. The OpenCode fixture also requires Linux user/network namespaces and `iproute2`. It runs a standalone TUI with a fresh home and only loopback networking. The draft probe is compiled only when the dedicated Cargo feature is enabled.

```sh
bash scripts/launch/linux.sh --test-typing
PUFFIN_TYPING_BROWSER=firefox bash scripts/launch/linux.sh --test-typing
PUFFIN_REQUIRE_PATCH=1 bash scripts/launch/linux.sh --test-typing
PUFFIN_WINDOW_DAMAGE=0 bash scripts/launch/linux.sh --test-typing
PUFFIN_PACING_SECONDS=3.5 bash scripts/launch/linux.sh --test-pacing
PUFFIN_OPENCODE_TERMINAL=xfce bash scripts/launch/linux.sh --test-opencode-pacing
bash scripts/launch/linux.sh --test-opencode-pacing
# On a WSLg/Dozen display eligible for direct delivery
PUFFIN_PACING_CHECK=1 PUFFIN_PACING_VSYNC=1 bash scripts/launch/linux.sh --test-pacing
bash tests/linux/compositor/test_flat_shm.sh --sanitize
```

The `APP_PACING`, `TYPING_PACING` and `OPENCODE_PACING` records contain per-layout measurements. `APP_PRESENT` only appears during the direct scrolling sample when the host offers presentation feedback. A zero timestamp means the compositor discarded the frame. Regular play requests none of this timing feedback.

## Configuring high refresh

### WSLg setup

1. Check the actual refresh rate in Windows display settings and `wayland-info` in Linux. This monitor runs at 160 Hz. Use the rate appropriate to your hardware.
2. For Store WSL, merge the following entry into `%USERPROFILE%\.wslgconfig` under the existing section if present. It affects all WSLg sessions of that Windows user. [Microsoft documents the setting](https://github.com/microsoft/wslg/wiki/Controlling-WSLg-frame-rate) and [configuration file locations](https://github.com/microsoft/wslg/wiki/WSLg-Configuration-Options-for-Debugging).

```ini
[system-distro-env]
WESTON_RDP_MONITOR_REFRESH_RATE=160
```

3. **Save work in all distributions** before running `wsl.exe --shutdown` in PowerShell. It ends all WSL sessions. After restarting, confirm `wayland-info | grep refresh` in Linux. On this installation the measured Wayland mode is 3840 × 1600 at 160.000 Hz. Remove just that entry and repeat the restart to restore the default.
4. With the game closed, follow the [WSLg prerequisites](Linux.md#wslg-graphics) and run `bash platform/linux/build-dzn.sh` from the Linux checkout. Rebuild after any of the three patches changes. Check the startup log for Forward+ and the intended GPU. `PUFFIN_RENDERER=system` bypasses the private driver, and `PUFFIN_RENDERER=gl` uses the OpenGL fallback.

### Repeat the checks

```sh
bash scripts/launch/linux.sh --walk --walk-long
bash scripts/launch/linux.sh --walk --walk-long --walk-ultra --walk-unlocked
bash scripts/launch/linux.sh --test-wayland
bash scripts/launch/linux.sh --test-windows
bash scripts/launch/linux.sh --test-workspace
```

For the private driver check, install the Vulkan development headers in Linux and run the following from the checkout. It checks guard regions, partial and whole clears, nonzero patterns and 18 reset cycles on every enumerated adapter.

```sh
dzn="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/dzn"
cc -std=c11 -Wall -Wextra -Werror -O2 tests/linux/dzn_uploads.c -o "$dzn/test-uploads" -lvulkan
VK_DRIVER_FILES="$dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json" "$dzn/test-uploads"
```

For a separate Windows-side check, compile the observer with an x64 Visual Studio developer prompt and Windows SDK 10.0.26100. Run it during each 30-second stage, once after Ultra starts and once after the editor opens. It only accepts the visible Landside debug window from the WSLg client. It takes timestamps for 12 seconds and discards the frames without reading or saving their pixels. Windows may outline the test window while it runs.

```bat
cl /std:c++20 /EHsc /O2 /DUNICODE /D_UNICODE WSLgCadence.cpp windowsapp.lib d3d11.lib user32.lib
WSLgCadence.exe
```

## WSLg audio and clock troubleshooting

During long tests in the PuffinBay distribution, PulseAudio stalled after about 30 seconds. The regular Linux monotonic clock ran several percent faster than the raw clock. WSL already synchronized to the host through PHC0, and Ubuntu also ran `systemd-timesyncd`. After stopping the duplicate service, the clock settled, a 70-second sound check completed, and long walks exited without audio resource warnings. See the [WSL clock discussion](https://github.com/microsoft/WSL/issues/12583) for related observations.

Only this configured WSL distribution has the Ubuntu service disabled. The game never changes time services. Before considering a similar change on another WSL setup, verify the built-in clock source with `wsl.exe -d PuffinBay --system --exec /usr/bin/chronyc tracking`. To restore the previous Ubuntu setting on this machine, run `wsl.exe -d PuffinBay -u root -- systemctl enable --now systemd-timesyncd.service`. A regular Linux install needs its own time service.

## Focus with live apps

The [keyboard desktop](DesktopKeys.md) runs inside the Linux game. **Super + P** switches off the island's 3D viewport and physics, pauses its audio and reduces its render buffers. The native clients and the desktop input loop continue. Godot can skip unchanged redraws. Hidden workspaces still dispatch Wayland events and skip pixel delivery. The bridge leaves the last texture available and rechecks the surface when it becomes visible.

To reproduce, run `bash scripts/launch/linux.sh --test-shortcuts --work-ultra` on the Linux machine with the regular player closed. The test creates a disposable island and app profiles. Look for `FOCUS_DISPLAY`, `FOCUS_SAMPLE` and the final check count. The same suite without `--work-ultra` uses default graphics settings.
