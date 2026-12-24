# Running the Linux player at high refresh

Use `bash scripts/launch/linux.sh` from a [Linux checkout](Linux.md#build-on-linux). The island, Rust extension, compositor and applications all run on Linux. A regular Linux Wayland desktop uses its system Vulkan driver. [scripts/launch/windows/Play.cmd](../scripts/launch/windows/Play.cmd) and [scripts/launch/windows/Desktop.cmd](../scripts/launch/windows/Desktop.cmd) use Windows applications on Windows. The [split presenter](HighRefresh.md) is a separate development experiment. Neither native launcher requires it.

## High on discrete Linux GPUs

On discrete Linux GPUs using Forward+, **High** keeps native resolution at 100% scale, full geometry, glow, contact shading and distance blur. It uses SMAA for windows of at least 1920 × 1080 pixels and 4× MSAA for smaller windows. The sun covers 41 metres with four cascades in a 4096-pixel shadow atlas. Godot filters one cascade per pixel with a wider soft edge.

**Ultra** concentrates the first cascade on the nearest six metres and keeps the same shadow atlas and overall range. Native Forward+ defaults to 32 samples per shadow on discrete GPUs. WSL with Dozen and Linux integrated graphics use 16 samples over the same area. Filtered skylight follows the weather and time of day. Ultra defaults to 8× MSAA, with the effective sample count limited by the driver.

For a high-refresh display, the local `[world.lighting]` section can set `ultra_render_scale`, `ultra_msaa` and `ultra_shadow_samples`. Forward+ uses FSR for a lower internal 3D scale and keeps the HUD and hosted apps at output resolution. The 16-tap shadow filter uses the same radius as the 32-tap filter. Cinematic still controls skylight and bokeh independently of these settings.

The patched Linux engine accepts `PUFFIN_WAYLAND_NATIVE_FIFO=1` at launch for a verified Vulkan driver and compositor combination. With VSync enabled, this uses the driver's FIFO swapchain on a compositor that lacks `wp_fifo_v1`. The dedicated Razer uses this path and lets FIFO pace the application with `--max-fps 0`. The stress fixture reports completed draw cadence and the share of intervals that exceed 1.5 screen periods.

Zoom in to see finer geometry and the detailed pear tree. It shares the regular tree’s wind, paint and cutaway effects. Zooming back out restores the regular model and the normal island geometry budget.

On a Razer Blade with an RTX 2080 Max-Q, the [Omarchy measurements](evidence/desktop/omarchy-high.json) averaged **106.4 FPS before and 143.2 FPS after** on the High island walk. Unreal averaged **143.8 FPS**. Both updated games had a 95th percentile interval of 6.95 ms between displayed frames.

The tests used one game process at a time with the same furnished save, camera settings and movement inputs. Each engine loaded 151 outdoor objects, including the cottage and shop. The second pass reversed the launch order. We measured Wayland presentation timestamps at 1920 × 1080 and 144 Hz with VSync on. The engines differ in lighting, post-processing and character movement. These numbers apply to the island walk without open apps.

## Mixed desktop latency

Run `bash scripts/launch/linux.sh --test-desktop-load --resolution 1920x1080` in a Linux Wayland session with Google Chrome, Mousepad and FFmpeg. Add `--render-thread separate` to exercise the render-worker path on a compatible engine. The test uses a private workspace with a browser input field, a browser playing two clip loops and running two WebGL scenes, and a native editor. Browser telemetry and game timings record the active load.

The test reports keyboard dispatch to native painted glyphs, editor frame updates, drag motion to the next game draw, native buffers delivered during resize, and keyboard and mouse handoff when a visor screen opens flat. These software timings start at input injected into the test viewport. They exclude keyboard hardware and monitor scanout.

For a hardware profile where the island backdrop competes with flat apps, `[desktop.background]` can cap its internal resolution. Native app textures and desktop controls are still drawn at output resolution.

## 4K on integrated Intel graphics

Start with **Light** for walking and working at 4K. On integrated Linux hardware with Forward+, Light renders the island at up to 1536 × 864 pixels of detail. It uses FXAA and softer sun shadows. Balanced increases the budget to 1792 × 1008, adds ambient shading and glow, and uses SMAA. Both presets move some lighting calculations on scenery, paths and furniture to mesh vertices. The character, water, material textures and sun shadows keep per-pixel shading.

**High** restores per-pixel scenery lighting. It uses two soft sun-shadow cascades and FXAA within a budget of 1408 × 784 pixels of detail. The budget leaves room for the more expensive lighting on shared memory. Ambient occlusion, glow and distance blur are skipped in this preset. **Ultra** keeps full geometry and resolution, subject to the render scale.

The pixel budget follows the shape of the window. On displays above 1080p, Light reserves bandwidth for active flat apps by rendering the world behind them at up to 1344 × 756 pixels of detail. Minimizing the last app restores the exploration budget. Flat apps, the HUD and cursor keep their full pixel grid. Screens viewed in 3D through the visor are part of the world.

A saved quality preference takes precedence. New profiles start on Light for integrated GPUs and software rendering on Linux. Software rendering keeps the previous reduced budget. Discrete GPUs retain the 1920 × 1080 Light budget and 2× MSAA on Balanced.

Use **F11** for game fullscreen. **Super + F** fills the game with the selected app and skips covered 3D rendering. **Super + P** also suspends island simulation and audio and releases most 3D render targets. Apps keep running. See [the Linux controls](DesktopKeys.md) for the WSLg equivalents.

### High in the dedicated Fedora session

On the Razer Blade, Godot’s GPU profiler measured the previous High preset at 4.7 FPS on the 3840 × 1600 ultrawide using the Intel UHD 630 at 80% 3D scale. Median GPU render time was 212 ms. The opaque pass took 107 ms, depth of field 24 ms, and glow 15 ms. CPU rendering took 1.2 ms.

The RTX 2080 Max-Q with NVK was tested at native 3840 × 1600, with a 1080p video playing in Firefox on the laptop panel. Sway ran on Intel. Each reading covers the same warmed, seven-second island walk. Timings are completed draw intervals before scanout.

| High at 100% | FPS | p95 frame interval | Intervals above 30 ms |
| --- | ---: | ---: | ---: |
| 4× MSAA | 48.9 | 20.3 ms | 8 of 340 |
| SMAA | 50.0 | 20.3 ms | 0 of 348 |

At 1920 × 1080 and 144 Hz, the built-in panel averaged 118.8 FPS with 4× MSAA and 144.0 FPS with SMAA. The SMAA run had a 7.1 ms p95 frame interval with no intervals above 1.5 refresh periods.

On this Razer, the dedicated launcher selects the RTX and the built-in panel’s 144 Hz mode when it starts on AC power. A launch without AC uses Intel and the 60 Hz mode. The game follows the resolution and refresh rate of its current output.

### Sharper Light and Balanced on Intel UHD 770

These [December 16 tests](evidence/desktop/linux-text-and-light.json) ran on AEON at 3840 × 2160 and 60 Hz, with VSync off. The same route covers about 18 metres in seven seconds. The game checked the mapped window size before the installed fullscreen run. Hyprland sometimes starts the player in a smaller tile even when fullscreen is requested.

| Preset | World | Isolated walk | Walk with other desktop apps open | p95 with other apps |
| --- | --- | ---: | ---: | ---: |
| Previous Light | 1152 × 648 | 60.7 FPS | 57.1 FPS | 18.2 ms |
| Revised Light | 1536 × 864 | 53.7 FPS | 47.1 FPS | 25.9 ms |
| Revised Balanced | 1792 × 1008 | 29.7 FPS | 27.4 FPS | 38.5 ms |

The isolated baseline is from the [earlier build](evidence/desktop/intel-uhd770.json). The isolated revised tests used the new shaders with the previous bridge. The final column pair used the installed game and a repeat with the old island for comparison. System load varied. Light shades **78% more world pixels**, with a cost in frame time. Behind apps the increase is 96%. There is no guarantee of a locked 60 FPS.

In the installed player, Firefox delivered 49.1 updates/s beside the live island, 59.9 in Focus and 59.8 filling the display in Focus. The offline OpenCode draft showed all 60 measured letters. Median time to detect the new letter in the app buffer was 19.7, 3.0 and 2.8 ms in those layouts. Use Focus for the most responsive editing.

### Earlier 4K measurements before the visual revision

[The measurements](evidence/desktop/intel-uhd770.json) come from a Core i5-12500TE running Omarchy 4.6.0, Hyprland 0.57.2, Mesa 26.3.1 and Godot 4.8 Forward+ on 16 December 2026. Each run used a clean test island and the same seven-second sequence of walking, sprinting and rotating. VSync was off. The display refreshes at 60 Hz. Godot can finish more than 60 frames in a second.

| Walk | Window | Island | Game FPS | p95 frame | Median GPU |
| --- | --- | --- | ---: | ---: | ---: |
| Original Light | 3816 × 2110 | 3816 × 2110 | 11.6 | 87.5 ms | 84.4 ms |
| Light, tiled | 3816 × 2110 | 1162 × 642 | 56.8 | 19.2 ms | 11.0 ms |
| Light, fullscreen | 3840 × 2160 | 1152 × 648 | 60.7 | 17.1 ms | 11.0 ms |
| Balanced, tiled | 3816 × 2110 | 1452 × 803 | 30.4 | 34.3 ms | 31.7 ms |

The old Light preset shaded the full 8 million pixels and submitted about 2.7 million primitives per frame. The tiled Light run submitted 0.87 million. With a fresh Mesa shader cache, the longest frame during the walk went from 556 ms before preloading the falls to 25 ms in the installed build. This moves compilation into startup. The walking times exclude loading.

| Firefox scrolling a local page | Browser updates/s | Median key response |
| --- | ---: | ---: |
| Original tiled player | 11.1 | 171.7 ms |
| Updated tiled player | 55.0 | 31.7 ms |
| Updated fullscreen player | 60.1 | 28.1 ms |
| Fullscreen player, Focus and browser filling 4K | 59.9 | 18.4 ms |

The first three runs used the same 1748 × 919 Firefox window beside the island. The old player stayed tiled when Hyprland kept its maximized state. The patched engine lets the compositor honor the fullscreen request. Firefox timing counts distinct app frames received by the game. Each key probe waits for a changed page title and a new frame. The median covers 12 probes per layout. The 95th percentile between app updates was 27.8 ms tiled and 30.4 ms fullscreen with the island visible. Focus reduced it to about 16.7 ms. The software timings exclude panel scanout.

An independent test varied the background resolution in one scrolling session. With a 960 × 540 background the game ran at 68.5 FPS but delivered only 34.3 browser updates/s. Restarting a 60 Hz timer after each late frame lost every other tick. Preserving the output deadline delivered 59.8 updates/s at 66.6 game FPS. The [GTK test](../tests/linux/compositor/test_coverage.py) also covers an output at 60 Hz polled 68 times/s, plus visible and covered windows at 160 Hz.

In the offline OpenCode test, Foot displayed all 60 unsent characters. Median key-to-glyph times were 16.4 ms beside the island, 5.0 ms in Focus and 10.0 ms with the app filling 4K in Focus. No provider was contacted.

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

Open **Puffin Bay** from the Windows Start menu, or run this in PowerShell for the same committed build with MCP.

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS --exec /bin/bash scripts/launch/play.sh
```

Keep the source, Cargo targets, imports and Linux native libraries in the Linux filesystem. **F8** opens apps and **V** shows their 3D screens. **F9** reports game and application update rates separately. A static window may have no updates.

For exploring the island on this RTX 5090 machine, the existing 1600 × 960 window works well at Ultra with **VSync off**. For a fullscreen app, see the measurements below. On Dozen this selects mailbox presentation, which can discard a superseded frame. The other presentation modes and saved quality settings are unchanged.

## Fullscreen apps at 3840 × 1600

For a long session, press **F11** while on the island to make the game fullscreen. Open the desired app, press **Ctrl + left Alt + F** to let it fill the game, then **Ctrl + left Alt + P** for Focus. On Linux use **Super + F** and **Super + P**. Focus independently pauses the island and mutes game audio. Press **Esc** to return to the desk. Hide **F9** when comparing speeds. The diagnostics panel requires normal composition.

### Browser text and keyboard response

The in-game settings portal now supplies GTK with grayscale antialiasing, slight hinting and normal text scale. A partial portal had caused Chromium's UI to rasterize with hard edges. The test reads the title from a private Chrome profile and compares the same 118 × 20 pixel area on the game's canvas. It found 137 green-channel shades and no pixels differing by more than two channel levels. These settings apply only to apps started inside the game.

The [typing measurements](evidence/desktop/linux-text-and-light.json) cover two different stages. First, a Windows diagnostic targeted a temporary WSLg test window and timed an input-driven change on a local page. It used a posted key message and sampled a single color marker. Results include Windows composition and pixel-sampling overhead. Keyboard hardware and panel scanout are outside the measurement. The comparison started after the font fix and before the keyboard and upload changes. There were 24 keys per layout in the first and last runs and 30 in the middle run.

| Chrome layout | Earlier median | Revised median, run 1 | Revised median, run 2 | Revised p95, run 2 |
| --- | ---: | ---: | ---: | ---: |
| Floating, live island | 34.06 ms | 31.22 ms | 29.50 ms | 33.46 ms |
| Floating, Focus | 26.86 ms | 21.21 ms | 21.01 ms | 24.17 ms |
| Filled, Focus | 24.11 ms | 14.70 ms | 22.33 ms | 23.15 ms |
| Filled, Focus off | 30.01 ms | 22.04 ms | 22.24 ms | 22.93 ms |

Standalone Linux Chrome on the same WSLg desktop had a median of 8.97 ms across 25 key messages. Host delivery varies by one or more refresh intervals. The player still adds latency, particularly with the live 3D world visible.

Second, the repeatable in-game tests start with a synthetic key after a regular frame poll. They count the expected new glyph in the private compositor buffer. The test also checks the final texture, erasure and an idle Focus canvas outside the timed loop. The glyph measurements exclude the host window and its display latency.

| Median to glyph in the revised player | Floating, live island | Floating, Focus | Filled, Focus | Filled, Focus off |
| --- | ---: | ---: | ---: | ---: |
| Chrome | 7.03 ms | 2.85 ms | 2.58 ms | 2.40 ms |
| Firefox | 9.16 ms | 8.99 ms | 7.83 ms | 7.96 ms |
| OpenCode in Foot | 7.07 ms | 3.33 ms | 2.73 ms | — |

Both browsers displayed 96 of 96 timed letters each. OpenCode displayed 60 of 60. Firefox's improvement varied by mode. In the filled layout with Focus off, its earlier median was 6.60 ms. Its scrolling fixture now delivered 97.3, 133.4 and 159.6 updates/s in the first three layouts. WSLg reported 303 presentations and 96 discarded buffers during the direct sample, or about 121 presentations/s.

### Earlier Firefox scrolling measurements

These [recorded runs](evidence/desktop/fullscreen-pacing.json) used the 3840 × 1600 WSLg output at 160 Hz on 16 December 2026. The same machine ran Godot 4.8, Forward+, the private Dozen driver on the RTX 5090, Light, VSync off (mailbox) and dummy audio. Each run used a separate Firefox profile and a local scrolling fixture. The previous build was `bbb504a` with test instrumentation. Its samples lasted 3 seconds. The new build used 3.5 seconds. These short runs measure changes within the game and can vary with system load.

| Browser layout | Previous app updates/s | New app updates/s | Previous p95 interval | New p95 interval |
| --- | ---: | ---: | ---: | ---: |
| 1748 × 919 over the live island | 71.6 | 86.3 | 14.76 ms | 12.83 ms |
| 1748 × 919 in Focus | 106.5 | 134.0 | 10.19 ms | 9.07 ms |
| 3840 × 1600 in Focus | 56.5 | 159.3 | 19.15 ms | 6.35 ms |

**What reached WSLg.** During the fullscreen sample, the test requested [Wayland presentation feedback](https://wayland.app/protocols/presentation-time) on all 558 direct commits. WSLg reported 440 presented and 118 discarded. That is **125.4 presentations/s** over the first to last timestamp, with median and p95 intervals of 7.99 and 9.55 ms. All flags were zero. There is no physical scanout timestamp or corresponding presentation count from the previous build. An app producing 159 updates/s therefore cannot establish 159 visible frames/s. Earlier 1600 × 960 tests below used a quarter as many pixels.

### Earlier OpenCode measurements

The same updated build ran OpenCode 2.5.1 in two different terminals on WSLg. For each layout the fixture typed 20 spaced letters into a disposable draft after six calibration letters. The clock started at a synthetic key inside Godot and stopped at the first delivered frame containing the expected additional glyph in the private compositor. Cursor repaints alone did not count. Both terminals showed all 60 measured characters. No messages were sent. This measures software response up to the game, excluding physical keyboard, final display and network latency.

| Layout | Xfce median | Foot median | Xfce p95 | Foot p95 |
| --- | ---: | ---: | ---: | ---: |
| 1748 × 919 over the live island | 18.04 ms | 8.78 ms | 20.35 ms | 15.53 ms |
| 1748 × 919 in Focus | 9.02 ms | 4.68 ms | 11.03 ms | 4.78 ms |
| 3840 × 1600 in Focus | 20.81 ms | 4.09 ms | 29.13 ms | 4.27 ms |

The [per-user Foot installation](../platform/linux/install-foot.sh) affects newly opened OpenCode windows. An existing session keeps its original terminal. Use `PUFFIN_OPENCODE_TERMINAL=xfce` for comparison.

### How the fullscreen path works

At 3840 × 1600 one 32-bit frame is 24,576,000 bytes. The previous texture path converted and copied these pixels, uploaded them to Godot and presented the resulting GPU image through WSLg. Its median measured transfer work was 11.66 ms. One 160 Hz refresh lasts 6.25 ms.

* Floating, tiled and 3D apps use [native-resolution textures](../game/desktop/window_texture.gd). Small changes to consecutive frames upload only the affected rectangle when supported. A resize, lost frame or texture replacement forces a complete update. See the [damage contract](../platform/linux/compositor/README.md#keyboard-and-texture-updates). Pixman now prefers the native BGRA layout. The bridge copies and swaps channels in one pass using AVX2 when available. It reuses a bounded staging array. Larger Godot upload tiles reduce the number of driver transfers. The private Dozen patch shortens large shared-memory transfers. Hidden windows continue receiving events without uploading covered images.
* When a focused app exactly covers the fullscreen game, the [direct display](../game/desktop/direct_display.gd) can skip redundant Godot draws. The [compositor](../platform/linux/compositor/flat_shm.c) lends its already painted shared-memory buffer to the same game surface. WSLg receives changed rectangles for consecutive frames and the whole frame after a skipped serial. The median time for dispatch, painting and submission was 2.48 ms. Godot can report zero draws while app updates continue. The frame still needs CPU composition and processing by the host.
* Only the WSLg Wayland player with private Dozen uses this path by default. Both the game and the app must be fullscreen and match in pixels. Fullscreen notices go to the phone’s Updates tab. Menus, the picker, F9, PiP, unsupported sizes, slow buffer returns and rendering transitions restore texture composition. The same seat retains input. Typing shortens the Focus polling interval to 1.5 ms for 150 ms, then idle pacing resumes. Direct display can also poll input faster between letters when no manual frame cap is set. The virtual monitor still uses its normal refresh. Unchanged frames need no redraw.
* To isolate costs, set `PUFFIN_DIRECT_WAYLAND=0`, `PUFFIN_NATIVE_PIXELS=0` or `PUFFIN_DZN_FAST_PRESENT=0` independently before launch. The last flag applies to the private Dozen build. Native Linux keeps its system driver.

### Repeat the fullscreen checks

These tests open temporary fullscreen windows. They require the [Linux setup](Linux.md#build-on-linux) and the application being tested. The typing test defaults to Google Chrome for Linux. The Firefox variant uses the Puffin Bay Firefox launcher. Set `PUFFIN_REQUIRE_PATCH=1` to verify that Chrome used at least one partial upload on a compatible platform. The OpenCode fixture also requires Linux user/network namespaces and `iproute2`. It runs a standalone TUI with a fresh home and only loopback networking. The draft probe is compiled only when the dedicated Cargo feature is enabled.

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

### What changed

In the High walk, two Vulkan buffer clears wrote 1,440,000 and 15,840,000 bytes per frame. [The private Dozen patch](../platform/linux/dzn-wsl-uploads.patch) fills zeros from an immutable 2 MiB GPU copy source, using the original destination offsets and lengths. It also reuses at most one normal 4 MiB upload allocation per reset command buffer. Explicit release and destruction free it. Nonzero fills use the existing implementation. There is no new background presentation thread. WSLg still uses shared memory for presentation here, so GPU synchronization and a CPU copy remain.

This experimental Mesa build lives in the Linux user's cache. The launcher selects it only for the WSLg game process. Native Linux and Windows rendering, shadow resolution, lighting, anti-aliasing and render size are unchanged.

## Measurements on 16 December 2026

Godot 4.8, Ubuntu 24.04.5 under WSL2, WSLg 1.0.79, Windows 11 Pro, RTX 5090. The [walking test](../tests/game/high_refresh.gd) sends the same movement inputs to an isolated island, then repeats with Galculator, animated GTK Fishbowl and Mousepad on visible screens. The first two runs used six seconds per scene. The following rows used 30 seconds each. The p95 column is the three-app frame interval. [Recorded data](evidence/desktop/linux-refresh.json) includes counts, distributions and the runs with additional instrumentation.

| Wayland output and rendering | Island FPS | Three apps FPS | p95 |
| --- | ---: | ---: | ---: |
| 60 Hz, original High, VSync | 60.5 | 60.8 | 17.84 ms |
| 160 Hz, original High, VSync | 94.6 | 85.0 | 12.85 ms |
| 160 Hz, upload reuse, High, VSync | 157.3 | 141.2 | 8.58 ms |
| 160 Hz, upload reuse, High, mailbox | 176.2 | 159.8 | 6.82 ms |
| 160 Hz, upload reuse, Ultra, mailbox, audio active | 193.2 | 162.5 | 6.86 ms |

High uses 4× MSAA and Ultra uses 8×. Variation between runs is large enough that this comparison cannot establish an advantage for Ultra. The High tests reached the end of both walks, then reported audio resources on exit during clock corrections. The Ultra runs after clock stabilization closed cleanly.

### How to interpret FPS

- Godot measures `frame_post_draw`. A faster engine can submit more frames than the monitor can show.
- A diagnostic Dozen build requested Wayland presentation feedback for each commit. In a short High mailbox run, WSLg reported 955 presentations from 956 submissions with three apps, or 159.0 FPS. The timestamps used `CLOCK_MONOTONIC_RAW` and the server provided neither hardware presentation flags nor a display sequence number.
- The standalone [Windows timing check](../scripts/desktop/WSLgCadence.cpp) counted WSLg window frames using Windows Graphics Capture. Two Ultra mailbox runs with three apps recorded 150.3 and 149.9 updates per second, with game rates of 161.4 and 159.0 FPS. VSync recorded 139.3 updates per second. Median capture interval was 6.25 ms and p95 was 12.5 ms. Capture can add overhead. These samples cannot prove physical scanout, count unique images or measure input latency.
- An independent Ubuntu 24.04 guest under nested QEMU/KVM reported a 160 Hz virtual display and VirGL on the RTX 5090 through D3D12. With OpenGL Compatibility and dummy audio, it reached 39.2 FPS with three apps under VSync and 40.7 unlocked. That path used virtual graphics and WSLg for the host display. It had no PCI passthrough. The guest was retired after the comparison. Bare-metal Linux remains unmeasured.

### Repeat the checks

```sh
bash scripts/launch/linux.sh --walk --walk-long
bash scripts/launch/linux.sh --walk --walk-long --walk-ultra --walk-unlocked
bash scripts/launch/linux.sh --test-wayland
bash scripts/launch/linux.sh --test-windows
bash scripts/launch/linux.sh --test-workspace
```

For the private driver check, install the Vulkan development headers in Linux and run the following from the checkout. It checks guard regions, partial and whole clears, nonzero patterns and 18 reset cycles on every enumerated adapter. Both the RTX 5090 and the integrated Radeon passed.

```sh
dzn="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/dzn"
cc -std=c11 -Wall -Wextra -Werror -O2 tests/linux/dzn_uploads.c -o "$dzn/test-uploads" -lvulkan
VK_DRIVER_FILES="$dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json" "$dzn/test-uploads"
```

For a separate Windows-side check, compile the observer with an x64 Visual Studio developer prompt and Windows SDK 10.0.26100. Run it during each 30-second stage, once after Ultra starts and once after the editor opens. It only accepts the visible Puffin Bay debug window from the WSLg client. It takes timestamps for 12 seconds and discards the frames without reading or saving their pixels. Windows may outline the test window while it runs.

```bat
cl /std:c++20 /EHsc /O2 /DUNICODE /D_UNICODE WSLgCadence.cpp windowsapp.lib d3d11.lib user32.lib
WSLgCadence.exe
```

## WSLg audio and clock troubleshooting

During long tests in the PuffinBay distribution, PulseAudio stalled after about 30 seconds. The regular Linux monotonic clock ran several percent faster than the raw clock. WSL already synchronized to the host through PHC0, and Ubuntu also ran `systemd-timesyncd`. After stopping the duplicate service, the clock settled, a 70-second sound check completed, and long walks exited without audio resource warnings. See the [WSL clock discussion](https://github.com/microsoft/WSL/issues/12583) for related observations.

Only this configured WSL distribution has the Ubuntu service disabled. The game never changes time services. Before considering a similar change on another WSL setup, verify the built-in clock source with `wsl.exe -d PuffinBay --system --exec /usr/bin/chronyc tracking`. To restore the previous Ubuntu setting on this machine, run `wsl.exe -d PuffinBay -u root -- systemctl enable --now systemd-timesyncd.service`. A regular Linux install needs its own time service.

## Focus with live apps

The [keyboard desktop](DesktopKeys.md) runs inside the Linux game. **Super + P** switches off the island's 3D viewport and physics, pauses its audio and reduces its render buffers. The native clients and the desktop input loop continue. Godot can skip unchanged redraws. Hidden workspaces still dispatch Wayland events and skip pixel delivery. The bridge leaves the last texture available and rechecks the surface when it becomes visible.

On 16 December 2026, a fresh 1600 × 960 test window ran under WSLg at 160 Hz with Godot 4.8, Forward+, Ultra, 8× MSAA, mailbox presentation and Dozen on an RTX 5090. Firefox, Mousepad and Calculator shared a desk. The test used a local page and a dummy game audio driver. Each [recorded sample](evidence/desktop/focus.json) lasted four seconds after settling.

| Workload | Game CPU, % of one core | Median GPU time per viewport draw | Godot video memory | Firefox updates/s | Island time elapsed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mostly idle, island running | 70.5% | 1.192 ms | 445 MiB | 22.0 | 4.01 s |
| Mostly idle, Focus | 5.2% | 0.039 ms | 281 MiB | 9.7 | 0 s |
| Scrolling Firefox, Focus | 45.2% | 0.055 ms | 281 MiB | 159.6 | 0 s |
| Scrolling Firefox, island running | 75.9% | 1.221 ms | 445 MiB | 147.6 | 4.01 s |

With mostly idle apps, Focus polled input at 160 updates per second and drew about ten frames per second. Continuous scrolling produced 159.9 viewport draws per second. Firefox updates count new frames in the running game's Wayland bridge. The test did not sample physical scanout, RDP presentation, input-to-photon latency or total system GPU utilization. These short samples describe this machine and workload.

CPU is measured from the game process, including its in-process Wayland servers. Application processes are separate. Godot reports its own rendering allocations. Resident process memory stayed close to 3.2 GiB in both modes because the island's assets stay loaded. The [standalone compositor check](../platform/linux/compositor/README.md#visible-and-covered-displays) isolates callback pacing from game rendering.

To reproduce, run `bash scripts/launch/linux.sh --test-shortcuts --work-ultra` on the Linux machine with the regular player closed. The test creates a disposable island and app profiles. Look for `FOCUS_DISPLAY`, `FOCUS_SAMPLE` and the final check count. The same suite without `--work-ultra` uses default graphics settings.
