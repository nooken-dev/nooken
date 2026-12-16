# Meridian on two GPUs

**Keep the interactive Linux desktop in Godot for the next iteration.** The integrated Radeon ran the 3840 × 1600 walking test at 61.9 engine FPS in Meridian and 33.5 in the existing game. Matching the number of shaded 3D pixels brought Meridian to 57.8. The existing Rust bridge, desktop clients, cursor and clipboard all work here. The Windows Unreal project answers a narrower question about rendering the same art. Its static scene leaves the costs of animation, the desktop and presentation unmeasured.

[godot.csv](godot.csv) and [unreal.csv](unreal.csv) contain the individual lab observations. Each table value is the median of the same statistic across three runs. Lower frame times are better. The p95 column is the interval within which 95% of measured frames arrived in a run.

## Live launch on WSLg

The [first 27 once-per-second project FPS samples](wslg.csv) from `Play Meridian.cmd --fps` all reported 160. This was a normal window on the Windows development machine, with the RTX 5090, a 160 Hz WSLg display, the default display-rate cap, High quality and the landscape at native 1600 × 940. The player runs in Linux. These counts cover the initial scene, without a scripted client workload. WSLg reported no FIFO protocol and the driver warned about the initial V-Sync setting. A stable engine counter cannot confirm how evenly Windows presents frames to the panel.

## Walking with the desktop available

The computer used for both studies has an integrated **AMD Radeon(TM) Graphics** adapter and an **NVIDIA GeForce RTX 5090**. Every row except High uses the Radeon in this table and the next one. These measurements do not cover AEON's Intel graphics.

| Build and preset | Window | 3D scale | Engine FPS | Frame p95 ms | GPU p50 ms | CPU cores |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Puffin Bay · Light | 1600 × 940 | 93.9% | 38.4 | 27.82 | 21.47 | 0.11 |
| Meridian · matched pixels | 1600 × 940 | 93.9% | 83.6 | 13.10 | 9.15 | 0.11 |
| Meridian · Economy | 1600 × 940 | 100.0% | 79.8 | 13.84 | 9.72 | 0.11 |
| Economy · blue hour | 1600 × 940 | 100.0% | 78.1 | 14.13 | 9.97 | 0.11 |
| Meridian · High | 1600 × 940 | 100.0% | 673.2 | 1.83 | 0.20 | 0.73 |
| Puffin Bay · Light | 3840 × 1600 | 46.5% | 33.5 | 31.11 | 21.88 | 0.12 |
| Meridian · matched pixels | 3840 × 1600 | 46.5% | 57.8 | 18.92 | 11.26 | 0.13 |
| Meridian · Economy | 3840 × 1600 | 42.7% | 61.9 | 17.44 | 10.27 | 0.13 |
| Economy · blue hour | 3840 × 1600 | 42.7% | 60.2 | 17.99 | 10.57 | 0.14 |
| Meridian · High | 3840 × 1600 | 100.0% | 357.6 | 3.25 | 0.46 | 0.64 |

Both games used Godot 4.8 on the PuffinBay WSL2 distribution. Each run created a private headless Weston display with the Pixman renderer. The Godot clients used Vulkan through Mesa Dozen on D3D12. The display advertised 60 Hz. Godot used mailbox presentation and the walking test ran without a frame limit. These are engine draws per second. The counts can exceed display refresh. The test does not measure monitor scanout, mouse latency or typing latency. Dozen reports a non-conformant Vulkan implementation in this environment.

The control copied the existing Linux runtime at `a4e892e` into a disposable directory, selected Light and used its own six-second walking path. Meridian used a six-second forward and backward walk with a small camera sweep. The control uses Forward+ and Meridian uses Mobile. Scene contents, route and gameplay systems differ, so this comparison cannot isolate a renderer change.

Scale applies to each dimension of the landscape. The matched runs target 1,327,104 3D pixels, the same budget as Light. Economy keeps 1600 × 940 native and budgets about 1.12 million landscape pixels at 3840 × 1600. The UI and flat application windows stay at their own pixel resolution. High uses 4× MSAA, Balanced uses 2×, and Economy retains FXAA and sun shadows with no MSAA.

GPU times come from Godot's viewport timer. That timer excludes some driver, upload and presentation work. CPU cores are process user and system time from `/proc/self/stat` divided by elapsed time. One core means one logical CPU occupied for the full interval. The measurements exclude separate applications and the external compositor. The largest gain here is reduced GPU time. Absolute CPU use while walking is similar to the original on this machine. At 3840 × 1600, estimated process CPU time per rendered frame went from 3.6 ms to 2.1 ms. This estimate divides the CPU used in each run by its frame count.

## Working with applications

| Preset | Window | Workload | Engine FPS | Chrome updates/s | Frame p95 ms | GPU p50 ms | CPU cores |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| Economy | 1600 × 940 | One Chrome window | 101.3 | 59.9 | 10.70 | 6.72 | 0.16 |
| Economy | 1600 × 940 | Chrome in Focus | 60.8 | 60.5 | 18.09 | 0.86 | 0.16 |
| Economy | 1600 × 940 | Chrome + editor tiled | 62.0 | 60.5 | 18.10 | 0.97 | 0.17 |
| Economy · blue hour | 1600 × 940 | One Chrome window | 98.6 | 59.9 | 11.07 | 6.91 | 0.16 |
| High | 1600 × 940 | One Chrome window | 614.1 | 60.2 | 2.35 | 0.16 | 0.77 |
| High | 1600 × 940 | Chrome in Focus | 60.5 | 60.2 | 17.90 | 0.05 | 0.23 |
| High | 1600 × 940 | Chrome + editor tiled | 61.7 | 60.2 | 17.99 | 0.06 | 0.24 |
| Economy | 3840 × 1600 | One Chrome window | 67.4 | 59.1 | 16.18 | 8.12 | 0.17 |
| Economy | 3840 × 1600 | Chrome in Focus | 60.5 | 60.0 | 18.06 | 2.40 | 0.20 |
| Economy | 3840 × 1600 | Chrome + editor tiled | 61.8 | 60.1 | 18.02 | 2.38 | 0.21 |
| Economy · blue hour | 3840 × 1600 | One Chrome window | 65.6 | 57.3 | 16.68 | 8.38 | 0.18 |
| High | 3840 × 1600 | One Chrome window | 337.5 | 60.0 | 3.79 | 0.32 | 0.70 |
| High | 3840 × 1600 | Chrome in Focus | 60.2 | 60.0 | 17.64 | 0.06 | 0.28 |
| High | 3840 × 1600 | Chrome + editor tiled | 61.9 | 60.3 | 17.30 | 0.07 | 0.29 |

