# Puffin Bay

Keep production Godot code under `game/`, first-party optional extensions under `plugins/`, native integrations under `platform/`, and automated QA under `tests/`. [The repository layout](README.md#repository-layout) and [test guide](tests/README.md) list the entry points.

Follow the clip names, attachment markers, and export limits when authoring a playable character ZIP. [Animation guide](docs/CharacterAnimations.md) · [Harbor Robot source](plugins/harbor-robot/)

Check [game/game.toml](game/game.toml) and the relevant [configuration fragments](game/config.d/) as part of every game change. When adding, changing, or removing a tunable setting, update its TOML entry and comment in the same change. Keep defaults, units, supported values, and when changes take effect in sync with the game. Use the shared [GameConfig loader](game/config/game_config.gd) for new tunables and verify them through the game's normal entry points.

When adding a feature that a plugin can depend on, advance the base version in [project.godot](game/project.godot) in the same change. Give each plugin release its own version and declare the earliest compatible base release in min_game_version. See the [package format](docs/Plugins.md#package-format).

Before changing a game or plugin screen, open the [interactive game preview](docs/ui-preview.html) and read its [UI guide](docs/ui-preview.html#guide). Maintain one offline entry point for the game screens, component examples and Paint reference. Update the matching [preview sources](docs/ui-preview/) alongside the game for screen layout, navigation, copy, interaction states and motion. Include new routes, keyboard actions, plugin settings and responsive behavior. Keep preview scripts, styles and artwork in separate local files so the preview opens directly in a browser without a server. Use the generator's `--standalone` option when sharing a single file.

For every new UI plugin, include a browser-ready UI guide in the same change and publish it alongside the plugin release. Give the plugin its own directly linkable chapter under [Plugins in the shared preview](docs/ui-preview.html#guide-plugins). Link the published chapter from the release notes and from the plugin's README or source index. Follow the [UI plugin publishing checklist](docs/ui-preview/README.md#publish-a-ui-plugin-guide).

Build controls with the [Paint helpers](game/ui/paint.gd). Choose an existing button preset, row, field or tile. Use `U.toggle`, `U.set_toggle`, `U.dropdown` and named [Ink symbols](game/ui/ink.gd). Provide an accessible name for icon actions. Keep installed ZIP commands, HUD entries and previews rendered by the host so they inherit the same settings.

Keep [Settings](game/ui/settings/settings_view.gd) organized by category. Use the sidebar and compact picker for the same destinations. Keep gameplay items in the phone or inventory. Use `U.category`, `U.set_category`, `U.set_choice` and `U.interface_text` for navigation, single-choice controls and readable technical text. Preserve the category on Back, give managed controls an explanation, and keep Quit behind confirmation in System. Run the [settings test](tests/game/settings_test.gd) when changing these flows.

Pass named [metrics](game/config.d/ui-metrics.toml) such as `U.BODY`, `U.ACTION`, `U.MD` and `U.R_CONTROL` directly to Paint. This includes type weights, icon sizes, minimum widths and heights, margins, insets, gaps, outlines and corners. Avoid per-screen constants, literal style values and plugin copies of the theme. Use `U.px(token)` once for measurement or drawing and `U.watch_draw(self)` for live repaint. Keep artwork geometry, physical window constraints and player content in their own coordinate systems. If a new shared value is necessary, document its default, range, unit and reload behavior in TOML and update [metrics.gd](game/ui/metrics.gd).

Define game-drawn UI colors in the palette fragments. Use `[ui.palette.shared]` for common role defaults and `[ui.palette.light]` or `[ui.palette.dark]` for appearance-specific values. Reuse colors through `"$name"` references and name variables for their purpose in [ui-colors.toml](game/config.d/ui-colors.toml). Use Paint roles for surfaces, text and borders across normal, hover, pressed, selected, disabled and keyboard focus states.

Regenerate [the preview](docs/ui-preview.html) with `python3 scripts/ui_guide.py` and run `python3 scripts/ui_guide.py --check` (Python 3.11+) before committing UI work. The check detects stale generated data, unrepresented routes and styling violations. Compare affected screens with the [UI pixel audit](#ui-pixel-audit). Run the [UI navigation test](tests/game/ui_reference_test.gd), exercise live overrides with the [palette test](tests/game/ui_palette_test.gd) and check installed add-ons with the [plugin test](tests/game/plugins_test.gd). Use isolated QA profiles.

The owner currently wants completed project changes committed and pushed directly to `origin/main` at `https://github.com/milewski/puffin-bay.git`. Follow newer instructions from the owner if this workflow changes. Keep machine-local saves, credentials, QA profiles and build outputs out of version control.

Every pull request must include a video recording attached directly to its GitHub description showing the change in action. Upload the video and any supporting screenshots with `gh pr edit <number> --attach <file>`. Keep local PR evidence files in ignored QA output or outside the checkout. Verify the attachments appear in the pull request before merging.

After each completed game change, update and restart Puffin Bay on the Windows machine’s PuffinBay WSL instance and the dedicated Razer. The owner has authorized automatic PuffinBay WSL restarts after updates. If either game is closed, launch the updated version. Preserve the island saves and verify the running revisions.

## Feature map

Update the [Puffin Bay feature map](https://puffin-bay-feature-map.rafael250098.chatgpt.site) whenever you add, change, or remove a player-facing feature in the game or a plugin. Update the affected entries and their relationships across gameplay, computer use, and the bridges between them. Verify descriptions, controls, and platform or plugin requirements against the updated game. Capture screenshots and clips for new or changed views in the updated build and record the game revision used.

Use the atlas authoring files in `target/puffin-bay-atlas/work/` when available. To access the hosted source, open the existing GPT Site through Sites using project ID `appgprj_6b2ca7060d74819187aa34de2dc338b3`. Publish the map update to that Site when the game change reaches `main` or the plugin release ships, then verify the updated entries, connections, and media on the live map.

## Game tests

Run from the repository root with a disposable QA profile. The launchers stage [the Godot suites](tests/game/) at `res://qa/`.

On Windows, use Node.js and the development setup. Pass suite names to run a selection or omit them to run the default set. The runner creates isolated profiles and writes logs and results under `target/godot/checks/`.

```powershell
.\scripts\launch\windows\Setup.cmd --dev
node tests/run-windows.mjs ui_reference settings ui_palette plugins
```

On Linux, install the [build prerequisites](docs/Linux.md#build-on-linux). In Bash, set `GODOT` to the absolute path of the Linux Godot 4.8 executable. Prepare a fresh QA project and run a headless-capable suite such as `plugins_test.gd`.

```bash
export GODOT=/path/to/godot-4.8
qa=$(mktemp -d)
mkdir -p "$qa/profiles"
export PUFFIN_PLAYER_BUILD="$qa/build" PUFFIN_STAGE_QA=1 PUFFIN_QA_PROFILES="$qa/profiles"
export XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state"
bash scripts/launch/linux.sh --prepare
"$GODOT" --headless --path "$qa/build/island" --audio-driver Dummy --script res://qa/plugins_test.gd
```

Run the navigation and control test in a rendered Wayland session to exercise layout, hover, keyboard focus and transitions. The capture flag saves PNGs under the QA build’s `target/godot/`.

```bash
mkdir -p "$qa/build/target/godot"
PUFFIN_COMPOSITOR_LIBRARY="$qa/build/compositor/libpuffin_wayland.so" \
  "$GODOT" --path "$qa/build/island" --display-driver wayland --audio-driver Dummy \
  --script res://qa/ui_reference_test.gd -- --capture-reference
```

See the [test guide](tests/README.md) for additional suites, required plugins and rendered capture options. For PuffinBay WSL, follow the [WSLg renderer setup](docs/Linux.md#wslg-graphics).

## UI pixel audit

The [pixel audit](scripts/ui_pixels.py) captures the game and the offline preview in light and dark at 1920 × 1080 and 1000 × 654 by default. Cover affected screens and control states in both appearances and sizes. Keep routes, input actions and state assertions in the [case manifest](scripts/ui_pixels_cases.json). Record why any case runs on only one side.

Use the prepared Linux QA project and its compositor library. Install Sway, `swaymsg`, `dbus-run-session`, Chrome or Chromium, and Pillow for Python 3.11 or newer. The runner creates a private scale-1 Wayland output with Sway’s GLES2 renderer and launches Godot Forward+ with Vulkan. Use a native Linux host if WSL’s DRM device cannot start Sway’s output. Regenerate the offline preview from the same checkout before capture. The runner creates disposable game profiles and browser contexts.

```bash
python3 scripts/ui_guide.py
python3 scripts/ui_pixels.py --godot "$GODOT" --project "$qa/build/island" \
  --compositor-library "$qa/build/compositor/libpuffin_wayland.so" \
  --out "$qa/ui-pixels"
```

Open `report.html` in the output directory to inspect the paired captures and highlighted differences. The default command fails if pixels differ or a required capture is missing or invalid. Use `--report-only` to investigate differences while retaining capture process failures. Check the viewport’s `sway.log` and each side’s `run.log` for capture failures. Repeat in a fresh output directory with `--case 'settings*'` to select cases or `--viewport 1000x654` to debug one size. Use `--baseline` with an earlier run made with matching inputs and render settings to inspect before-and-after evidence.

To sweep hover states, use the native index for the desired size and appearance. The generated cases replay the source actions, then hover each enabled, fully visible button with a unique name.

```bash
python3 scripts/ui_hover_cases.py --manifest "$qa/ui-pixels/cases.json" \
  --index "$qa/ui-pixels/1000x654/dark/native/results.json" \
  --case 'settings*' --out "$qa/settings-hover"
```

Inspect `1000x654/dark/coverage.json` under the hover output for skipped controls. Build the [bundled Godot Web preview](scripts/ui-runtime-export/README.md) for this sweep and pass its HTML path to `--preview`.

```bash
python3 scripts/ui_pixels.py --godot "$GODOT" --project "$qa/build/island" \
  --compositor-library "$qa/build/compositor/libpuffin_wayland.so" \
  --cases "$qa/settings-hover/1000x654/dark/cases.json" --viewport 1000x654 \
  --live-web --preview /path/to/bundled/ui-preview.html --out "$qa/ui-pixels-hover"
```

See the [pixel audit guide](docs/ui-preview/README.md#capture-game-and-guide-pixels-together) for report and capture details.
