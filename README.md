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

Open **Apps → Settings** for the world title, ground and camera controls. The floor is a 64 × 48 m area with a visible rim. Camera panning and device placement stop at the boundary. The camera tilts from 15° downward to straight down. **Panel tiles** is the starting floor. **Studio grid** adds calibration lines, **White meadow** restores animated grass, **Porcelain plaza** uses warm daylight and **Dusk workshop** adds sunset-lit metal panels. Each surface follows the camera as you pan, orbit and zoom. The sandbox remembers your selection. **Camera effects** controls atmospheric haze and tilt-shift on supported hardware. Adjust **Tilt-shift**, **Focus width** and **Haze density** independently.

- Click empty ground to return focus to the sandbox.
- Right-drag to orbit freely around either axis. Middle-drag or **Shift + right-drag** pans. Use the wheel, pinch or **+ / −** to zoom from 2% to 3200%. **P** switches projection, and **Home** resets the view in that mode. Choose **Isometric** in the Navigation window to snap to the isometric angle.
- Press **1** for Apps while in the sandbox. **Ctrl + Alt + A** or **Super + Space** opens Apps while using a Linux app. Press **2** for Windows, **F1** for Controls, **4** to tile and **5** to minimize a window.
- **System → Auto-hide dock** lets you keep the action dock visible. With auto-hide enabled, selecting a Linux app retracts the dock. Press **Esc** or click back into the field to bring it up. Use **Ctrl + 1–4** to switch workspaces and add **Shift** to move the active window.

Open **Apps → Builder** or press **B** with the world focused. The wireframe marks the 64 × 48 m build area. Each piece's footprint stays inside the rim. Choose an **Oak workbench**, **Studio chair**, **Reading lamp**, **Potted palm** or **Stereo** from the tray and click the floor to place it. Use **Select** to click a piece or drag it to a new spot. **Rotate** or **R** turns the preview or selected piece by 90°. Hold **Shift** for finer placement or press **Shift + R** to turn by 15°. Choose **Remove** or press **Delete** to remove the selected piece. **Esc** cancels a preview or drag, clears a selection, or closes Builder when idle. **Done** closes Builder and restores the chosen floor. The sandbox saves placed pieces and their angles in its profile under `Sandbox/builder.cfg`.

The browser runs inside Nooken's Wayland compositor. On Windows, it runs in WSL. Sandbox Firefox uses a persistent Linux profile for sign-ins and can restore the windows and tabs that were open when the game last stopped. Closing Firefox yourself keeps it closed the next time the game starts.

Open **Firefox** from Apps and visit **Gmail** or **YouTube** to bring its live tab into the sandbox. Gmail uses a mailbox, and YouTube has a projector with a floating screen. Click a device to expand the browser window, drag to move it or **Shift + drag** to rotate it. Use **Show on device** to put the live tab back in the world.

The circular stage stays in the world and remembers its pose. Drag the stage or **Shift + drag** to turn it independently of the browser device. The four 3D performers appear when the supported video plays, wait on pause and retract when playback ends. While its video is visible in the active Firefox tab, the stage also projects the live player area above the band. Firefox continues to play the audio. Open **Apps → Band cues** to mark entrances and rests at the playhead. The sandbox saves these cues per profile. **Import MIDI** reads a local file for visual cues. Manual cues take precedence for their part. The performers use a playback-driven motion pattern until you give them cues.

In **Settings → Desktop**, **Background click** defaults to minimizing the active window when you click empty ground. Choose **Keep windows open** to return focus to the world with your windows still visible.

Use **Settings → Dock settings** to search installed Linux apps, pin their original icons and reorder or remove pins. The dock follows the same auto-hide setting for app pins and actions.

Choose **Settings → Window layout** per workspace. **Windows** gives you floating windows with edge snapping. **Hyprland** uses resizable splits, **Niri** scrolls a horizontal strip, and **Tiled** puts windows in an even grid. Press **4** to switch between Windows and the last tiling layout for this workspace.

The sandbox uses the shared idle pacing settings in `[world.rendering]`. By default a still floor draws at 30 FPS, or 48 FPS with animated White meadow. Input, visible hosted windows, live browser screens and band performances restore the active cadence. On native Linux, `preferences.display.battery_saver` and `display.window.battery_frame_cap` limit active rendering to 60 FPS by default while the system is discharging.

Use `scripts/launch/sandbox-dev.sh prepare` to stage a cached QA build, `check` to run its game suites with disposable profiles, `guide` to regenerate the hub preview, and `play` to open the sandbox. Pass `--help` for the available arguments.

Use `scripts/performance/sandbox.sh BUILD RESULTS` inside a Linux Wayland session to benchmark a prepared runtime. Set `GODOT` to the engine used by both builds. The runner opens a disposable profile and measures the same idle, orbit and synthetic projector workloads without starting Firefox. Its JSON log includes viewport draw cadence, frame percentiles and CPU and GPU render times. Use the runner’s `--help` for workload, resolution and frame cap options.

<br>

<p align="center">
  <a href="assets/readme/nooken-wordmark.svg#gh-light-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-light-mode-only" width="100%" alt="Nooken wordmark"></a>
  <a href="assets/readme/nooken-wordmark.svg#gh-dark-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-dark-mode-only" width="100%" alt="Nooken wordmark"></a>
</p>
