# Idle rendering on the Razer Blade

## Indoors

Idle GPU power fell by **58.0 W (65.5%)**. Puffin Bay now keeps the last presented room frame between viewport draws when the camera and player settle. Breathing continues at 30 draws per second. Input and simulation run between draws, and interaction restores the normal frame rate. The graphics preset and render resolution stay the same.

| Razer workload | Measurement | Before | After |
| --- | --- | ---: | ---: |
| Idle in cottage | GPU busy | 62.6% | 30.2% |
| Idle in cottage | GPU power | 88.6 W | 30.5 W |
| Idle in cottage | Main viewport draws per second | 144.0 | 30.0 |
| Idle in cottage | Game updates per second | 144.0 | 60.0 |
| Walking in cottage | Draws per second | 144.0 | 144.0 |
| Walking in cottage | 95th-percentile draw interval | 7.79 ms | 7.77 ms |
| Walking in cottage | GPU power | 88.2 W | 88.5 W |

### Indoor test conditions

The reference was `41c8a3f`. The candidate applied the room pacing change to the same release. Both used the Razer Blade’s RTX 2080 Max-Q, Godot 4.8 Forward+, native Wayland with VSync, and the physical 1920 × 1080 display at 144 Hz. Both used Ultra, a 78% 3D render scale, 4× MSAA, and 16 shadow samples. The game ran alone on AC power, with a separate save for each run.

Each revision ran the idle and walking cases twice in alternating order by pair. Each case measured 22 seconds after warming the scene. Draw counts and timings come from Godot viewport draw callbacks. The GPU figures average the two runs using `nvidia-smi` samples within each measuring window. The figures describe the NVIDIA adapter. Battery runtime and whole-system power were outside the measurement.

Use [the performance runner](../scripts/performance/run.sh) with `PUFFIN_PERF_CASES=room_idle_ultra,room_ultra`, `PUFFIN_PERF_SECONDS=22`, `PUFFIN_PERF_VSYNC=1`, and `--render-thread separate`. Use `PUFFIN_PERF_GATE` to hold each run while applying the same `[world.lighting]` overrides to its `qa.toml`. The Razer’s native Wayland FIFO launch mode is documented in [Linux performance](LinuxPerformance.md#high-on-discrete-linux-gpus).

## Outdoors

After two seconds with the player and camera still, the outdoor viewport draws at up to 48 FPS. Water, weather, and wildlife keep animating and the game goes back to its usual draw rate on input, during movement, and as the camera moves. This reduced idle GPU power by **42.0 W (47.8%)** in the outdoor test.

| Razer workload | Measurement | Before | After |
| --- | --- | ---: | ---: |
| Idle outdoors | GPU busy | 84.4% | 37.5% |
| Idle outdoors | GPU power | 87.9 W | 45.9 W |
| Idle outdoors | Main viewport draws per second | 143.1 | 48.0 |
| Idle outdoors | Game updates per second | 142.8 | 96.0 |
| Walking outdoors | Draws per second | 129.3 | 132.3 |
| Walking outdoors | 95th-percentile draw interval | 10.97 ms | 11.32 ms |

The outdoor reference was `59bde21`. Both revisions used the Razer setup above on AC power. Each revision ran two 16-second samples of each workload after warming up, alternating the stationary and walking cases. The table averages the two samples. The rendered game test also covered rainfall, camera motion, the transition into a room, and independently disabling outdoor pacing.

To repeat the outdoor test, use `PUFFIN_PERF_CASES=outdoor_idle_ultra,fresh_ultra,outdoor_idle_ultra,fresh_ultra` and `PUFFIN_PERF_SECONDS=16` with the same graphics and VSync settings.

## WSLg with VSync

Godot’s emulated Wayland VSync waits for a compositor callback after each frame. Skipping viewport draws made the visible game stall while waiting for those callbacks. The game now limits the frame rate on this path and submits a frame on every iteration. Movement restores the normal frame limit.

In an isolated WSLg run at 1600 × 960 with Balanced graphics and VSync, outdoor idle rendering went from **12.9 to 48.0 draws per second**, and indoor idle rendering went from **12.1 to 30.0**. These are Godot draw counts.
