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

Keep the checkout on the Linux filesystem when developing in WSL. Run `bash scripts/launch/linux.sh --white-sandbox` from the game repository. On Windows, [Sandbox.cmd](scripts/launch/windows/Sandbox.cmd) opens the same Linux launcher. It looks for `~/src/nooken-hub/nooken` in the **Nooken** distribution. Set `NOOKEN_WSL_PROJECT` and `NOOKEN_WSL_DISTRIBUTION` for a different Linux checkout or distribution. The meadow has a separate profile and build cache.

- Walk with **WASD** or the arrow keys. Hold **Shift** to run, click to set a destination or drag to steer.
- Right-drag on the meadow to orbit a full 360° and tilt. Middle-drag or **Shift + right-drag** pans freely. The wheel, pinch, or **+ / −** zooms from 50% to 200%. **Home** or **8** restores the starting angle, zoom and player following. **Q** and **R** are keyboard alternatives for turning.
- Press **1** for Apps, **2** for Windows or **F1** for Controls. Try Navigation and Controls together, then press **4** to tile. Press **5** to hide a window and select its title in the top bar to restore it.
- Use **Ctrl + 1–4** to switch workspaces and **Ctrl + Shift + 1–4** to move the active window. **Esc** hands input back to the field. Click the clock for a calendar or the system icons for display and motion controls.

Apps lists the tools and Linux applications available through Nooken's Wayland compositor. On Windows, these apps run inside WSL. On native Linux, they run in your Linux session. Navigation and Controls also work when playing [sandbox.tscn](game/sandbox/sandbox.tscn) directly in Godot 4.8.


Open **Firefox** from the sandbox Apps menu and navigate to YouTube. The live browser screen appears in the meadow. Click the device to expand the same Firefox window from its screen. Drag the frame to move it or hold **Shift** while dragging to turn it. The device controls let you place it using the mouse or arrow keys, turn it by 30°, or reopen the browser window. Choose **Show on device** in that window’s title bar to return to the field. Switching away from YouTube restores the floating browser. Returning to the YouTube tab reuses the device’s pose for that window.

<br>

<p align="center">
  <a href="assets/readme/nooken-wordmark.svg#gh-light-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-light-mode-only" width="100%" alt="Nooken wordmark"></a>
  <a href="assets/readme/nooken-wordmark.svg#gh-dark-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-dark-mode-only" width="100%" alt="Nooken wordmark"></a>
</p>
