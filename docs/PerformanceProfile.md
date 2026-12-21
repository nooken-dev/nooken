# Puffin Bay performance on the Razer Blade

With 34 residents moving on the furnished island, High rose from **74.8 to 97.9 FPS** and Ultra rose from **73.5 to 88.6 FPS**. The sustained Chrome workload went from **66.7 to 88.2 FPS**, while p95 frame time changed from **18.02 to 14.12 ms**. The starting island and the furnished island with the two usual residents showed similar frame times across both revisions.

## Matched runs

The reference is `7965ac4` and the optimization build is `0b15d58`. Both ran Godot 4.8 Forward+ at 1920 × 1080 on native Wayland under Omarchy and Sway, VSync off, on AC power. The Razer Blade has a Core i7-8750H, RTX 2080 Max-Q and a 144 Hz display. Crowded runs used 305 placed objects and 32 additional walking residents. The crew case used 16 structured agent sessions with the usual residents. Short samples took 8–12 seconds after warm-up. The Chrome comparison used 30 seconds on each revision. Rows with two runs use the median of the run results. A concurrent rollout ended the physical Wayland session. The 25-tab Chrome and cottage comparison rows were repeated using a separate 1920 × 1080 virtual Wayland output on the same Razer and GPUs.

| Razer workload | FPS before | FPS after | Frame p95 before | Frame p95 after | Matched runs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Starting island, Light | 143.9 | 143.9 | 7.49 ms | 7.53 ms | 1 |
| Starting island, Balanced | 143.9 | 143.9 | 7.46 ms | 7.44 ms | 1 |
| Starting island, High | 143.7 | 143.8 | 7.18 ms | 7.33 ms | 1 |
| Starting island, Ultra | 114.8 | 114.5 | 9.24 ms | 9.28 ms | 1 |
| 305 objects, High | 133.9 | 134.2 | 9.18 ms | 9.13 ms | 1 |
| 305 objects, Ultra | 106.4 | 106.3 | 9.66 ms | 9.66 ms | 1 |
| 34 residents, High | 74.8 | 97.9 | 14.19 ms | 11.26 ms | 2 |
| 34 residents, Ultra | 73.5 | 88.6 | 16.02 ms | 12.62 ms | 2 |
| 34 residents in rain, Ultra | 76.4 | 87.8 | 13.91 ms | 12.62 ms | 2 |
| 16 structured agent sessions, Ultra | 93.8 | 99.1 | 11.78 ms | 10.71 ms | 1 |
| Furnished island in Builder, Ultra | 141.0 | 134.5 | 7.33 ms | 8.91 ms | 1 |
| Cottage walk, Ultra | 142.4 | 143.4 | 7.46 ms | 7.63 ms | 1 |
| 34 residents and 25 Chrome tabs, Ultra | 66.7 | 88.2 | 18.02 ms | 14.12 ms | 1 |

The short native Builder samples had a higher p95 on the optimized build. The measured viewport CPU medians were 0.94 ms before and 0.91 ms after. GPU medians were 6.98 ms before and 7.17 ms after. The sample leaves the cause of the higher tail open.

| Hosted Chrome | App frames/s before | App frames/s after | Upload p95 before | Upload p95 after |
| --- | ---: | ---: | ---: | ---: |
| Live Ultra island | 31.4 | 31.7 | 2.35 ms | 2.42 ms |
| Work Focus | 58.1 | 57.1 | 5.35 ms | 5.08 ms |

Standalone Chrome used the laptop's Intel UHD 630 for WebGL while Godot used the RTX 2080. During the paired game samples the two local videos sustained about 58 frames per second each and the two WebGL scenes delivered at least 62 updates per second each. Two live YouTube embeds also played together during a separate online Ultra crowd run. Both reported playback in 16 one-second telemetry samples taken during the game run. The first network run lost playback near the start of the measurement and was repeated with the game already warmed. Hosted updates count actual app frames consumed by the game.

## Where the time went

