# Puffin Bay on macOS

This Apple Silicon preview runs as a regular macOS application. Choose **Mac apps** on the phone, click the grid on the HUD or use **F8** (Fn-F8 on some keyboards). Select a window, launch a shortcut or type an application name.

**Browser** and **Chrome** both open Google Chrome with a separate game profile. It stores its own cookies, logins and history in `~/Library/Application Support/Puffin Bay Chrome`. Closing the game also ends that browser session. Select an existing Chrome window in F8 to work with your usual profile. The Safari tile still opens Safari.

The picker uses an opaque token to attach one window to an island screen. Select **Flat** to interact in a floating window. The VR headset also lets you place the screen in the world. The game’s close button disconnects capture and keeps the Mac application running. F8 lets you return to a connected screen.

Move the pointer over the selected app’s content to scroll with two fingers or a mouse wheel. The preview forwards the trackpad’s horizontal and vertical movement together, including momentum. Scrolling over the game’s own controls stays in the game.

The optional **Puffin Browser** is still available through F8. It uses a temporary WebKit session. Click the address field to enter a site or a DuckDuckGo search. Use **+** to return to the address field. Both browsers leave your system default browser alone.

For web page hover, the game sends pointer motion to the visible page in the selected game Chrome window over a private DevTools pipe. The pipe uses no network listener. It only connects to the browser process the game started. Regular Chrome windows, Puffin Browser and other Mac apps receive native pointer events. Some apps ignore hover or clicks while in the background, even with both permissions enabled.

## Access

The game explains access once. Allow **Screen & System Audio Recording** to see the windows you select and **Accessibility** to control them. After changing access, quit and reopen the game. The access button in the picker reopens the relevant settings. A local ad hoc build can need fresh grants when the application changes.

ScreenCaptureKit only streams a selected window, with audio and cursor capture turned off. Input uses process-targeted events while the game is active. The original app remains on the Mac desktop. A minimized, protected or nonstandard window can pause or reject capture or input. Launching requires both permissions. You can still view existing windows without Accessibility. F11 fills the current display without moving the game into a separate macOS Space.

Chrome can stop rendering video when a fully opaque window covers it. While a stream is live, the preview sets its own window to 99.9% opacity so Chrome continues to draw. It restores full opacity when all streams pause or disconnect. Menus drawn inside a web page are part of the stream. A separate native popup window is outside the selected window.

Mouse forwarding uses the optional CoreGraphics SPI `CGEventSetWindowLocation` to supply window-relative coordinates. This local preview is unsuitable for Mac App Store distribution. If the symbol is unavailable, pointer forwarding fails without sending a system-wide click.

## Local build

Use an Apple Silicon Mac with macOS 14 or newer, Xcode Command Line Tools, Rust 1.94 or newer, Godot 4.8 and matching macOS export templates. Set `GODOT` to the editor executable if Godot is installed outside the default Applications folder. The build uses the locked Rust manifest shared with Linux. All imports and the Mac export preset are isolated from the source project.

```sh
mkdir -p "$HOME/Applications"
bash macos/build.sh "$HOME/Applications/Puffin Bay Preview.app"
bash macos/browser/build.sh
open "$HOME/Applications/Puffin Bay Preview.app"
```

Use an unused destination. Saves are stored in `~/Library/Application Support/Puffin Bay Preview`. The game can use a compatible optional libmpv at `/opt/homebrew/lib/libmpv.2.dylib` for film playback. Some system services and Windows-specific workbench views are unavailable.

## Window test

Grant both permissions and quit the preview. Run `bash macos/qa/check.sh` from the repository root for a native Cocoa client. Run `bash macos/qa/check.sh --browser` for the WebKit client. Optionally append the full path to the preview. The browser test temporarily places its test copy in the user’s Applications folder, launches it from the in-game picker and verifies a real click and text edit in the address field. It stays on the local start page.

Both tests verify focus, delivery of mouse and keyboard input via the client’s title, F11 in both directions, resizing, the 3D screen and disconnecting. Each uses a fresh diagnostic profile with a result file and an image of the test window in the game. The script closes its test client on exit.

The Cocoa test checks movement before a click, leaving the window, a wheel step and a diagonal trackpad gesture. The test window records the cursor position and scroll distances.

Run `bash macos/qa/hover.sh` to launch Chrome from the game with a disposable test profile. It loads YouTube, tests the player’s hover state before clicking, moves away and out of the window, opens and closes the settings menu, and scrolls the page while playback continues. The script uses the same launch and input code as the Chrome shortcut. The browser tests below also exercise the separate route for attaching a running window.

Run `python3 macos/qa/youtube.py` for an online playback and scrolling test. This opens the public [Blender Foundation video](https://www.youtube.com/watch?v=aqz-KE-bpKQ) in a muted, disposable Google Chrome profile. The game sends the clicks and gestures. A private debugging pipe reads player state, the settings menu and page offsets in that profile. The test temporarily labels the tab for identification and removes the profile on exit. It needs access to YouTube without signing in.

Run `bash macos/qa/chrome.sh` with Google Chrome installed in Applications. The script opens a temporary Chrome profile and plays the bundled Tour video on a local page. The game checks the process ID, bundle ID and random page title before connecting. It covers Chrome in full screen, checks that both video frames and captured frames continue advancing and toggles a settings menu over the video. A color marker tied to the menu verifies the closed and reopened states in the game texture.

## Responsiveness

Dragging an edge scales the current view immediately. Puffin Bay coalesces native size requests on a worker and keeps keyboard focus during a resize. The capture thread compares pixel rows. The game can update only changed rows when it has the preceding texture. It falls back to a complete frame on skipped updates, size changes or unsupported renderers.

On macOS 14.4 or later, `bash macos/qa/timing.sh` runs a 60 Hz capture timing check against its own window. It reports the wait for readable pixels and the cost of copying those pixels. The game tests measure the time from the start of a drag to the final resized texture. The Chrome test also times each menu toggle from a simulated mouse press through reading back the changed texture. These measurements exclude the physical display’s scanout.
