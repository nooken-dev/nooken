# Puffin Bay on macOS

This Apple Silicon preview runs as a regular macOS application. Choose **Mac apps** on the phone, click the grid on the HUD or use **F8** (Fn-F8 on some keyboards). Select a window, launch a shortcut or type an application name. The Browser shortcut uses Safari. Chrome has a separate tile.

The picker uses an opaque token to attach one window to an island screen. Select **Flat** to interact in a floating window. The VR headset also lets you place the screen in the world. The game’s close button disconnects capture and keeps the Mac application running. F8 lets you return to a connected screen.

## Access

The game requests access through the macOS privacy controls. Allow **Screen & System Audio Recording** to see the windows you select and **Accessibility** to control them. After changing access, quit and reopen the game. The access button in the picker reopens the relevant settings. A local ad hoc build can need fresh grants when the application changes.

ScreenCaptureKit only streams a selected window, with audio and cursor capture turned off. Input uses process-targeted events while the game is active. The original app remains on the Mac desktop. A minimized, protected or nonstandard window can pause or reject capture or input. Without screen permission a shortcut opens the Mac application externally. Without Accessibility the stream is view-only.

## Local build

Use an Apple Silicon Mac with macOS 14 or newer, Xcode Command Line Tools, Rust 1.94 or newer, Godot 4.8 and matching macOS export templates. Set `GODOT` to the editor executable if Godot is installed outside the default Applications folder. The build uses the locked Rust manifest shared with Linux. All imports and the Mac export preset are isolated from the source project.

```sh
mkdir -p "$HOME/Applications"
bash macos/build.sh "$HOME/Applications/Puffin Bay Preview.app"
open "$HOME/Applications/Puffin Bay Preview.app"
```

Use an unused destination. Saves are stored in `~/Library/Application Support/Puffin Bay Preview`. The game can use a compatible optional libmpv at `/opt/homebrew/lib/libmpv.2.dylib` for film playback. Some system services and Windows-specific workbench views are unavailable.

## Window test

Grant both permissions and quit the preview. Run `bash macos/qa/check.sh` from the repository root. Optionally pass the full app path. The test launches a separate Cocoa fixture, selects it using the same picker as the player, validates the received mouse click and keystroke via the fixture’s title, resizes the window, checks the 3D screen and disconnects. It uses a fresh diagnostic profile with a result file and an image of the fixture in the game. The fixture closes automatically after two minutes.
