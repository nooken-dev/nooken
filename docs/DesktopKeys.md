# The Linux desktop in Puffin Bay

Press **Super + Space** to find an app or a running window on the current computer. In WSLg, try **Ctrl + left Alt + Space** first. For mouse access, click the four squares beside the camera on the island. The dock also shows a Launcher **+** while this computer has no open apps.

![Launcher on a new island showing the search field, workspace number, installed apps and keyboard hints](evidence/desktop/launcher.png)

## Try a three-window desk

1. Search for Firefox and press **Enter**. Open the launcher again, type `editor`, and press **Enter**. Click the layout icon next to the island button in the dock and choose **Dwindle**.
2. Use **Super + Left** to focus Firefox, then **Super + Shift + Q** to start Calculator. The new app splits Firefox's pane. The editor keeps its full height.
3. Press **Super + J** to turn the split. Drag a divider to resize both sides. Double-click the divider to center it. **Super + Shift + arrow** swaps panes without moving keyboard focus to the other application.
4. Move the active app to workspace 2 with **Super + Shift + 2**. Use **Super + 1** to return. The dock shows workspaces with open apps. Click a workspace number or name to switch directly.
5. Press **Super + P** to start Focus. Keep scrolling or typing, or open another app. Press the same keys to bring the island back behind your work.

