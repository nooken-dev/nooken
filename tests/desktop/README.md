# Windows app integration

The [game tests](../game/t3_test.gd) open the computer menu, attach one approved app, click into its rendered controls and resize the native window with the game. Returning to the island must restore the original window and preserve an unsent Unicode draft. A second game process checks the saved island without reusing a window handle from the first process.

Use a Windows x64 development checkout, an interactive graphics session and Node.js. The optional fixtures need their own runtimes.

| Suite | Runtime |
| --- | --- |
| `t3` | [Cached Electron archive](../../scripts/t3-fixture/README.md) with a synthetic editor and custom title bar |
| `chrome`, `edge` | [Installed browsers](../../scripts/t3-fixture/Browsers.md) with temporary profiles and an offline page |
| `qt` | [uv-managed Python 3.13 and pinned Qt wheels](../../scripts/t3-fixture/Qt.md) with a local text editor |

Run these commands from the repository root. Run individual suites by replacing `desktop_apps` with one or more names from the table. Each fixture and game use disposable profiles. The tests never need a signed-in account.

```powershell
.\scripts\launch\windows\Setup.cmd --dev
node tests/run-windows.mjs desktop_apps
node tests/run-windows.mjs desktop_apps --compact
```

The first run checks 1600 × 960, including exiting the game with a live app. The compact run checks 1000 × 654, closes the source app and verifies that restarting the game leaves it closed. Both runs check the game size on each launch. See `target/godot/checks/` for logs and counts. Rendered captures go in `target/godot/`.

## Presentation and recovery

Build the Windows bridge tests once to cache the Rust dependencies. The presentation driver checks the captured pixels at three sizes and verifies the original window handle and geometry after exit. Repeat with `--interrupt` to skip normal game cleanup and test the standalone recovery process.

```powershell
cargo test --locked --manifest-path platform/bridge/Cargo.toml --lib --no-run
foreach ($app in '--titlebar', '--chrome', '--edge', '--wechat') {
    node tests/desktop/test-presentation.mjs $app --offscreen
    if ($LASTEXITCODE) { throw "Presentation failed for $app" }
    node tests/desktop/test-presentation.mjs $app --offscreen --interrupt
    if ($LASTEXITCODE) { throw "Recovery failed for $app" }
}
```

`--titlebar` selects Electron and `--wechat` selects the synthetic Qt window.

## Keyboard focus

Warm the fixture caches with the game tests first. Run the [focus launcher](isolated_focus.rs) from the repository root.

```powershell
cargo test --locked --manifest-path platform/bridge/Cargo.toml --lib t3::presentation_test::isolated_focus::launch -- --exact --ignored --nocapture
```

The launcher creates a new Win32 desktop without switching to it. Each probe checks that the thread belongs to that private desktop and that the desktop is not receiving user input. The test moves focus from the host to the app twice and verifies the active window and focused child through the app’s input queue. A private Windows job closes any remaining fixture processes if the worker times out. The command prints the path of the focus log.

Run the capture checks separately. Windows Graphics Capture needs a desktop with live presentation.
