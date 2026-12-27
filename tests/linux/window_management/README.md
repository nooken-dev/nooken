# Testing Nooken windows

Start in the repository root. The [Rust crate](../../../platform/window-manager/README.md) owns layout, input and motion. The [Linux compositor](../../../platform/linux/compositor/README.md) hosts the Wayland and X11 applications. The tests below cover both boundaries and the rendered game.

## Native checks

Use the [Linux build prerequisites](../../../docs/Linux.md#build-on-linux), Rust 1.94, GTK 3 with PyGObject for `/usr/bin/python3`, Xwayland, wayland-utils and dbus-run-session. The first compositor build downloads and verifies the pinned dependencies.

```bash
cargo run --locked --manifest-path scripts/rust-checks/Cargo.toml -- --check
cargo test --locked --manifest-path scripts/rust-checks/Cargo.toml
cargo test --manifest-path platform/window-manager/Cargo.toml --locked
cargo test --manifest-path platform/linux/desktop/outputs/Cargo.toml --locked
dbus-run-session -- make -C platform/linux/compositor check WINDOW_TEST_ARGS=--x11 CLIPBOARD_TEST_ARGS=--x11
dbus-run-session -- /usr/bin/python3 tests/linux/compositor/test_wayland.py
dbus-run-session -- /usr/bin/python3 tests/linux/compositor/test_xwayland.py
python3 -m unittest tests.linux.test_window_benchmark
```

The [CI workflow](../../../.github/workflows/window-management.yml) runs the pinned [bclippy](../../../scripts/rust-checks/Cargo.toml) name check for all four window management crates and verifies the bridges' combined rustfmt and bclippy padding. It also runs rustfmt and Clippy on the window management crates, tests the software-only configuration and exercises the screen sharing helper.

## Rendered game

Use the patched [Godot 4.8 engine](../../../platform/linux/build-godot.sh), a Wayland desktop, Vulkan, FFmpeg, Galculator, Mousepad and the [player Firefox launcher](../../../platform/linux/install-browser.sh). Use an empty output directory for each run. The runners give clients a disposable home, island, browser profile and session bus. They remove WSL clipboard integration from the game environment. The game opens a real window, so use a dedicated test session for uninterrupted input.

```bash
export GODOT="$HOME/.cache/puffin/wayland-engine/godot-4.8"
qa=$(mktemp -d)
export NOOKEN_PLAYER_BUILD="$qa/build" NOOKEN_STAGE_QA=1 NOOKEN_QA_PROFILES="$qa/profiles"
mkdir -p "$NOOKEN_QA_PROFILES"
XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state" \
  bash scripts/launch/linux.sh --prepare

player=(--build "$qa/build" --godot "$GODOT")
python3 tests/linux/wayland_shutdown.py --godot "$GODOT" --out "$qa/shutdown" --runs 20
python3 tests/linux/window_management_suites.py "${player[@]}" --out "$qa/suites" --verbose
python3 tests/linux/window_management.py "${player[@]}" --out "$qa/normal" --fullscreen
for mode in reduced instant zero; do
  python3 tests/linux/window_management.py "${player[@]}" --motion "$mode" --fullscreen --out "$qa/$mode"
done
```

The shutdown probe repeatedly launches a small rendered project on two private Sway outputs. It closes during fullscreen changes with zero to four extra frames. Some runs also leave low-priority engine tasks queued. Each process must print its final message and exit successfully within 20 seconds. A hang after that message fails the run. Install Sway and wtype for this test. Pass `--drm-device /dev/dri/renderD128` for GLES2 on a suitable render node.

The suite runner exercises native window placement and fullscreen requests, desktop geometry, tiled and floating layouts, Dwindle, shortcuts, Niri, managed clients, the visor, screen layout and spatial gestures. Repeat `--suite` to run a selection. Use `--screenshots` for viewport captures. The runner records every result in `results.json`, continues after a failed suite and exits unsuccessfully if any failed.

The scenario opens four [GTK viewers](gallery.py) with packaged artwork. It checks window positions, animation samples, clicks and keyboard delivery. A compositor mismatch, missing transitions, errors, leaked objects or a missing success summary fail the run. Use `--host-size` for a window sized by the host tiler. If Godot reports a leak at shutdown, rerun with `--verbose` to record the resource names in `game.log`. The [launcher](../../../scripts/launch/linux.sh) also has targeted browser, picker, cursor and Work Focus checks through `--test-apps`, `--test-files`, `--test-surfaces`, `--test-cursor`, `--test-focus`, `--test-share` and `--test-pacing`. Pacing exercises composited frames. Under WSLg with Dozen it also checks direct presentation and overlay handoff.

### Private application sessions

Install Sway, swaymsg and wtype to give each rendered test a private Wayland output and keyboard. Use `--drm-device /dev/dri/renderD128` with a render node available on the test machine if Vulkan needs a hardware-backed Sway output. Without that option the private display uses Pixman.

```bash
python3 tests/linux/window_management_suites.py "${player[@]}" --private --with-apps --out "$qa/extended"
python3 tests/linux/window_management_suites.py "${player[@]}" --suite focus --suite surfaces --suite pacing --out "$qa/apps"
python3 tests/linux/window_management_suites.py "${player[@]}" --private --suite managed_windows --out "$qa/close"
```

The managed windows suite finishes by minimizing and restoring ten real clients, then closing them together. Each restored frame must be shared by its feed, desktop view and island screen. After the clients confirm closure, all three owners must release the frame and each slot must still report its original token and final state. The test uses weak references to catch any remaining texture owners. On Windows, `node tests/run-windows.mjs window_close` exercises the same lifecycle with local frames, including a modal dialog, slot reuse and detached clients.

The extended run adds battery and dock checks, workers, visitor attention, Work Focus, file pickers, the Launcher, workspace and profile switching, cursor and popup input, drag and drop, inter-app transfers, installed applications, screen sharing and browser pacing. On native Linux it also runs the shortcut editor twice to check saved bindings. The launcher does not support that editor on WSLg. Launcher suites always use private outputs.

Install the player packages for the selected suites, including Firefox, Foot and T3 Code for workspace and profile checks. The runner exposes the package launchers to temporary homes and disables live coding-agent calls. The launcher uses staged QA scripts, so rerun `--prepare` when those scripts change. The runner rejects a stale staged script. Use the base revision’s own launcher and scripts to run application suites against an earlier build, or select individual core suites with `--reference` for wlroots.

### Typing and desktop load

Use a separate build with the test-only glyph counter. Install Google Chrome, Firefox, Mousepad and FFmpeg for the three cases below. These optional workloads run on private 1920 × 1080 outputs. Select them explicitly even when using `--with-apps`.

```bash
NOOKEN_PLAYER_BUILD="$qa/input" XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" \
  XDG_STATE_HOME="$qa/state" bash scripts/launch/linux.sh --prepare --with-typing
python3 tests/linux/window_management_suites.py --build "$qa/input" --godot "$GODOT" \
  --suite typing-chrome --suite typing-firefox --suite desktop-load --out "$qa/typing"
```

Both browser checks count the glyphs painted after injected input. The [mixed workload](../../../docs/LinuxPerformance.md#mixed-desktop-latency) also checks focus, clipboard transfers, Super-drag, corner resizing and switching from the visor to the desktop. Inspect the `DESKTOP_LOAD` records in `desktop-load.log` for timing samples and the expected and delivered buffer sizes.

## Multiple monitors and evidence

Run the output watcher on two private Sway displays with GTK 3, PyGObject, Sway, swaymsg and swaybg. This test runs on Linux or WSL without an active desktop. It loads the companion rules from the installed desktop configuration. It checks that Nooken, Landside and Puffin Bay companion windows reach their named display, unrelated apps stay in place, and the island recovers when a display sleeps or disconnects.

```bash
cargo build --locked --manifest-path platform/linux/desktop/outputs/Cargo.toml
/usr/bin/python3 -I tests/linux/test_sway_outputs.py platform/linux/desktop/outputs/target/debug/nooken-outputs
```

On a native Linux machine, install Sway, swaymsg and wtype. The game enables dedicated output controls only on native Linux. Use the private application suites above on WSL. The display runner starts private headless outputs with different sizes and its own keyboard. It checks the game and companion windows, negative coordinates, output removal, keyboard focus across monitors and recovery. Pass `--drm-device /dev/dri/renderD128` to use GLES2 for Sway on a suitable device. The game renders with Vulkan in either case.

```bash
python3 tests/linux/window_displays.py "${player[@]}" --measure --out "$qa/outputs"
python3 tests/linux/window_displays.py "${player[@]}" --video --out "$qa/companion-video"
python3 tests/linux/window_displays.py "${player[@]}" --sizes 1920x1080 2560x1440 --out "$qa/native-sizes"
python3 tests/linux/window_management.py "${player[@]}" --fullscreen --cycle-displays --out "$qa/crossing"
python3 tests/linux/window_management.py "${player[@]}" --fullscreen --cycle-displays --video --out "$qa/evidence"
```

The first command measures one and two displays at the same game resolution. The second uses grim and FFmpeg to record both private outputs in `window-displays.mp4`. Watch two real clients share a companion. The scenario drives a modifier resize and two snap gestures, switches focus and workspaces, expands and restores a window and drags it onto the main display. It sends the same client back to the companion and verifies that it recovers when the companion disconnects. A black region shows the unavailable output until it reconnects.

The third command repeats the disconnect and recovery checks using two private outputs at the requested pixel sizes. Reverse the sizes to exercise the opposite resolution change. The default sizes are 1440 × 900 and 1280 × 800. The recordings need an even combined width and height.

The last two commands move only the game across the physical outputs and back. The report includes each transfer's time to the new screen and resolution, the number of intermediate windowed frames, and the pixel the client received. Use `--require-direct-move` with `--cycle-displays` on a host that supports moving fullscreen surfaces directly. Use the default mode to test the older engine path. The video pass produces `window-management.mp4` from game viewport images. It never captures the login desktop. Keep the recording separate from timing runs because frame readback costs time.

### Present both private outputs on Hyprland

For a physical two-screen run, use a Hyprland session with two unrotated scale-1 monitors. Open an empty numbered workspace on each. Run the command from another session with access to this user's Wayland socket and Hyprland instance. The runner uses Hyprland's Lua dispatchers, verified on 0.57.2. Give `--drm-device` the render node for Sway on this machine.

```bash
python3 tests/linux/window_displays.py "${player[@]}" --hyprland --drm-device /dev/dri/renderD128 --out "$qa/hosted"
```

Each physical monitor presents a fullscreen Sway window at its native size. The runner checks ownership before placing these windows and tracks replacements after a disconnect. It verifies the original physical layout and workspaces when the run finishes. The game, keyboard driver, output manager and optional `--video` recorder use only the two private sockets. The power, arrangement and disconnect tests apply to the nested outputs. Leave off `--hyprland` for unattended headless runs. Use `--cycle-displays` above to test direct fullscreen transfers on the login compositor.

## Paired measurements

See the [baseline and Rust results](../../../docs/LinuxPerformance.md#window-manager-measurements) for the layout, compositor, motion and physical monitor workloads.

Set `before` to a second prepared build from the wlroots revision with the same assets and QA staging. Keep both builds unchanged. Use the same engine, host settings and display layout throughout. The native workload draws animated 960 × 540 GTK clients. The fullscreen workload uses fresh game processes on the specified zero-based outputs.

```bash
pair=(--before "$before" --after "$qa/build")
python3 tests/linux/window_layout_benchmark.py "${pair[@]}" --godot "$GODOT" --out "$qa/layouts"
python3 tests/linux/window_benchmark.py "${pair[@]}" --counts 1 3 10 --hz 60 144 --runs 6 --seconds 8 --out "$qa/gtk"
python3 tests/linux/window_benchmark.py "${pair[@]}" --godot "$GODOT" --screens 0 1 --runs 4 --out "$qa/fullscreen"
python3 tests/linux/window_benchmark.py "${pair[@]}" --godot "$GODOT" --screens 0 1 --cycle-displays --runs 4 --out "$qa/transfers"
```

Compare median values and ranges across alternating pairs. CPU percentages measure compositor process time relative to one core. Changed-poll durations measure the host call that produced a new client frame. Game intervals measure draws and include animation work. Neither measurement establishes physical scanout or input-to-photon latency. Retain the raw samples and hashes in the output directories when investigating an outlier.
