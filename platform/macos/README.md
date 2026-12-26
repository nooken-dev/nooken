# Nooken on macOS

## In-game apps

Choose **F8 → Claude → Open Claude** for [in-game chat and saved sessions](../../docs/WorkingAgents.md#open-an-existing-claude-profile). It uses your installed Claude Code profile in the background. Neither Terminal nor screen capture permissions are needed for chat. **Chat history** lists local sessions with a separate link to Claude Desktop or Safari. Choose **Open in Terminal** for the interactive CLI. Claude Code and Claude Desktop are optional and use each tester's own credentials.

Developers can run the live chat diagnostic in the exported app with `-- --verify-mac-window --native-desktop --verify-claude-chat`. Prepare the isolated [Claude test profile](../../docs/WorkingAgents.md#open-an-existing-claude-profile) and opt in first. This sends real prompts to the configured provider. Screenshots and the check report go into a new diagnostic profile. The ordinary Mac window check only opens the composer and sends nothing.

With the island focused, use **⌘V** or **Ctrl + V** to place a picture, note, link or copied Finder files under the pointer. Open a container to paste directly into it. Focused apps and text fields handle their own paste shortcuts.

Press **F8** (Fn-F8 on some keyboards), click the grid on the HUD or choose **Mac apps** on the phone. The default picker opens **In-game apps**. Select a running window, search for an installed app or use a shortcut. Use a standard window outside its own full-screen Space.

The first connection creates a temporary 1440 × 960 point Retina display. Nooken moves the selected Mac window there and draws its live contents inside the island. The Mac application still runs, so it can appear in the Dock and app switcher. Some apps briefly appear on the main display while starting. Only the selected window moves. Other windows, including separate dialogs and popup menus, can remain outside the game.

- Use the in-game title bar to move, resize or maximize the window. Scroll over its contents with a wheel or two fingers.
- **Esc** or **−** takes you back to the island with the app still connected. Use **F8** to return, switch screens or open another app.
- **VR** places the window in the world. **Flat** returns it to a floating window.
- **×** disconnects a window and returns it to the Mac. Closing the last connection removes the extra display. Quitting the game also releases its connections.
- **F11** fills the entire display without creating a new Space. The Dock and menu bar hide while the game is in front. **F11** restores the original window. **⌘Tab** still switches apps. Click the **sun on the horizon** in the menu bar to bring the picker forward when another app has focus.

**Ctrl + L** on the island opens your default web browser. **Chrome** in the app picker opens Google Chrome with the separate profile in `~/Library/Application Support/Nooken Chrome`. Select an existing Chrome window for your usual profile. The Safari tile opens Safari.

### Access and limitations

Choose **Request Access** the first time. **Screen & System Audio Recording** lets ScreenCaptureKit stream a selected window. Audio and pointer capture are off. **Accessibility** moves the window and forwards your input. The F8 picker also offers **Allow viewing** and **Allow control**. After changing access, quit and reopen Nooken. A local ad hoc rebuild can require fresh permissions for the new signature.

The virtual display relies on the undocumented CoreGraphics virtual display API and mouse forwarding uses the optional `CGEventSetWindowLocation` interface. This preview is unsuitable for the Mac App Store. A future macOS version may change these interfaces. Protected, minimized or nonstandard windows may stop rendering. Apps can decline background input. The Chrome instance started from **In-game apps** uses a private DevTools pipe to deliver hover to web pages. This pipe has no network listener. Quitting Nooken also ends that game-managed browser session.

## Mac desktop fallback

Choose **Mac desktop** in the picker to return all connected windows to the Mac and launch regular windows above the island. This mode uses the Mac’s own title bars, menus and input. It needs neither privacy permission to launch or switch apps. Choose **In-game apps** to go back.

For individual windows and tiling, choose **Allow layout** and enable **Accessibility** for Nooken Preview. Reopen the picker and choose **Left**, **Center**, **Right** or **Fill** before selecting a window. **Keep** preserves the current position. An app can restrict its size.

## Local build

Use an Apple Silicon Mac with macOS 14 or newer, Xcode Command Line Tools, Rust 1.94 or newer, Godot 4.8 and matching macOS export templates. Set `GODOT` to the editor executable if Godot is installed outside the default Applications folder. The build uses the locked Rust manifest shared with Linux. All imports and the Mac export preset are isolated from the source project.

The standard build targets Apple Silicon. For a universal app, add the Intel Rust target with `rustup target add x86_64-apple-darwin` and set `NOOKEN_MAC_ARCH=universal` for the build. The script verifies that the executable and bridge both contain the two architectures. The preview uses an ad hoc signature and has no Apple notarization.

```sh
mkdir -p "$HOME/Applications"
bash platform/macos/build.sh "$HOME/Applications/Nooken Preview.app"
open "$HOME/Applications/Nooken Preview.app"
```

Use an unused destination. Saves use the existing `~/Library/Application Support/Puffin Bay Preview` profile directory. The game can use a compatible optional libmpv at `/opt/homebrew/lib/libmpv.2.dylib` for film playback. Some system services are unavailable.

## Rust checks

Run these from the repository root. The first command tests window management. The second checks the Godot bridge against the Mac bindings. The third tests native services without loading AppKit or requesting screen access. The app build above links the Objective-C capture objects for the live tests.

```bash
cargo test --locked --manifest-path platform/window-manager/Cargo.toml
cargo check --locked --all-targets --manifest-path platform/linux/bridge/Cargo.toml
cargo test --locked --no-default-features --lib --manifest-path platform/linux/bridge/Cargo.toml
```

## Native desktop test

Quit the preview and run `bash tests/macos/check.sh --native`. The test temporarily installs its own Cocoa window in the user’s Applications folder. It searches for that app from F8, checks foreground ownership and window layering, reopens the picker from the menu bar, switches back to the same process, checks the in-game apps toggle and restores the game window with F11. The test needs neither privacy grant. With Calculator already open, `bash tests/macos/check.sh --native-calculator` also checks the Calculator shortcut.

## Virtual display tests

Grant both permissions and quit the preview. Run `bash tests/macos/check.sh` from the repository root for a native Cocoa client. Optionally append the full path to the preview.

The test checks that the source window is entirely on the virtual display and the original main display stays unchanged. It also verifies focus, delivery of mouse and keyboard input via the client’s title, F11 in both directions, resizing, the 3D screen and removal of the virtual display after disconnect. It uses a fresh diagnostic profile with a result file and an image of the test window in the game. The script closes its test client on exit.

The Cocoa test checks movement before a click, leaving the window, a wheel step and a diagonal trackpad gesture. It also connects two windows, switches back to the first and checks that disconnecting the second restores its original frame. The test window records the cursor position and scroll distances.

Run `bash tests/macos/hover.sh` to launch Chrome from the game with a disposable test profile. It loads YouTube, tests the player’s hover state before clicking, moves away and out of the window, opens and closes the settings menu, and scrolls the page while playback continues. The script uses the same launch and input code as the Chrome shortcut. The browser tests below also exercise the separate route for attaching a running window.

Run `python3 tests/macos/youtube.py` for an online playback and scrolling test. This opens the public [Blender Foundation video](https://www.youtube.com/watch?v=aqz-KE-bpKQ) in a muted, disposable Google Chrome profile. The game sends the clicks and gestures. A private debugging pipe reads player state, the settings menu and page offsets in that profile. The test temporarily labels the tab for identification and removes the profile on exit. It needs access to YouTube without signing in.

Run `bash tests/macos/chrome.sh` with Google Chrome installed in Applications. The script opens a temporary Chrome profile and plays the bundled Tour video on a local page. The game checks the process ID, bundle ID and random page title before connecting. It covers Chrome in full screen, checks that both video frames and captured frames continue advancing and toggles a settings menu over the video. A color marker tied to the menu verifies the closed and reopened states in the game texture.

## Responsiveness

Dragging an edge scales the current view immediately. Nooken coalesces native size requests on a worker and keeps keyboard focus during a resize. The capture thread compares pixel rows. The game can update only changed rows when it has the preceding texture. It falls back to a complete frame on skipped updates, size changes or unsupported renderers.

On macOS 14.4 or later, `bash tests/macos/timing.sh` runs a 60 Hz capture timing check against its own window. It reports the wait for readable pixels and the cost of copying those pixels. The game tests measure the time from the start of a drag to the final resized texture. The Chrome test also times each menu toggle from a simulated mouse press through reading back the changed texture. These measurements exclude the physical display’s scanout.
