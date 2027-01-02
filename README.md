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
- With the default dock, press **1** for Apps or **2** for Windows when the field has focus. **F1** opens Controls. **Super + Space**, **Ctrl + Alt + A**, and **Ctrl + Alt + K** open Apps from a focused Linux app.

Open **Apps → Builder** or press **B** with the world focused. The wireframe marks the 64 × 48 m build area. Each piece's footprint stays inside the rim. Choose an **Oak workbench**, **Studio chair**, **Reading lamp**, **Potted palm** or **Stereo** from the tray and click the floor to place it. Use **Select** to click a piece or drag it to a new spot. **Rotate** or **R** turns the preview or selected piece by 90°. Hold **Shift** for finer placement or press **Shift + R** to turn by 15°. Choose **Remove** or press **Delete** to remove the selected piece. **Esc** cancels a preview or drag, clears a selection, or closes Builder when idle. **Done** closes Builder and restores the chosen floor. The sandbox saves placed pieces and their angles in its profile under `Sandbox/builder.cfg`.

The browser runs inside Nooken's Wayland compositor. On Windows, it runs in WSL. Sandbox Firefox uses a persistent Linux profile for sign-ins and can restore the windows and tabs that were open when the game last stopped. Closing Firefox yourself keeps it closed the next time the game starts.

Open **Firefox** from Apps and visit **Gmail** or **YouTube** to bring its live tab into the sandbox. Gmail uses a mailbox, and YouTube has a projector with a floating screen. Click a device to expand the browser window, drag to move it or **Shift + drag** to rotate it. Use **Show on device** to put the live tab back in the world.

The circular stage stays in the world and remembers its pose. Drag the stage or **Shift + drag** to turn it independently of the browser device. The four 3D performers appear when the supported video plays, wait on pause and retract when playback ends. While its video is visible in the active Firefox tab, the stage also projects the live player area above the band. Firefox continues to play the audio. Open **Apps → Band cues** to mark entrances and rests at the playhead. The sandbox saves these cues per profile. **Import MIDI** reads a local file for visual cues. Manual cues take precedence for their part. The performers use a playback-driven motion pattern until you give them cues.

Clicking empty ground returns focus to the field. Under **Settings → Desktop → Background click**, **Minimize active window** also minimizes a focused floating window. Choose **Keep windows open** to leave it visible.

### Dock

Open **Settings → Dock**. **Auto** hides the dock while a windowed Linux app has focus. It returns when you click the field, release focus with **Esc**, or maximize the app in the work area. **Always show** keeps it visible during desktop use. **Hidden** removes it from view and leaves slot shortcuts active. Builder and app full screen hide the dock.

**Reserve space** gives the visible dock its own room. **Overlay windows** lets windows extend underneath it. **Slide** moves the dock, **Stagger** moves icons at different rates, and **Fade** changes opacity. Choose **None** for an immediate change. **Duration** ranges from 80 to 600 ms and defaults to 220 ms. **Reduce motion** makes dock changes immediate.

Open **Dock settings**, select a slot, and choose a built-in action or installed Linux app. **Add slot** adds an empty position. Choose **Empty** or press **Delete** on a slot to clear it. Assigning an existing shortcut to another slot clears its old position. **Enter** on a selected slot takes you to search. Type a query and press **Enter** to assign the first match. **Back** returns to Settings.

Press **1–8** to use the corresponding slots when the sandbox has keyboard focus, including when the dock is hidden. Click the dock to use slots beyond 8 and scroll sideways when icons run out of room. All workspaces share the saved dock, and apps pinned before the slot editor appear after the eight default slots.

### Windows and workspaces

Choose **Settings → Window layout** per workspace. **Windows** gives you floating windows with edge snapping. **Hyprland** splits the focused pane when another window opens. Drag a divider in Hyprland or Tiled to resize the adjacent windows as you move the pointer. Release to keep the new split or press **Esc** to restore the previous split. **Niri** arranges windows in scrollable columns. Hold **Shift** while scrolling over a window, or hold **Super** while middle-dragging, to pan between columns. **Tiled** arranges windows in a grid. With the default dock, press **4** to switch between Windows and the last tiling layout for this workspace.

Drag a floating window by its title bar or resize it by an edge. Drag a tiled title bar onto another window to swap them. Double-click a floating title bar to maximize or restore. **Super + left drag** moves or swaps a window from its content area. **Super + right drag** resizes a window or adjusts the column width in Niri.

Tiled title bars offer **Close**. A tiled window has **Select** and **Close** in the Windows list, and its dock **Hide** action is disabled. Floating a tile gives it **Minimize** and **Maximize**.

Resizable Linux apps receive new sizes while you drag. The latest app image fills the window while the app draws at its new size. Fixed-size apps retain their aspect ratio.