A real Linux Chrome window animates the panorama on an offline test page with `requestAnimationFrame`. The host counts delivered client frames separately from Godot draws. The first state leaves the world visible around the window, the second selects Focus, and the third tiles a real Mousepad editor alongside Chrome. The harness waits for committed app textures and samples each state for six seconds. A static app can deliver zero new frames while remaining responsive.

On the Radeon at 3840 × 1600, Chrome delivered **59.1** updates/s over the landscape and **60.0** in Focus. A 60 FPS average still allows slower individual frames. The nested compositor uses shared memory and GPU texture uploads, including damage regions when supported. Desktop clients can have their own refresh limits.

### Decisions that mattered

- The terrain is divided into cullable sections. Foliage, wildflowers and birds move in shaders. Blue hour groups the fireflies and lights in one draw. Water reflections use the bridge geometry analytically, without rendering the world through a second camera.
- Opaque canvas windows write a smaller, conservative rectangle into the 3D depth buffer first. The GPU can skip shaded pixels behind each client. FXAA and upscaling keep a margin at every edge. A dedicated test paints these rectangles magenta and checks for exposed samples after moving and resizing two overlapping windows.
- Economy uses a shared set of cypress and fern silhouettes in the shadow map. Visible plants keep their complete geometry. Panel shadows no longer fill the center of a panel twice.
- A maximized client or a tiled layout occupying at least 91.5% of the work area suspends the 3D view. Focus also mutes the game. Application input and frame updates continue. A two-worker pool limits thread wakeups. Normal play follows the display rate and drops to 24 FPS out of focus.

## Unreal Engine 5.9 on Windows

| Adapter | Offscreen size | Draws/s | Tick p50 ms | Tick p95 ms | Maximum ms |
| --- | --- | ---: | ---: | ---: | ---: |
| Radeon | 1600 × 940 | 105.1 | 9.12 | 26.57 | 81.56 |
| Radeon | 3840 × 1600 | 49.6 | 19.62 | 58.90 | 175.64 |
| RTX 5090 | 1600 × 940 | 1230.3 | 0.81 | 1.10 | 6.83 |
| RTX 5090 | 3840 × 1600 | 1035.5 | 0.91 | 1.56 | 7.03 |

The Windows probe sweeps a camera through the exported daylight scene. It runs D3D11 forward shading with 2× MSAA. The painted sky replaces the fallback dome. The loaded world has 1,119,641 vertices and 1,381,105 triangles in 20 batches. The importer read all 199 meshes. The test warmed up for 360 draws and verified 2,400 subsequent viewport submissions per sample, draining the GPU at both timing boundaries. Capture and PNG encoding happen afterwards. Percentiles describe game-thread tick intervals. A GPU drain can increase the last interval.

The static scene has baked colors, fixed water and lighting, no interactive desktop, and no display synchronization. Its offscreen rate cannot predict performance for a complete desktop. The Radeon showed long tick intervals at ultrawide resolution. Before migrating engines, port one animated character and two real client surfaces, then measure the same operating system, resolution, frame pacing, text clarity and input path on each engine.

## Repeat the tests

Use the [setup instructions](../README.md) first. In Linux, run the following from `experiments/meridian`. Set the adapter indices for your system. The control needs an imported Puffin Bay Linux runtime in its normal cache. Use `COMPARE=0` to omit it. You can set either GPU index to `skip` to test the other one alone. Start with a fresh output directory.

```sh
./tools/check.sh
out=$(mktemp -d)
INTEGRATED_GPU=1 DISCRETE_GPU=0 EVENING=1 ROUNDS=3 ./tools/measure.sh "$out"
python3 tools/results.py "$out"
```

The final private-display checks passed all 101 app and UI checks at 1280 × 720, 1600 × 940 and 3840 × 1600. They include Chrome theme changes, text entry, the numeric keypad, cross-app paste, detached browser windows, a file chooser, an unsaved-document dialog and interaction on a rotated screen. The workspace suite passed 33 checks with independent Chrome storage and nine regular clients plus a dialog. The route passed 33 checks including stations, bridge railings and the crossing. Asset checks covered 864 planted-foot samples, 112 camera rays, 14 paths, canopy bounds and 75 workbench checks.

See the [Windows setup](../unreal/README.md) for the engine and build prerequisites. From its prepared `unreal` folder in PowerShell, run

```powershell
.\Tools\Test-Meridian.ps1
.\Tools\Measure-Meridian.ps1 -Adapters @(0,1)
```

The controls test verified translation, turning, right-drag and camera reset. The calibration fixture covers camera projection, color, face winding and malformed indices. Raw logs, test profiles and intermediate captures remain local. The tracked screenshots use disposable clients and sample text.
