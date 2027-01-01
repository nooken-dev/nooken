<p align="center">
  <a href="assets/readme/nooken-logo.svg#gh-light-mode-only"><img src="assets/readme/nooken-logo.svg#gh-light-mode-only" width="144" height="144" alt="Nooken"></a>
  <a href="assets/readme/nooken-logo.svg#gh-dark-mode-only"><img src="assets/readme/nooken-logo.svg#gh-dark-mode-only" width="144" height="144" alt="Nooken"></a>
</p>

<h1 align="center">Works like a desktop, feels like a game</h1>

<p align="center">
  Build a seaside home, set up your ideal desk, and bring your real projects into a world of your own.
</p>

<p align="center">
  <strong><a href="https://nooken.dev/">Visit the Nooken website</a></strong>
  · <a href="https://nooken.dev/#try">Get Nooken</a>
  · <a href="https://t.me/nookenhq"><img src="assets/readme/telegram.svg" width="16" height="16" alt="" valign="middle"> Join us on Telegram</a>
</p>

![A character beside an outdoor computer desk, with cottages along a garden path and a lighthouse in the distance](assets/readme/nooken-island.webp)

## Life on the island

- **Make it yours.** Furnish a cottage, build a studio, or put a desk under the trees.
- **Sit down and get to work.** Open your real Linux apps at an island computer. Come back to the same desk to pick up where you left off.
- **Give your projects a place.** Pin a reference to a board, put a photo on a shelf, or carry files on an in-game USB drive.

## Install on Linux

```sh
curl -fsS https://sh.nooken.dev | bash
```

[Supported distributions and setup options](https://nooken.dev/guides/linux/)

## Guides

[Player and creator guides](https://nooken.dev/guides/) · [Development and tests](tests/README.md)

## White sandbox experiment

Keep the checkout on the Linux filesystem when developing in WSL. Run `bash scripts/launch/linux.sh --white-sandbox` from the game repository. On Windows, [Sandbox.cmd](scripts/launch/windows/Sandbox.cmd) opens the same Linux launcher. It looks for `~/src/nooken-hub/nooken` in the **Nooken** distribution. Set `NOOKEN_WSL_PROJECT` and `NOOKEN_WSL_DISTRIBUTION` for a different Linux checkout or distribution. The sandbox has a separate profile and build cache.

Choose **System → Ground** to change the world surface. **Panel tiles** is the starting floor. **Studio grid** adds calibration lines, **White meadow** restores animated grass, **Porcelain plaza** uses warm daylight and **Dusk workshop** adds sunset-lit metal panels. Each surface follows the camera as you pan, orbit and zoom. The sandbox remembers your selection. **System → Camera effects** toggles atmospheric haze and depth blur on supported hardware.

- Click empty ground to return focus to the sandbox.
- Right-drag to orbit freely around either axis. Middle-drag or **Shift + right-drag** pans. Use the wheel, pinch or **+ / −** to zoom from 2% to 3200%. **P** switches projection, and **Home** resets the view in that mode. Choose **Isometric** in the Navigation window to snap to the isometric angle.
- Press **1** for Apps while in the sandbox. **Ctrl + Alt + A** or **Super + Space** opens Apps while using a Linux app. Press **2** for Windows, **F1** for Controls, **4** to tile and **5** to minimize a window.
- **System → Auto-hide dock** lets you keep the action dock visible. With auto-hide enabled, selecting a Linux app retracts the dock. Press **Esc** or click back into the field to bring it up. Use **Ctrl + 1–4** to switch workspaces and add **Shift** to move the active window.

The browser runs inside Nooken's Wayland compositor. On Windows, it runs in WSL. Sandbox Firefox uses a persistent Linux profile for sign-ins and can restore the windows and tabs that were open when the game last stopped. Closing Firefox yourself keeps it closed the next time the game starts.

Open **Firefox** from Apps and visit **Gmail** or **YouTube** to bring its live tab into the sandbox. Gmail uses a mailbox, and YouTube has a projector with a floating screen. Click a device to expand the browser window, drag to move it or **Shift + drag** to rotate it. Use **Show on device** to put the live tab back in the world.

When the supported Gorillaz video plays, the holographic band rises on its own circular stage. Drag the stage or **Shift + drag** to turn it independently of the screen. It can keep performing when you switch tabs or minimize Firefox, waits on pause and retracts when playback ends. Open **Apps → Band cues** to toggle a part at its entrance and again when it rests. You can pause or seek in Firefox to set a cue at the playhead. The sandbox saves your cues per profile. **Import MIDI** reads a local file for the visual cues, and hand-authored cues take precedence per part. The singer waits for vocal cues. Instrumentalists use a regular pulse until you supply their individual cues.

Use **System → Dock settings** to search installed Linux apps, pin their original icons and reorder or remove pins. The dock follows the same auto-hide setting for app pins and actions.

Choose **System → Window layout** per workspace. **Windows** gives you floating windows with edge snapping. **Hyprland** uses resizable splits, **Niri** scrolls a horizontal strip, and **Tiled** puts windows in an even grid. Press **4** to switch between Windows and the last tiling layout for this workspace.

The sandbox uses the shared idle pacing settings in `[world.rendering]`. By default a still floor draws at 30 FPS, or 48 FPS with animated White meadow. Input, visible hosted windows, live browser screens and band performances restore the active cadence. On native Linux, `preferences.display.battery_saver` and `display.window.battery_frame_cap` limit active rendering to 60 FPS by default while the system is discharging.

Use `scripts/launch/sandbox-dev.sh prepare` to stage a cached QA build, `check` to run its game suites with disposable profiles, `guide` to regenerate the hub preview, and `play` to open the sandbox. Pass `--help` for the available arguments.

Use `scripts/performance/sandbox.sh BUILD RESULTS` inside a Linux Wayland session to benchmark a prepared runtime. Set `GODOT` to the engine used by both builds. The runner opens a disposable profile and measures the same idle, orbit and synthetic projector workloads without starting Firefox. Its JSON log includes viewport draw cadence, frame percentiles and CPU and GPU render times. Use the runner’s `--help` for workload, resolution and frame cap options.

<br>

<p align="center">
  <a href="assets/readme/nooken-wordmark.svg#gh-light-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-light-mode-only" width="100%" alt="Nooken wordmark"></a>
  <a href="assets/readme/nooken-wordmark.svg#gh-dark-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-dark-mode-only" width="100%" alt="Nooken wordmark"></a>
</p>
