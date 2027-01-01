# Nooken tests

- [Art gym](art-gym/README.md) is a standalone Three.js debugger for characters, animation and objects. Run `npm ci --prefix tests/art-gym` and `npm run build --prefix tests/art-gym`, then open `target/art-gym/index.html` offline.
- [Art](assets/README.md) checks mesh geometry and [Blender exports](../assets/README.md#verify-a-change).
- [Game](game/) contains Godot suites and fixtures. Launchers stage them at `res://qa` in a QA project.
- [Linux](linux/) contains tests for Wayland, the compositor, the managed player and MCP.
- [Windows desktop](desktop/README.md) and [macOS](macos/) contain platform fixtures and window integration tests.
- [UI](ui/) contains tests for the offline reference preview and its capture tools.
- [Plugin fixtures](plugins/fixtures/) contain sample code for exercising the installed ZIP format.

To verify the [Linux dictation shortcuts](linux/shortcuts_portal.py), use a disposable user with a Nooken Sway login, `wtype` and a running desktop portal. Stop any dictation tools in that test account so their shortcuts are free. Register a temporary application ID for the portal, then test binding, press, release and cleanup.

```sh
(
  set -euC
  file="${XDG_DATA_HOME:-$HOME/.local/share}/applications/io.nooken.ShortcutsQA.desktop"
  mkdir -p "$(dirname "$file")"
  printf '[Desktop Entry]\nName=Nooken QA\nType=Application\nExec=/bin/true\n' > "$file"
  trap 'rm -f -- "$file"' EXIT
  NOOKEN_SHORTCUTS_QA=1 python3 tests/linux/shortcuts_portal.py
)
```

Run the game suites against a freshly prepared project with a disposable profile.

```sh
qa=$(mktemp -d)
export NOOKEN_PLAYER_BUILD="$qa/build" NOOKEN_STAGE_QA=1 NOOKEN_QA_PROFILES="$qa/profiles"
mkdir -p "$NOOKEN_QA_PROFILES"
export XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state"
bash scripts/launch/linux.sh --prepare
godot --headless --path "$qa/build/island" --audio-driver Dummy --script res://qa/plugins_test.gd
```

Run [Visual effects](game/graphics_lab_test.gd) in a rendered session to check Settings → Display & graphics → Visual effects, F7, live island input, all 23 effect controls and 36 tuning sliders, Compare, Reset and saved preferences. The suite also checks lamp and window emission, shoreline settings and reflection budgets. Run [graphics_effects](game/graphics_effects_test.gd) to check preference precedence, resource reuse, lighting transitions and mirror culling. The camera checks need a rendered session. Add `-- --capture-lab` to the first suite for screenshots. Use `-- --benchmark-lab` separately for an uncapped camera orbit on Low.

```sh
export NOOKEN_COMPOSITOR_LIBRARY="$qa/build/compositor/libnooken_wayland.so"
godot --path "$qa/build/island" --resolution 1280x720 --audio-driver Dummy \
  --rendering-method forward_plus --script res://qa/graphics_lab_test.gd -- --benchmark-lab
```

The benchmark measures the preset, the open panel, each available effect at 65% strength, all effects together at several render scales, and the reset preset. Compare runs on the same machine at the same window size. Each sample follows a warm-up and reports FPS, median and 95th-percentile frame times, median viewport GPU time in milliseconds and average visible draw calls. The first use of a shader can take longer.

Use `-- --benchmark-lab --shore` for a shorter run facing the sea on Low (250 frames per sample). Add `--high` for High (400 frames). This run isolates reflections, waves, ground and fog, then compares bloom off and on at the cottage after dark. The mirror line counts camera updates and the extra draws and primitives per reflected view. A capped mirror can update less often than the game.

For paired measurements of live editing, ordinary play and individual effects, see [Comparing visual effects builds](#comparing-visual-effects-builds).

Run `res://qa/plugin_catalog_test.gd` in the same isolated environment to check discovery, review, clipboard and link handling, and review of an external community listing. Add `-- --live-catalog` to query the public service and install Hermes Agent from the published ZIP. For a rendered desktop integration run, also pass `--desktop-requests`. At the three waiting messages, copy `nooken plugin install harbor-lens` and refocus the game, run the command in the matching managed environment, then open `nooken://install/harbor-lens`. Use a private desktop and a separate player home and data directory for this test.

The default catalog suite uses offline GitHub responses and the real ZIP reader. For live GitHub testing, set `NOOKEN_TEST_GITHUB_URL` to a trusted public plugin repository with a published ZIP and pass `-- --live-github`. The suite cancels a review, installs the ZIP in a disposable profile and enables it. This can contact any local service declared by the package. Set `NOOKEN_CATALOG_CAPTURE` to an existing folder outside the checkout for rendered screenshots.

The plugin suite installs a [Rust SDK guest](plugins/fixtures/qa/README.md) to exercise real Wasm commands, file previews, and effects. Run `res://qa/plugin_versions_test.gd` with a rendered window to verify the Plugin API and minimum game version in Settings, ZIP installation, terminal inspection, and profile reopen after game upgrades and rollbacks. The suite uses the packaged base version and simulates other base versions in its isolated process.

Use the [window management test guide](linux/window_management/README.md) for the Rust and Smithay checks, ten core game suites, the extended application tests, the four-app scenario, multi-monitor testing, evidence capture and paired comparisons. The [display runner](linux/window_displays.py) creates a private Sway session for `res://qa/displays_test.gd`. It moves a live client between outputs, checks keyboard focus with the pointer on the other monitor and simulates a disconnect.

Run `res://qa/neutral_ui_test.gd` to install Neutral UI through the ZIP picker, exercise routes in both appearances, check Paint control states and contrast, and verify approval and removal. For PNG captures at 1920 × 1080 and 1000 × 654, run with a rendered display and set `NOOKEN_NEUTRAL_CAPTURES` to an existing absolute output directory.

Set `NOOKEN_QA_MOON_PACKAGE` to the absolute path of the reviewed official `moon.zip`. Run `res://qa/moon_install_test.gd` for an offline catalog install, rejection of a modified copy, enabling and travel. Run `res://qa/moon_test.gd` for the full location suite. It checks rocket travel, two-way teleportation when Office is installed, lunar focus, comet directions, great circles, picking, dust, building, a cabin save and reload, reduced motion and disabling the extension. Use `-- --desktop-lab --capture-moon` for GPU captures, High and Cinematic orbits, and both appearances at 1920 × 1080 and 1000 × 654. Add `--bench` for flight timings and draw pipeline compilation counts without per-frame image capture. For the offline preview, run separately with `--fixed-fps 60` before the script and `-- --capture-moon --film` after it. The two JPEG sequences in `target/godot/` are the source for the outbound and return WebM clips. With Office staged, add `--office` after `--film` to record `moon-office-moon-*.jpg` and `moon-moon-office-*.jpg` for the two teleport clips. For the landing site loop, use `--fixed-fps 30` and `-- --capture-moon --film --comets`. The `moon-comets-*.jpg` sequence covers two passes.

Add `-- --rover-only` to check boarding, steering, collisions, parking, wheel tracks, dust and crossing into the highlands on a disposable Moon. In a rendered session, pass `--fixed-fps 30` before the script and `-- --capture-moon --film-highlands` after it to record the preview drive over lunar terrain. Use `-- --rover-only --capture-moon --film-rover` to capture the mounted view at the landing site.

With Office staged, run `res://qa/office_test.gd` and `res://qa/location_catalog_test.gd` in the same isolated setup. They exercise the teleport spell, reduced motion, both floors, walking, doors, elevators, customization, reloads and asset compatibility. A rendered Office run with `-- --capture-office` also writes both floor backgrounds and light and dark screen captures under the build’s `target/godot/`. The two lobby captures supply the offline guide’s Office backgrounds. Run `--fixed-fps 60` before the script and `-- --film-teleport` after it to record both directions. Encode the `teleport-{island-office,office-island}-*.jpg` sequences at 60 FPS for the matching `{island-office,office-island}-teleport.webm` clips in the offline preview.

With Office staged and `NOOKEN_QA_MOON_PACKAGE` set, run `res://qa/travel_profile.gd` in a rendered window. It clicks each of the six directed Travel routes on a fresh profile, then repeats the circuit twice. `TRAVEL_PROFILE` JSON lines contain the intervals between completed draws, time to arrival and draw-pipeline counts. Use the same renderer, resolution, quality, frame cap and VSync setting for both builds.

Run `res://qa/travel_test.gd` in a rendered window with Office staged and `NOOKEN_QA_MOON_PACKAGE` set to test the Travel directory, creating and renaming locations, switching between named offices and Moon bases, and restoring their rooms and furnishings after a restart. The suite also adds more location types to exercise search and scrolling in a 1000 × 654 window.

Build the Hermes ZIP with `python3 plugins/plugins/hermes/build.py target/plugins/hermes.zip` and set `NOOKEN_QA_HERMES_PACKAGE` to its absolute path. Run `plugins/plugins/hermes/observer/serve.py` with a disposable `HERMES_HOME` and set `NOOKEN_QA_HERMES_HOME` to that same absolute path. Run `res://qa/hermes_test.gd` in the staged QA project to install the ZIP, exercise the Rust command, and play back local observer events. Add `-- --capture-hermes` to a rendered run for island captures. Run `python3 -m unittest discover -s plugins/tests` to check the companion Hermes event writer.

On Linux, run `NOOKEN_TEST_PROJECT="$qa/build/island" GODOT=/path/to/godot python3 -B tests/linux/mcp/test_authoring.py` against the prepared project. It boots an isolated island and exercises live asset import, placement, a malformed update, saved footprints across reopen, and ZIP replacement and permission review through MCP.

Run `python3 -m unittest tests.linux.test_desktop_install` on Linux to check dedicated boot setup and restoration with disposable system paths.

Run `python3 -B -m unittest tests.linux.test_wayland_engine tests.linux.test_player_update` for Linux engine selection, asset import, update preflight and rollback. These tests use temporary executables and profiles. The [Linux release job](../.github/workflows/release.yml) also runs `--update-smoke` with an empty engine cache and `NOOKEN_QA_REQUIRE_RELEASE=1` to check that the packaged template boots the island and keeps stock TOML settings separate from the smoke patch.

Use `scripts/launch/linux.sh --test-<suite>` for interactive Linux tests. On Windows, build with `scripts\launch\windows\Setup.cmd --dev` and run `node tests/run-windows.mjs`. Pass a suite name to run it alone.

For the Settings and inventory journeys on Windows, run `node tests/run-windows.mjs settings settings_search hud_shortcuts hud_widgets storage ui_reference ui_palette plugins`. Repeat with `--compact`. The runner creates the disposable workspace for HUD edits and relaunches the game to verify that an intentionally empty shortcut layout survives a restart. The `gust` character test gets its own fresh workspace.

Run `bash scripts/launch/linux.sh --test-launch` to check the loading screen and first use of Pockets, Settings, Builder, weather and a room in a fresh village. Run `--test-tutorial` for the practice island and handoff to that village.

Run `node tests/run-windows.mjs welcome` after the Windows development setup to check the native tutorial package, first island and one-time welcome URL. To test a release archive against the same game, set `NOOKEN_TUTORIAL_PACKAGE` to its absolute path before running the test.

Run `bash scripts/launch/linux.sh --test-launcher` to check repeated launches with Google Chrome and Mousepad, and switch back to a particular Chrome window. The suite uses disposable app and island profiles.

Run `bash scripts/launch/linux.sh --test-t3-crew --startup-only` to check that you can return to the island as soon as T3 displays its startup window, then restore the same window. For a slow Linux launch, run `python3 tests/linux/t3_keyring_probe.py`. It times standard Secret Service pings on two private buses in a temporary home and runtime directory. A timeout returns status 1, and a machine without a provider reports a skip.

```sh
python3 scripts/ui_guide.py --check
python3 -m unittest tests.linux.test_player_update
```

## Game localization

Run `python3 -m scripts.localization` to check shipping game and plugin messages against all three gettext catalogs. Run `node tests/run-windows.mjs localization plugins` or the staged Godot suites to check locale selection, reload, rendered buttons and placeholders, and translations supplied by installed ZIP plugins. Run the staged `res://qa/localization_test.gd` suite on Linux or Nooken WSL to exercise Window layout and the nested desktop controls. It also runs headless with a disposable profile. [Game localization guide](../game/localization/README.md)

## Comparing visual effects builds

Use the same [driver](game/graphics_performance.gd), Godot 4.8 build, GPU, plugins and settings for both revisions. Alternate A/B then B/A, launching a fresh process for each build. Keep the native bridge identical when isolating graphics changes. Record any rebuilds or unrelated changes in integrated releases.

**Linux source check.** After staging, copy the driver into `island/qa/` on revisions that lack it. Run in a rendered session with the disposable `NOOKEN_QA_PROFILES` directory and compositor library set above.

```sh
godot --path "$qa/build/island" --windowed --resolution 1920x1080 --audio-driver Dummy \
  --rendering-method forward_plus --rendering-driver vulkan --disable-vsync --fixed-fps 60 \
  --script res://qa/graphics_performance.gd -- --quality=2 --warm=96 --frames=120 \
  --cases=house-bloom,plain-fog,plain-shadows,plain-compare
```

**Windows release comparison.** Prepare each checkout with Godot’s export templates and the release bridge.

```powershell
.\scripts\launch\windows\Setup.cmd --dev
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/bootstrap.ps1 -WithTemplates
cargo build --locked --release --manifest-path platform/bridge/Cargo.toml --target-dir target
```

From the updated checkout, point `$project` at each staged `game` folder in turn. The [export helper](graphics-export.ps1) replaces the entry scene in a QA copy and uses this checkout’s driver by default. An alternate `-Driver` must sit alongside `ui_test.gd` and `performance_stress.gd`. Give each export an empty directory outside the checkout.

```powershell
$project = (Resolve-Path ./game).Path
$out = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))).FullName
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/graphics-export.ps1 -Project $project -Output $out -Bridge "$project/../target/release/gameos_bridge.dll"
```

For an automatic comparison, run the [paired runner](graphics_pairs.py) with Python 3.11 or newer on Windows. Give `$before` and `$after` the two export directories. Use a new output directory for each command. The runner shares a single player path and shader cache, creates fresh profiles, alternates the launch order and checks the scripts, render settings, camera positions, edit counts and scene sizes. It keeps the logs, input hashes, individual rates and a summary. Keep other graphics workloads closed during the measurement.

```powershell
$base = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
python tests/graphics_pairs.py $before $after "$base/edits" --test edits --pairs 6
python tests/graphics_pairs.py $before $after "$base/play" --test play --pairs 6
python tests/graphics_pairs.py $before $after "$base/busy" --test busy --pairs 8
```

**Manual run.** Set `$out` to the export under test. Each run writes a new results file. The [profile](game/graphics_profile.json) supplies all 27 saved percentages for `-user` cases.

```powershell
$env:APPDATA = "$out/benchmark-data"
$env:NOOKEN_QA_PROFILES = "$out/profiles"
New-Item -ItemType Directory -Path $env:APPDATA,$env:NOOKEN_QA_PROFILES -Force | Out-Null
$env:NOOKEN_FX_RESULTS = "$out/$([guid]::NewGuid()).perf"
$env:NOOKEN_GAME_CONFIG_SOURCE = "res://game.toml"
$env:NOOKEN_GAME_CONFIG = "$out/bench.toml"
"[game.session]", "agent_tools_enabled = false", "tutorial_enabled = false" |
  Set-Content -LiteralPath $env:NOOKEN_GAME_CONFIG -Encoding ascii
$profileFile = (Resolve-Path tests/game/graphics_profile.json).Path
& "$out/Nooken.exe" --windowed --resolution 1920x1080 --audio-driver Dummy `
  --rendering-method forward_plus --rendering-driver vulkan --disable-vsync --fixed-fps 60 `
  -- --quality=2 --warm=180 --frames=480 "--profile=$profileFile" `
  --cases=plain-stock,plain-all,inland-user,house-user,shore-user,crossing-mirror | Out-Null
Get-Content -LiteralPath $env:NOOKEN_FX_RESULTS
```

Use the following arguments after `--` with `--quality=2` (High). Keep `--profile` for custom routes. Frame counts apply per case and build.

| Pass | Pairs | Arguments |
|---|---:|---|
| Live edits | 6 | `--warm=96 --frames=120 --cases=house-bloom,plain-fog,plain-shadows,plain-compare` |
| Playing | 6 | `--warm=180 --frames=480 --cases=plain-stock,plain-all,inland-user,house-user,shore-user,crossing-mirror` |
| Busy island | 8 | `--busy --warm=210 --frames=480 --cases=plain-stock,plain-user,town-user,inland-user,plain-all` |
| Isolated edits | 6 | `--warm=96 --frames=180` with the Live edits cases |
| Ordinary play | 6 | `--warm=180 --frames=600 --cases=plain-stock,plain-mirror,plain-all,inland-user,town-user,shore-user,dock-water,house-user,crossing-mirror` |
| Dense village | 4 | `--busy --warm=180 --frames=420 --cases=plain-stock,plain-user,house-user,town-user,inland-user,shore-user,plain-all` |
| Longer village repeat | 8 | `--busy --warm=300 --frames=840 --cases=plain-stock,plain-user,town-user` |
| Reflection draws | 2 | `--busy --counters --warm=180 --frames=480 --cases=plain-mirror,inland-user,town-user,shore-user,dock-water,house-user,plain-all,crossing-mirror` |

For individual effects, run six pairs with `--warm=120 --frames=240`. Build one `--cases` list in [effect ID order](../game/world/graphics_effects.gd), pairing off and on for each effect as in `plain-off_planar_reflections,plain-on_planar_reflections`. Use `house` at night for bloom, `shore` for waves, shoreline and caustics, and `plain` otherwise. Reverse the full list on alternate pairs for this pass, Playing, Busy island and the longer village repeat. Compute each effect’s cost as the median of within-run differences in `mean` milliseconds at 65% minus 0%.

Check for zero QA issues and matching `BUILD` settings, `PERF` camera sums, object counts and measured frames in each pair. Expect 155 objects or 388 with 32 visitors under `--busy`. The fixed step controls simulation. FPS measures wall time between completed draws. Report median FPS and medians of the per-run p95 and p99 frame times in milliseconds.

Keep live editing separate from ordinary play. Sliders change every frame and Compare switches every sixth frame. The `input` distribution covers synchronous UI work. Exclude counter runs from FPS and report `(draws.mirror_visible + draws.mirror_shadow) / drawn` per main frame.

## Outdoor rendering benchmark

Run the staged game with `--resolution 1920x1080 --disable-vsync --script res://qa/perf.gd -- 2 --coast` in a rendered session. The script walks through town and pans across the shore. Pass `2 1 3 0 --coast` to repeat both routes on all four presets. Each sample measures 720 completed draws after 190 warmup frames. Alternate builds on the same adapter, renderer and output size. GPU times require a renderer with GPU timing support.

## Environment rendering benchmark

With Office staged and `NOOKEN_QA_MOON_PACKAGE` set, run `--resolution 1920x1080 --disable-vsync --script res://qa/environment_perf.gd` in a rendered session with a disposable profile. This samples the cottage, Office reception, windows and studio, Moon landing, ridge and habitat, and the island orchard on High with cinematic lighting and focus enabled. Each route warms up for 150 frames and measures 540 draws on a fixed camera orbit. The HUD and live game loop are paused to measure scene rendering. Record the printed viewport size and adapter and alternate builds on the same machine.
