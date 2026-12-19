# Puffin Bay

Check [island/game.toml](island/game.toml) and the relevant [configuration fragments](island/config.d/) as part of every game change. When adding, changing, or removing a tunable setting, update its TOML entry and comment in the same change. Keep defaults, units, supported values, and when changes take effect in sync with the game. Use the shared [GameConfig loader](island/config/game_config.gd) for new tunables and verify them through the game's normal entry points.

Define game-drawn UI colors in the palette fragments. Use `[ui.palette.shared]` for common role defaults and `[ui.palette.light]` or `[ui.palette.dark]` for appearance-specific values. Reuse colors through `"$name"` references and name variables for their purpose in [ui-colors.toml](island/config.d/ui-colors.toml). Use the shared [Paint helpers](island/ui/paint.gd) to apply roles to visible controls, including hover, focus, and pressed states. Check both modes with the [palette test](island/qa/ui_palette_test.gd).

The owner currently wants completed project changes committed and pushed directly to `origin/main` at `https://github.com/milewski/puffin-bay.git`. Follow newer instructions from the owner if this workflow changes. Keep machine-local saves, credentials, QA profiles and build outputs out of version control.

After each completed game change, update Puffin Bay on the Windows machine’s PuffinBay WSL instance and the dedicated Razer. Ask the owner before closing or restarting a running local game. If the local game is closed, launch the updated version. Restart the dedicated Razer game after updating it. Preserve the island saves and verify the running revisions.