The window controls follow the [Omarchy defaults](https://omarchy.org/manual/hotkeys/). Super is the Windows key on a PC keyboard. Puffin Bay receives only shortcuts the host passes through. It never installs global key hooks or changes the host's keymap.

## Change shortcuts on native Linux

Press **Windows + K** or choose **Settings → Controls → Keyboard shortcuts**. The dock’s layout menu also includes **Keyboard shortcuts**. You can always reach Settings with **Esc** while walking on the island with your hands free.

- Choose **Windows**, **Alt**, **Ctrl** or **Ctrl + Alt** under **Super key**. This swaps the selected modifier with Windows in Puffin Bay’s bindings, including edits. Check the keycaps for the exact combination, especially for shortcuts that already use Ctrl or Alt. Right Alt stays available for typing.
- Search by action or combination, or pick a category. Click a row or use the arrow keys and **Enter**, then press the new combination. For a drag or wheel action, hold a modifier and click or scroll. Movement takes a single key so you can still hold Shift to run.
- **Esc** cancels recording. **Replace** clears a conflicting shortcut and assigns the new one. **Unassign** removes just this binding. **Default** restores it. The **Customized** filter shows overrides. **Restore defaults** resets all shortcuts and Super together after confirmation.
- Changes save automatically in the local profile. The focused app receives ordinary keystrokes, including **Esc**, **F8**, **F9**, and **F11**. Puffin Bay keeps its desktop commands on separate bindings. Island and Build shortcuts apply when you’re using the game.

The system shortcuts include **Super + Esc** for System and **Super + Ctrl + L** for lock. **Super + Ctrl** with **A**, **B**, **N**, **D** or **P** opens audio, Bluetooth, Wi-Fi, display settings or power. On a dedicated Sway session, let the game receive **Super + L** for layouts. Keep your session’s lock handler, lid and power-button rules enabled.

Windows and WSLg retain the shortcut guide and optional Ctrl + left Alt prefix described below.

## Find things

| Action | Keys |
| --- | --- |
| Open the Launcher | **Super + Space** or **Ctrl + Alt + K** |
| Open a new window from an App result, or focus an existing window from Windows | **Enter** |
| Open another window of the app selected under Windows | **Shift + Enter** |
| Move through results | **Up / Down**, **Tab / Shift + Tab**, **Page Up / Down** or the wheel |
| Return from the launcher | **Esc** |
| Browse all installed apps | **Super + Alt + Space** or **Ctrl + Alt + A** |
| Find windows and recent apps across computers | **Ctrl + Alt + K** |
| Search keyboard shortcuts | **Super + K** or **Ctrl + Alt + /** in WSLg |
| Open a terminal | **Super + Enter** |
| Open the selected computer's browser | **Super + Shift + B** or **Super + Shift + Enter** |
| Open Files | **Super + Shift + F** |
| Start the editor or calculator | **Super + Shift + N** or **Super + Shift + Q** |
| Open T3 Code | **Super + Shift + A** or **Super + Ctrl + Enter** |
| See agent activity | **Super + Ctrl + X** |

In All apps, choose **Grid** or **List**. Puffin Bay remembers that view for your island. Use the arrow keys to pick an app, **Page Up / Down** to browse more, **F5** to refresh, and **Shift + Enter** to open a new window. Manage custom app entries in **Settings → Desktop & HUD → App shortcuts**.

Search for `finder`, `files` or `file manager` for Files. On Linux, Puffin Bay prefers [GNOME Files](Linux.md#files-inside-the-game) inside the current computer. When Files is unavailable it can use an installed file manager or the active corner's project drawer. Closing the drawer returns you to the same app and keeps Focus on if you were using it.

On WSLg, **Ctrl + left Alt** is an additional prefix for common actions such as Space, arrows, Shift + arrows, numbers, Shift + F, J, T and P. In the keyboard guide, toggle **Use Ctrl + Alt** to change this preference. Right Alt is reserved for AltGr. **Ctrl + Alt + K** opens the Launcher and **Ctrl + Alt + A** opens All apps. Bindings that need a further Ctrl or Alt, and app editing shortcuts, use Super. If a host shortcut takes precedence, open the Launcher from the dock.

## Arrange windows

Drag the title bar to move a floating app or swap tiled apps. Double-click it to maximize or restore. Set the title bar, border, corner radius, and shadow under `[desktop.windows]`. With the title bar off, hover the upper window edge at the controls corner to reveal Minimize, Maximize or Restore, and Close. You can also press **Super + W** or right-click the app’s dock icon and choose **Close app**. Drag a Wayland app’s own draggable area, such as the empty space beside Chrome’s tabs, to move it. [game.toml](../game/game.toml)

Drop a floating window at an edge to snap it, or at the top to maximize it. Pull it away to restore its previous size under the pointer. **Super + left-drag** moves it from anywhere in the window, and **Super + right-drag** restores and resizes it. Press **Super + Shift + Esc** to restore a maximized window. Reduce motion skips the settling animation.

| Action | Keys or gesture |
| --- | --- |
| Cycle through dock apps from left to right or right to left | **Super + Right / Left** |
| Focus a pane above or below | **Super + Up / Down** |
| Swap tiles or nudge the focused floating window | **Super + Shift + arrow** |
| Move or resize from inside a window | **Super + left drag** or **Super + right drag** |
| Flip the nearest split or choose the next split with one window | **Super + J** |
| Float or retile one window | **Super + T** |
| Cycle window layouts | **Super + L**, add **Alt** to reverse |
| Decrease or increase width | **Super + − / =** using the two physical keys after 0 |
| Adjust height | Add **Shift** to the width keys |
| Resize by 25 or 300 pixels instead of 100 | Add **Alt** or **Ctrl** |
| Save or restore width for this session | **Super + Alt + Home** or **Super + Home** |
| Fill the viewport or maximize with the dock | **Super + F** or **Super + Alt + F** |
| Open screen layout, show statistics, or toggle game fullscreen | **Super + F8 / F9 / F11** |
| Cycle dock apps on this workspace | **Alt + Tab** or **Ctrl + F8**, add **Shift** to reverse |
| Minimize or ask the app to close | **Super + M** or **Super + W / Q** |
| Switch workspace, 0 selects 10 | **Super + 1–0** |
| Move a window and follow it | **Super + Shift + 1–0** |
| Move it and stay here | **Super + Shift + Alt + 1–0** |
| Cycle workspaces or go back to the last one | **Super + Tab** or **Super + wheel**, add **Shift** to Tab to reverse. **Super + Ctrl + Tab** goes back. |
| Escape in the app | **Esc** |
| Leave app fullscreen, then return to the island | **Super + Shift + Esc** |

Every computer starts with workspace **1**. Number shortcuts open a workspace or move an app to it, up to **10**. A workspace appears in the dock when it gains its first app and disappears when it loses its last. A minimized app still counts as open. Each workspace shows its saved name or number. Bold text marks the active workspace. Select it again to open **Rename workspace** and other options.

Returning to the island clears the active highlight. Select a workspace to reopen it. Maximized windows keep their size when you return to them.

The dock shows only apps in the active workspace. In **Customize dock**, the row follows the pointer while you drag, and items slide into their new positions on drop. Drag **Applications** to place all their windows together, including minimized ones. Move the block to **Hidden** to remove their dock buttons. Set **App titles** to **Always show** or **Always hide**. Place a **Splitter** where you want a new outlined group to begin. Use **Divider** for a line between items in the same group.

The island dock lines up with the HUD shortcuts by default. In Stock settings, **Island distance from the selected edge** and **App-view distance from the selected edge** set its two positions. The HUD exit and return times control how quickly it moves between them.

For the lowest app latency on WSLg, use **F11** on the island to enter game fullscreen. Focus a window and press **Ctrl + left Alt + F** to fill the game, then **Ctrl + left Alt + P** to pause the island. These toggles are independent. Keep **F9** closed when testing [fullscreen delivery](LinuxPerformance.md#fullscreen-apps-at-3840--1600).

Choose a default under **Settings → Desktop & HUD → Window layout**. New desks and desks without a custom layout follow it. Choosing a layout in the dock or cycling with **Super + L** saves a choice for the current desk. To follow the global setting again, choose **Layout → Window layout → Use default** from the dock.

**Dwindle** divides the focused pane along its longer side within minimum size constraints. Each pair has its own divider. **Tiled** keeps a regular grid. **Floating** allows overlap and edge snapping. **Niri** arranges tiles on a horizontal strip. Opening another column keeps the other columns at their current widths. Moving between them keeps the same application, browser profile, project folder and account. The live window arrangements and page membership last for the session. The desk's layout choice and main split preference survive a restart.

### Scroll windows in Niri

Choose **Niri** from **Window layout** in the dock. **Super + Left / Right** follows the dock order and scrolls the selected window into view. **Shift + wheel** moves between columns. Hold **Super** and drag with the middle mouse button to pan the strip. Each numbered workspace has its own strip.

**Super + J** stacks the focused window with its neighbor or moves it back to its own column. Use **Super + Up / Down** to focus a window in a stack. Add **Shift** to an arrow to move a column or reorder a stack. Resize a column with **Super + − / =** or **Super + right drag**.

On the island, wear the visor with **V**. Use **Shift + E** to type directly on a screen under the pointer. **Super + Shift + arrows** nudges that screen in the camera plane and **Super + F** brings it into flat fullscreen. Removing the visor hides the screens. See [virtual screens](Linux.md#virtual-screens) for mouse gestures.

**Super + A / C / X / V** use the focused app's select all, copy, cut and paste commands. On PuffinBay WSL, **Ctrl + C / X / V** also carry text and images between Windows and the focused hosted app. Use **Ctrl + Shift + C / V** in the built-in Terminal, Codex CLI and OpenCode launchers.

## Focus

Use **Super + P** or **Focus mode** in the dock’s layout menu. While Focus is on, a gold moon appears in the dock. Click it to resume the island. The game pauses island motion, 3D drawing, physics, radio and in-game media, mutes the game mixer and scales down its 3D targets. Native windows keep their full 2D resolution, input and audio. The desktop can skip redraws when nothing changes. Inactive workspaces get slower animation callbacks and skip image transfers. Background tasks, agent messages, notifications and autosaves continue.

Minimizing the last window in Focus opens the launcher without waking the island. Esc from an empty launcher, leaving the desktop or entering a 3D activity restores the island. The scene remains in memory to avoid a reload. **Save in your apps before quitting Puffin Bay.** Quitting ends the nested Linux sessions.

This is a subset of Omarchy's desktop controls. The third layout is Puffin Bay's grid. Physical monitor routing, scrolling layouts, grouped tabs, scratchpads and OS power actions remain outside this nested desktop. See [measurements and reproduction](LinuxPerformance.md#focus-with-live-apps).
