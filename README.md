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

From a development checkout, run [Sandbox.cmd](scripts/launch/windows/Sandbox.cmd) on Windows or `bash scripts/launch/linux.sh --white-sandbox` on Linux. You can also play [sandbox.tscn](game/sandbox/sandbox.tscn) in Godot 4.8. The experiment opens directly in a white meadow with its own profile. The regular launcher still opens the island.

- Walk with **WASD** or the arrow keys. Hold **Shift** to run, click to set a destination or drag to steer. Use **Q** and **R** to orbit, the wheel to zoom and **Home** to reset the view.
- Press **1** for Apps, **2** for Windows or **F1** for Controls. Try Navigation and Controls together, then press **4** to tile. Press **5** to hide a window and select its title in the top bar to restore it.
- Use **Ctrl + 1–4** to switch workspaces and **Ctrl + Shift + 1–4** to move the active window. **Esc** hands input back to the field. Click the clock for a calendar or the system icons for display and motion controls.

The two built-in tools work without an app host. Linux can launch clients through Nooken's compositor. On Windows, **Choose a window** shares an open application with the sandbox. Detaching it keeps the original application running.

<br>

<p align="center">
  <a href="assets/readme/nooken-wordmark.svg#gh-light-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-light-mode-only" width="100%" alt="Nooken wordmark"></a>
  <a href="assets/readme/nooken-wordmark.svg#gh-dark-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-dark-mode-only" width="100%" alt="Nooken wordmark"></a>
</p>