| Measured area | Before | Change |
| --- | --- | --- |
| Resident avoidance | On the crowded Ultra walk, Courtesy took 3.76 ms per frame inclusive. Neighbour clearance accounted for 1.08 ms, and roughly 2,330 repeated actor-position reads accounted for another 0.54 ms across the frame. | Cache resident positions for the movement pass, refresh each position in simulation order, and skip segment clipping outside the existing clearance radius. |
| Character pose | The player and 34 residents spent 4.50 ms per frame in pose updates, including 1.76 ms in gait. Ground height queries accounted for 0.60 ms across the frame. | Cache rig nodes and terrain cells, combine transform writes, and skip inactive arm gestures and flat-ground tilt math. |
| Prop picking and interaction | Picking and nearby lookup rose from 0.54 ms combined on the starting island to 1.04 ms on the furnished island. | Group props spatially and run the existing hit tests on the relevant groups. Preserve selection order, live doors, mounted items and cutaways. |
| Ultra rendering | The crowded scene's largest GPU passes were opaque shading at 4.40 ms, the depth prepass at 1.99 ms, and shadow rendering at 1.07 ms. Depth of field added about 0.57 ms. | Both builds used the same graphics presets. In a separate diagnostic, lowering Ultra from 8× to 4× MSAA saved about 1.76 ms of GPU time while the CPU limited draw cadence. |

The per-function numbers are from a separate Godot script trace of the earlier `2310f92` diagnostic build. Timings include profiler overhead, and inclusive values can overlap. The paired frame measurements use `7965ac4` as their reference.

The fixes reuse the Rust collision bridge. The entire Stage movement wrapper, including native walking, took about 0.55 ms per crowded frame in the trace. The larger movement savings came from eliminating repeated scene-node reads and collision work. Ultra's remaining cost is concentrated in GPU render passes. Those measurements favor keeping the current division of work between scripts, Rust and rendering code.

## Correctness and repeatability

- The isolated headless sweep covered 25 suites, including both palette modes, navigation, building, seating, ecology, island saves, menus, plugins and agent arrivals. The placement fixture now reserves space for both objects mounted on the starter table.
- A deterministic replay matched all 9,216 object-query results. Average picking time in the local query loop fell from 138 to 8.7 µs, and nearby lookup fell from 112 to 7.5 µs. Motion replays matched positions and visibility for 600 frames with both residents alone and a mixed worker crowd. On the WSL CPU microbenchmarks, 34-resident movement fell from 1.16 to 0.55 ms and the 35-character flat-ground pose loop fell from 1.31 to 1.15 ms. These timings cover the functions under test.
- A terrain probe passed all 10 checks, including uncommitted paint, committed paths and bridge height, undo, redo, and travel between an island and room.
- Razer runs used separate QA saves and Chrome profiles, the same window dimensions and simulation route, and freshly started Godot processes. A Sway relaunch initially tiled one comparison at 960 × 1080. The repeated runs enforce the full window size and exclude samples that overlapped separate Razer graphics tests. The game FPS counts post-draw events and the GPU numbers come from Godot's viewport timer. The panel refresh rate was 144 Hz.
- The browser fixture uses two 960 × 540 WebGL game-like scenes, two looping 1920 × 1080 videos and 24 ordinary tabs. Browser heartbeats check that the games and videos advance during the sample. Hosted Chrome uses the private Wayland compositor and a separate four-tab workload.

Run the stress matrix against two imported Linux releases with [the performance runner](../scripts/performance/run.sh). Start [the browser fixture](../scripts/performance/browser_load.py) for browser contention and [the headless sweep](../scripts/performance/checks.sh) for regression coverage. The runner help describes the available cases and the separate GPU and script profiling flags.

The final release integrates the Tailscale pendant, desktop shortcut update, Christmas catalog and the separately developed cinematic Ultra preset. The matched timings above pin the two revisions so the performance changes can be measured with identical scene lighting. The final integration uses the Christmas-aware Rust bridge. Its rendered graphics suite passed all 29 checks on the Razer’s virtual Wayland output, covering the presets, Work Focus, cinematic lighting and the distance blur switch.

The combined `c8475e5` build also passed 107 seating checks and a separate 34-check rendered preferences replay. The broader Options walkthrough produced failures in guide app jumps and quit-dialog assertions on the virtual desktop. It was outside the paired frame comparisons.
