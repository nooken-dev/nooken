# Puffin Bay

Keep production Godot code under `game/`, first-party optional extensions under `plugins/`, native integrations under `platform/`, and automated QA under `tests/`. [The repository layout](README.md#repository-layout) and [test guide](tests/README.md) list the entry points.

Follow the clip names, attachment markers, and export limits when authoring a playable character ZIP. [Animation guide](docs/CharacterAnimations.md) · [Harbor Robot source](plugins/harbor-robot/)

Check [game/game.toml](game/game.toml) and the relevant [configuration fragments](game/config.d/) as part of every game change. When adding, changing, or removing a tunable setting, update its TOML entry and comment in the same change. Keep defaults, units, supported values, and when changes take effect in sync with the game. Use the shared [GameConfig loader](game/config/game_config.gd) for new tunables and verify them through the game's normal entry points.

Before changing a game or plugin screen, open the [interactive game preview](docs/ui-preview.html) and read its [UI guide](docs/ui-preview.html#guide). Maintain one offline entry point for the game screens, component examples and Paint reference. Update the matching [preview sources](docs/ui-preview/) alongside the game for screen layout, navigation, copy, interaction states and motion. Include new routes, keyboard actions, plugin settings and responsive behavior. Keep preview scripts, styles and artwork in separate local files so the preview opens directly in a browser without a server. Use the generator's `--standalone` option when sharing a single file.

Build controls with the [Paint helpers](game/ui/paint.gd). Choose an existing button preset, row, field or tile. Use `U.toggle`, `U.set_toggle`, `U.dropdown` and named [Ink symbols](game/ui/ink.gd). Provide an accessible name for icon actions. Keep installed ZIP commands, HUD entries and previews rendered by the host so they inherit the same settings.

Keep [Settings](game/ui/settings/settings_view.gd) organized by category. Use the sidebar and compact picker for the same destinations. Keep gameplay items in the phone or inventory. Use `U.category`, `U.set_category`, `U.set_choice` and `U.interface_text` for navigation, single-choice controls and readable technical text. Preserve the category on Back, give managed controls an explanation, and keep Quit behind confirmation in System. Run the [settings test](tests/game/settings_test.gd) when changing these flows.

Pass named [metrics](game/config.d/ui-metrics.toml) such as `U.BODY`, `U.ACTION`, `U.MD` and `U.R_CONTROL` directly to Paint. This includes type weights, icon sizes, minimum widths and heights, margins, insets, gaps, outlines and corners. Avoid per-screen constants, literal style values and plugin copies of the theme. Use `U.px(token)` once for measurement or drawing and `U.watch_draw(self)` for live repaint. Keep artwork geometry, physical window constraints and player content in their own coordinate systems. If a new shared value is necessary, document its default, range, unit and reload behavior in TOML and update [metrics.gd](game/ui/metrics.gd).

Define game-drawn UI colors in the palette fragments. Use `[ui.palette.shared]` for common role defaults and `[ui.palette.light]` or `[ui.palette.dark]` for appearance-specific values. Reuse colors through `"$name"` references and name variables for their purpose in [ui-colors.toml](game/config.d/ui-colors.toml). Use Paint roles for surfaces, text and borders across normal, hover, pressed, selected, disabled and keyboard focus states.

Regenerate [the preview](docs/ui-preview.html) with `python3 scripts/ui_guide.py` and run `python3 scripts/ui_guide.py --check` (Python 3.11+) before committing UI work. The check detects stale generated data, unrepresented routes and styling violations. Compare affected game screens with the preview at 1920 × 1080 and at narrow widths in both appearances. Run the [UI navigation test](tests/game/ui_reference_test.gd), exercise live overrides with the [palette test](tests/game/ui_palette_test.gd) and check installed add-ons with the [plugin test](tests/game/plugins_test.gd). Use isolated QA profiles.

The owner currently wants completed project changes committed and pushed directly to `origin/main` at `https://github.com/milewski/puffin-bay.git`. Follow newer instructions from the owner if this workflow changes. Keep machine-local saves, credentials, QA profiles and build outputs out of version control.

Every pull request must include a video recording in its description demonstrating the feature or change it introduces.

After each completed game change, update Puffin Bay on the Windows machine’s PuffinBay WSL instance and the dedicated Razer. Ask the owner before closing or restarting a running local game. If the local game is closed, launch the updated version. Restart the dedicated Razer game after updating it. Preserve the island saves and verify the running revisions.