Open **Settings → Keyboard shortcuts** or press **Super + K** to see or change your bindings. **Super** defaults to the Windows key. In WSLg, **Ctrl + left Alt** can stand in for **Super** when Windows intercepts it. With default bindings, **Ctrl + left Alt + /** opens the shortcut editor. The alias supports **Shift**, and **Right Alt** remains available for AltGr. Use **Super** or a custom binding for chords that also require **Alt** or **Ctrl**.

| Default shortcut | Action |
| --- | --- |
| **3**, **Alt + Tab**, or **Ctrl + F8** | Focus the next window. **Alt + Shift + Tab** or **Ctrl + Shift + F8** goes back. |
| **Super + Left / Right**, **Super + Up / Down** | Cycle in dock order with Left and Right. Focus a window above or below with Up and Down. Add **Shift** to swap or move. |
| **Super + T**, **Super + J** | Float or retile the active window. Flip the split in Hyprland or toggle stacking in Niri with **J**. |
| **Super + L**, **Super + Alt + L** | Cycle layouts forward or backward. |
| **Super + − / =** | Adjust width in 100 physical pixel steps. Add **Shift** for height, **Alt** for 25 px steps, or **Ctrl** for 300 px steps. |
| **Super + Alt + Home**, **Super + Home** | Save the active window’s width and restore it. |
| **5** or **Super + M**, **Super + W** | Minimize the active floating window or close the active window. |
| **Super + F**, **Super + Alt + F**, **Super + Ctrl + F** | Fill the screen with the window, maximize a floating window within the work area, or send **F11** to the app. **Super + Shift + Esc** restores an expanded window or returns focus to the field. |
| **Super + 1–9 / 0** | Go to a numbered workspace. **0** selects workspace 10. Add **Shift** to move the active window and follow it, or **Alt + Shift** to send it and stay. |
| **Super + Tab**, **Super + Shift + Tab**, **Super + Ctrl + Tab** | Cycle through occupied workspaces forward or backward, or return to the previous workspace. Scroll with **Super** held to cycle. |

Click a numbered workspace in the status bar, or use **Ctrl + 1–9 / 0**. Add **Shift** to the Ctrl shortcut to move the active window and follow it. A dot marks a workspace with open windows. Click an app tab to restore or focus it.

### App window appearance

Open **Settings → App windows** to jump to **Frame**. Scroll for **Shadows** and **Tiling**. Change border visibility, width, corner radius and color. **Palette** uses the desktop border color, **Accent** uses the current action accent, and **Custom** accepts `#RRGGBB`, `#RRGGBBAA` or a `$variable`. The swatch previews your input. Press **Enter** or leave the field to apply it. Hosted app windows hide the title bar by default. Hover at the top edge of a focused app to reveal its icon, title and available controls or enable **Show title bar** to keep it visible. Use **Super + left drag** to move the app from its content. Tools, dialogs and apps with a return-to-device action show a title bar in their normal frame.

**Shadows** controls visibility, quality, size and opacity. **Tiling** controls floating-window edge snapping, snap distance, tile gap and outer margin. Drag a snapped window away from the edge to restore its previous size. Frame changes apply to open windows and are saved in the sandbox profile. Layout changes, window transitions and Niri scrolling follow the shared motion settings. **Reduce motion** makes them immediate.

The sandbox uses the shared idle pacing settings in `[world.rendering]`. By default a still floor draws at 30 FPS, or 48 FPS with animated White meadow. Input, visible hosted windows, live browser screens and band performances restore the active cadence. On native Linux, `preferences.display.battery_saver` and `display.window.battery_frame_cap` limit active rendering to 60 FPS by default while the system is discharging.

Use `scripts/launch/sandbox-dev.sh prepare` to stage a cached QA build, `check` to run its game suites with disposable profiles, `guide` to regenerate the hub preview, and `play` to open the sandbox. Pass `--help` for the available arguments.

Use `scripts/performance/sandbox.sh BUILD RESULTS` inside a Linux Wayland session to benchmark a prepared runtime. Set `GODOT` to the engine used by both builds. The runner opens a disposable profile and measures the same idle, orbit and synthetic projector workloads without starting Firefox. Its JSON log includes viewport draw cadence, frame percentiles and CPU and GPU render times. Use the runner’s `--help` for workload, resolution and frame cap options.

<br>

<p align="center">
  <a href="assets/readme/nooken-wordmark.svg#gh-light-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-light-mode-only" width="100%" alt="Nooken wordmark"></a>
  <a href="assets/readme/nooken-wordmark.svg#gh-dark-mode-only"><img src="assets/readme/nooken-wordmark.svg#gh-dark-mode-only" width="100%" alt="Nooken wordmark"></a>
</p>
