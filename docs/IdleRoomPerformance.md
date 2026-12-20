# Idle room rendering on the Razer Blade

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

## Test conditions

The reference was `41c8a3f`. The candidate applied the room pacing change to the same release. Both used the Razer Blade’s RTX 2080 Max-Q, Godot 4.8 Forward+, native Wayland with VSync, and the physical 1920 × 1080 display at 144 Hz. Both used Ultra, a 78% 3D render scale, 4× MSAA, and 16 shadow samples. The game ran alone on AC power, with a separate save for each run.

Each revision ran the idle and walking cases twice in alternating order by pair. Each case measured 22 seconds after warming the scene. Draw counts and timings come from Godot viewport draw callbacks. The GPU figures average the two runs using `nvidia-smi` samples within each measuring window. The figures describe the NVIDIA adapter. Battery runtime and whole-system power were outside the measurement.

Use [the performance runner](../tools/performance/run.sh) with `PUFFIN_PERF_CASES=room_idle_ultra,room_ultra`, `PUFFIN_PERF_SECONDS=22`, `PUFFIN_PERF_VSYNC=1`, and `--render-thread separate`. Use `PUFFIN_PERF_GATE` to hold each run while applying the same `[world.lighting]` overrides to its `qa.toml`. The Razer’s native Wayland FIFO launch mode is documented in [Linux performance](LinuxPerformance.md#high-on-discrete-linux-gpus).
