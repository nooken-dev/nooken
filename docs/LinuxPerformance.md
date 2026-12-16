# Running the Linux player at high refresh

Use `bash linux/run.sh` from a [Linux checkout](Linux.md#build-on-linux). The island, Rust extension, compositor and applications all run on Linux. A regular Linux Wayland desktop uses its system Vulkan driver. [Play.cmd](../Play.cmd) and [Desktop.cmd](../Desktop.cmd) use Windows applications on Windows. The [split presenter](HighRefresh.md) is a separate development experiment. Neither native launcher requires it.

## On the PuffinBay development machine

Start [Wayland.cmd](../Wayland.cmd), or run this from PowerShell for the local agent interface.

```powershell
wsl.exe -d PuffinBay -u puffin --cd /home/puffin/code/GameOS --exec /bin/bash linux/run.sh --mcp
```

Keep the source, Cargo targets, imports and Linux native libraries in the Linux filesystem. **F8** opens apps and **V** shows their 3D screens. **F9** reports game and application update rates separately. A static window may have no updates.

For this RTX 5090 machine, use the existing 1600 × 960 window, Ultra and **VSync off**. On Dozen this selects mailbox presentation, which can discard a superseded frame. The other presentation modes and saved quality settings are unchanged.

### WSLg setup

1. Check the actual refresh rate in Windows display settings and `wayland-info` in Linux. This monitor runs at 160 Hz. Use the rate appropriate to your hardware.
2. For Store WSL, merge the following entry into `%USERPROFILE%\.wslgconfig` under the existing section if present. It affects all WSLg sessions of that Windows user. [Microsoft documents the setting](https://github.com/microsoft/wslg/wiki/Controlling-WSLg-frame-rate) and [configuration file locations](https://github.com/microsoft/wslg/wiki/WSLg-Configuration-Options-for-Debugging).

```ini
[system-distro-env]
WESTON_RDP_MONITOR_REFRESH_RATE=160
```

3. **Save work in all distributions** before running `wsl.exe --shutdown` in PowerShell. It ends all WSL sessions. After restarting, confirm `wayland-info | grep refresh` in Linux. On this installation the measured Wayland mode is 3840 × 1600 at 160.000 Hz. Remove just that entry and repeat the restart to restore the default.
4. With the game closed, follow the [WSLg prerequisites](Linux.md#wslg-graphics) and run `bash linux/build-dzn.sh` from the Linux checkout. Rebuild after an update to either patch. Check the startup log for Forward+ and the intended GPU. `PUFFIN_RENDERER=system` bypasses the private driver, and `PUFFIN_RENDERER=gl` uses the OpenGL fallback.

### What changed

In the High walk, two Vulkan buffer clears wrote 1,440,000 and 15,840,000 bytes per frame. [The private Dozen patch](../linux/dzn-wsl-uploads.patch) fills zeros from an immutable 2 MiB GPU copy source, using the original destination offsets and lengths. It also reuses at most one normal 4 MiB upload allocation per reset command buffer. Explicit release and destruction free it. Nonzero fills use the existing implementation. There is no new background presentation thread. WSLg still uses shared memory for presentation here, so GPU synchronization and a CPU copy remain.

This experimental Mesa build lives in the Linux user's cache. The launcher selects it only for the WSLg game process. Native Linux and Windows rendering, shadow resolution, lighting, anti-aliasing and render size are unchanged.

## Measurements on 16 December 2026

Godot 4.8, Ubuntu 24.04.5 under WSL2, WSLg 1.0.79, Windows 11 Pro, RTX 5090. The [walking test](../island/qa/high_refresh.gd) sends the same movement inputs to an isolated island, then repeats with Galculator, animated GTK Fishbowl and Mousepad on visible screens. The first two runs used six seconds per scene. The following rows used 30 seconds each. The p95 column is the three-app frame interval. [Recorded data](../evidence/desktop/linux-refresh.json) includes counts, distributions and the runs with additional instrumentation.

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
- The standalone [Windows timing check](../tools/desktop/WSLgCadence.cpp) counted WSLg window frames using Windows Graphics Capture. Two Ultra mailbox runs with three apps recorded 150.3 and 149.9 updates per second, with game rates of 161.4 and 159.0 FPS. VSync recorded 139.3 updates per second. Median capture interval was 6.25 ms and p95 was 12.5 ms. Capture can add overhead. These samples cannot prove physical scanout, count unique images or measure input latency.
- An independent Ubuntu 24.04 guest under nested QEMU/KVM reported a 160 Hz virtual display and VirGL on the RTX 5090 through D3D12. With OpenGL Compatibility and dummy audio, it reached 39.2 FPS with three apps under VSync and 40.7 unlocked. That path used virtual graphics and WSLg for the host display. It had no PCI passthrough. The guest was retired after the comparison. Bare-metal Linux remains unmeasured.

### Repeat the checks

```sh
bash linux/run.sh --walk --walk-long
bash linux/run.sh --walk --walk-long --walk-ultra --walk-unlocked
bash linux/run.sh --test-wayland
bash linux/run.sh --test-windows
bash linux/run.sh --test-workspace
```

For the private driver check, install the Vulkan development headers in Linux and run the following from the checkout. It checks guard regions, partial and whole clears, nonzero patterns and 18 reset cycles on every enumerated adapter. Both the RTX 5090 and the integrated Radeon passed.

```sh
dzn="${XDG_CACHE_HOME:-$HOME/.cache}/puffin/dzn"
cc -std=c11 -Wall -Wextra -Werror -O2 linux/qa/dzn_uploads.c -o "$dzn/test-uploads" -lvulkan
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
