# Nooken

Keep production Godot code under `game/`, first-party optional extensions in the `plugins/` submodule, native integrations under `platform/`, and automated QA under `tests/`. See the [test guide](tests/README.md) for entry points.

Follow the clip names, attachment markers, and export limits when authoring a playable character ZIP.

Check [game/game.toml](game/game.toml) and the relevant [configuration fragments](game/config.d/) as part of every game change. When adding, changing, or removing a tunable setting, update its TOML entry and comment in the same change. Keep defaults, units, supported values, and when changes take effect in sync with the game. Use the shared [GameConfig loader](game/config/game_config.gd) for new tunables and verify them through the game's normal entry points.

When adding a feature that a plugin can depend on, advance the base version in [project.godot](game/project.godot) in the same change. Give each plugin release its own version and declare the earliest compatible base release in min_game_version.

Keep external packages self-contained. Their repositories own assets, settings, device behavior, UI content and setup. Use fictional examples for offline QA. Keep reusable host APIs independent of individual publishers and services.

Build controls with the [Paint helpers](game/ui/paint.gd). Choose an existing button preset, row, field or tile. Use `U.toggle`, `U.set_toggle`, `U.dropdown` and named [Ink symbols](game/ui/ink.gd). Provide an accessible name for icon actions. Keep installed ZIP commands, HUD entries and previews rendered by the host so they inherit the same settings.

Keep [Settings](game/ui/settings/settings_view.gd) organized by category. Use the sidebar and compact picker for the same destinations. Keep gameplay items in the phone or inventory. Use `U.category`, `U.set_category`, `U.set_choice` and `U.interface_text` for navigation, single-choice controls and readable technical text. Preserve the category on Back, give managed controls an explanation, and keep Quit behind confirmation in System. Run the [settings test](tests/game/settings_test.gd) when changing these flows.

Pass named [metrics](game/config.d/ui-metrics.toml) such as `U.BODY`, `U.ACTION`, `U.MD` and `U.R_CONTROL` directly to Paint. This includes type weights, icon sizes, minimum widths and heights, margins, insets, gaps, outlines and corners. Avoid per-screen constants, literal style values and plugin copies of the theme. Use `U.px(token)` once for measurement or drawing and `U.watch_draw(self)` for live repaint. Keep artwork geometry, physical window constraints and player content in their own coordinate systems. If a new shared value is necessary, document its default, range, unit and reload behavior in TOML and update [metrics.gd](game/ui/metrics.gd).

Define game-drawn UI colors in the palette fragments. Use `[ui.palette.shared]` for common role defaults and `[ui.palette.light]` or `[ui.palette.dark]` for appearance-specific values. Reuse colors through `"$name"` references and name variables for their purpose in [ui-colors.toml](game/config.d/ui-colors.toml). Use Paint roles for surfaces, text and borders across normal, hover, pressed, selected, disabled and keyboard focus states.

Run `python3 scripts/ui_guide.py --check` (Python 3.11+) to validate Paint tokens and call sites before committing UI work. Run the [UI navigation test](tests/game/ui_reference_test.gd), exercise live overrides with the [palette test](tests/game/ui_palette_test.gd) and check installed add-ons with the [plugin test](tests/game/plugins_test.gd). Use isolated QA profiles.

Submit changes in a pull request targeting `main`, following the hub workflow. Keep machine-local saves, credentials, QA profiles and build outputs out of version control.

Every pull request must include a video recording attached directly to its GitHub description showing the change in action. Upload the video and any supporting screenshots with `gh pr edit <number> --attach <file>`. Keep local PR evidence files in ignored QA output or outside the checkout. Verify the attachments appear in the pull request before merging.

After a game change merges, update and restart Nooken on the Windows machine’s Nooken WSL instance and the dedicated Razer. The owner has authorized automatic Nooken WSL restarts after updates. If either game is closed, launch the updated version. Preserve the island saves and verify the running revisions.

## Feature map

Update the Nooken feature map whenever you add, change, or remove a player-facing feature in the game or a plugin. Update the affected entries and their relationships across gameplay, computer use, and the bridges between them. Verify descriptions, controls, and platform or plugin requirements against the updated game. Capture screenshots and clips for new or changed views in the updated build and record the game revision used.

To access the hosted source, open the existing GPT Site through Sites using project ID `appgprj_6b2ca7060d74819187aa34de2dc338b3`. Publish the map update to that Site when the game change reaches `main` or the plugin release ships, then verify the updated entries, connections, and media on the live map.

## Game tests

Run from the repository root with a disposable QA profile. The launchers stage [the Godot suites](tests/game/) at `res://qa/`.

On Windows, use Node.js and the development setup. Pass suite names to run a selection or omit them to run the default set. The runner creates isolated profiles and writes logs and results under `target/godot/checks/`.

```powershell
.\scripts\launch\windows\Setup.cmd --dev
node tests/run-windows.mjs ui_reference settings ui_palette plugins
```

On Linux, install the [build prerequisites](scripts/ci/install-release-deps.sh). In Bash, set `GODOT` to the absolute path of the Linux Godot 4.8 executable. Prepare a fresh QA project and run a headless-capable suite such as `plugins_test.gd`.

```bash
export GODOT=/path/to/godot-4.8
qa=$(mktemp -d)
mkdir -p "$qa/profiles"
export NOOKEN_PLAYER_BUILD="$qa/build" NOOKEN_STAGE_QA=1 NOOKEN_QA_PROFILES="$qa/profiles"
export XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state"
bash scripts/launch/linux.sh --prepare
"$GODOT" --headless --path "$qa/build/island" --audio-driver Dummy --script res://qa/plugins_test.gd
```

Run the navigation and control test in a rendered Wayland session to exercise layout, hover, keyboard focus and transitions. The capture flag saves PNGs under the QA build’s `target/godot/`.

```bash
mkdir -p "$qa/build/target/godot"
NOOKEN_COMPOSITOR_LIBRARY="$qa/build/compositor/libnooken_wayland.so" \
  "$GODOT" --path "$qa/build/island" --display-driver wayland --audio-driver Dummy \
  --script res://qa/ui_reference_test.gd -- --capture-reference
```

See the [test guide](tests/README.md) for additional suites, required plugins and rendered capture options.
