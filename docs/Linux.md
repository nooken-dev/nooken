# Nooken on Wayland

Nooken runs as a nested compositor inside a Wayland or WSLg login session. It manages its own app windows, including programs started in its terminals. Apps keep running as you walk away. Their 3D screens appear only when the character wears the headset. The host desktop manages windows launched from the host session.

## Play

Use the Linux player on a Wayland desktop or inside WSLg. For Omarchy, Arch or Ubuntu, follow the [installer and first-run guide](LinuxInstall.md) to choose alongside or dedicated boot. [Linux performance](LinuxPerformance.md) describes the WSLg setup for a high-refresh display. [scripts/launch/windows/Wayland.cmd](../scripts/launch/windows/Wayland.cmd) starts the Linux player in the Nooken development distribution.

The Fedora 45 portable executable starts fullscreen. If Vulkan crashes during startup, it retries once with OpenGL and keeps the trial or installation choice you already made.

On the configured Windows PC, open **Start** and search for **Nooken**. The shortcut opens the last committed Linux build with MCP enabled. To launch the same build from PowerShell, run

```powershell
wsl.exe -d Nooken --cd ~/nooken --exec /bin/bash scripts/launch/play.sh
```

To recreate the shortcut on this PC, run [install-start-menu.ps1](../scripts/launch/windows/install-start-menu.ps1) in Windows PowerShell. The first launch builds a private snapshot of the local Git commit. The launcher keeps installed revisions under `~/.local/opt/nooken/player`. Put local overrides in `game/game.local.toml` or set `NOOKEN_GAME_CONFIG` to the path of a TOML patch. Use `bash scripts/launch/linux.sh` for uncommitted development.

On a configured Linux desktop, run `bash scripts/launch/linux.sh` inside the repository. [Live agent controls](../platform/linux/mcp/README.md) are on by default and follow `game.session.agent_tools_enabled` in [game.toml](../game/game.toml). The WSL distribution is only a development host. The regular WSLg and Linux desktop launches use the Linux Godot executable, Wayland display driver, Rust extension and Linux applications.

## Computer profiles

Open an island computer to get its own desktop window. Its apps, browser profiles, and window layout follow that physical computer. Apps stay open when you return to the island. **Resume windows** brings back the live windows or reopens the saved apps after a restart. Browser tabs and other document state are restored by the apps that saved them.

To transfer a profile, use **Save and close apps** on each computer that has open windows. Open **Copy profile…** on the source, choose a destination and confirm. The destination receives an independent copy of the source’s browser profiles, app settings and saved windows. Project folders and files stay where they were. Some apps use the Linux login’s system services and may ask you to sign in again.

## Game updates

Start the x86-64 Linux player with `bash scripts/launch/play.sh`. Open **Settings → System → Game updates** to see the running revision and check for a newer tagged game release, including betas.

- **Download GitHub build** installs the compiled Linux player from GitHub Actions. The ZIP includes both native libraries and two patched Godot executables in `build/engine`. The editor (`godot`) imports assets, and the release template (`godot-run`) runs the prepared island.
- **Build on this device** downloads the source ZIP from the same release and uses the [local build tools](#build-on-linux). It reuses the installed engine directory when available.

An explicit `GODOT` always takes priority. Preflight and normal play look for a [private release template](#optional-godot-48-wayland-fixes) first, then the packaged one. Each needs its own current Wayland capability markers. Older installations can keep using an editor. The launcher prefers the private editor unless the package adds direct fullscreen moves or the Wayland shutdown fix. Both engines use the prepared project's `game.toml`, `config.d` and local patch. A `game.toml` beside the executable does not replace the project's settings.

Both choices verify the published SHA-256 and start the candidate with a temporary island. Once it is ready, **Restart to update** saves the current island, closes the game and starts the candidate. If startup fails, the launcher reopens the previous revision. The launcher's `update.log` records build and preflight results.

Public downloads work without signing in. If your installed updater still looks for a `dev-<commit>` release, install the new tagged build once to switch to tagged updates. The updater can use `gh auth login` on Linux or the Windows GitHub CLI login in WSL. On a dedicated player, you can also store a fine-grained token with **Contents** read access in `~/.config/nooken/github-token` with mode `0600`.

The managed player installs the Nooken MCP command and skill links for local agents. They follow the installed revision when the update starts successfully. [Reconnect an existing agent session](../platform/linux/mcp/README.md#connect-a-client) to refresh its tool list.

Right-click an installed app in **All apps**, the **Launcher** or the island HUD to edit its keyboard shortcut. You can also press **Shift + F10** on a selected app or choose **App keyboard shortcut** from its dock menu. Type or record a letter from **A** to **Z** with optional Ctrl, Alt, Shift or Super. If a game action already uses it, **Replace shortcut** gives the key to the app until it is removed or changed. The shortcut works on the island and desktop. Its keycap appears at the top right of grid tiles, at the right end of list and search results, and at the lower right of HUD buttons. On WSLg, **Ctrl + left Alt** can stand in for Super when Windows owns the combination.

### Publish a game release

After merging the release commit, push a new version tag. Use a suffix such as `-beta.1` for a prerelease.

```sh
git fetch origin main
git tag -a v1.2.3 origin/main -m 'Nooken v1.2.3'
git push origin v1.2.3
```

GitHub Actions publishes the Linux player and game source ZIPs together after the Linux boot test passes. Official add-ons are published separately through [Nooken Plugins](https://github.com/nooken-dev/nooken-plugins/releases).

## Wi-Fi and Bluetooth

Open **Settings → Connectivity**. The Linux player reads the current state when you open a tab. Choose **Scan** to update the list. Scanning and connection requests run in the background.

- **Wi-Fi** uses NetworkManager with `nmcli` on a managed Wi-Fi interface, or standalone iwd with `busctl` and libsystemd. The player prefers a connected interface. Select **Connect** to join a network or reuse its saved profile. Configure new enterprise and WEP profiles with the system tools first. The system manages saved passwords. The game keeps passwords out of island saves, command arguments and logs.
- **Bluetooth** uses BlueZ and `bluetoothctl` from `bluez-utils` on Arch. Put the accessory in pairing mode, scan, check its address and choose **Pair**. Select **Connect** if it stays disconnected. Devices that need a PIN or a code comparison may require the system’s pairing agent. The player uses the default controller.

These controls use the signed-in user’s permissions. Turning off a radio, disconnecting or forgetting a connection can also interrupt remote sessions and input devices. WSLg uses the host’s Wi-Fi and Bluetooth settings.

## System controls

On native Linux, open **Settings → System → Computer settings** or select the sliders on the island or app shelf. The controls affect the signed-in desktop. On WSL, use Windows Settings for computer controls. Nooken’s System category still has language, game updates, backups and Quit.

- **Tray** shows running apps that publish StatusNotifierItem icons. Click an icon to activate it or use its menu for app actions. The tray uses the Linux desktop session bus, Python 3, PyGObject and GdkPixbuf. It can follow an existing watcher and monitor the private buses of island apps. Icon lists refresh while the tray is open.
- **Sound** controls the default speakers and microphone independently through PipeWire and `wpctl`. Choosing a default device requires `pactl`. An app using a specific device may keep that choice.
- **Power** reads the computer’s power supplies from Linux. An AC-only laptop shows AC power. A battery adds a charge bar, percentage and status. Mouse and keyboard batteries are excluded. Screen brightness uses `brightnessctl` and the available profiles come from `powerprofilesctl`.
- **Lock** uses the selected Linux lock screen. **Sleep** waits for the locker to confirm that Wayland has secured the session. Sleep, restart and shutdown require confirmation and respect system inhibitors.

### Linux lock screen

Open **Settings → System → Computer settings → Power → Lock screen**. The native Linux player installs `~/.local/bin/nooken-lock` alongside the game. **Nooken** centers the stacked pixel logo above the password field and accepts your Linux account password through PAM. It locks every Wayland output and uses the active keyboard layout. Press Enter to unlock or Esc to clear the password. **System default** keeps Swaylock on Sway and Omarchy's built-in locker in the Omarchy shell. Available alternatives appear in the same menu.

Nooken requires a compositor that supports [Wayland session lock](https://wayland.app/protocols/ext-session-lock-v1). Omarchy's installed `omarchy-lock-password` PAM policy works out of the box. On other distributions, install a root-owned `/etc/pam.d/nooken-lock` with a password authentication and account policy. For Arch, use `auth include system-auth` and `account include system-auth`. For Debian or Ubuntu, use `@include common-auth` and `@include common-account`. WSLg uses the Windows session lock.

When the Linux desktop reports a secure lock, Nooken fades its game audio and pauses simulation, media and rendering until you unlock. Apps running in the desktop keep their own sessions.

The Linux desktop remembers this choice in `~/.config/nooken/lock-provider.json`. It takes effect on the next lock and is shared across island profiles. To select another installed locker, put an executable named `lock-command` in that same directory and select **Custom locker**. That executable receives `--ready` and must exit successfully only after the compositor confirms the session is locked. Use the locker’s supported readiness option and launch it independently of the adapter process.

#### Desktop shortcut, idle and lid

Use `~/.local/bin/nooken-lock --ready` as the command for the existing desktop lock shortcut and lid binding. The command reads your selected locker each time and works with the game closed. Point the existing idle manager's lock and suspend handlers at the same command so they agree with the shortcuts. For Sway, replace the existing lock command and preserve the other options in the current swayidle invocation.

```text
set $lock ~/.local/bin/nooken-lock --ready
bindsym Mod4+l exec $lock
bindswitch --locked lid:on exec $lock
exec swayidle -w lock '$lock' before-sleep '$lock'
```

Restart the existing swayidle instance or sign out and back in after changing its command. Keep a single idle manager. On Hyprland with hypridle, set `lock_cmd` to the same command, set `before_sleep_cmd = loginctl lock-session` and use `inhibit_sleep = 3`. [swayidle manual](https://manpages.debian.org/bookworm/swayidle/swayidle.1.en.html) · [hypridle settings](https://wiki.hypr.land/hypr-ecosystem/user/hypridle/)

In Omarchy 4's Hyprland session, the built-in shell also owns its lock and sleep triggers. The selector can call the Omarchy locker directly. To make an external locker system-wide there, route the user's Hyprland bindings and sleep handler to the command above and turn off the competing shell idle lock. Omarchy's own lock menu otherwise continues to call its shell locker. [Omarchy Shell Plugins](https://omarchy.org/manual/shell-plugins/)
- **Date & time** uses `timedatectl` to set the time zone, network synchronization and local time. Switch off automatic time to edit the clock manually.
- **Accounts** lists local login accounts. Use **Change password** for your own account. Administrators in `wheel` or `sudo` can edit display names, create standard accounts and reset passwords. Set a password after creating a user. Password changes and requests for administrator privileges open an interactive terminal. Enter passwords there and refresh the page after the command finishes.

Run `bash scripts/launch/linux.sh --test-system` to exercise the panel in a private test profile with simulated devices and session actions. This test leaves your computer’s settings and accounts alone.

## Working with windows

[Launcher, shortcuts and Focus](DesktopKeys.md) follow the main Omarchy controls. Press **Super + Space** to search, **Super + K** for shortcuts and **Super + P** for Focus. On WSLg use **Ctrl + left Alt + Space**, **Ctrl + left Alt + /** and **Ctrl + left Alt + P**. Click the four squares on the island or choose **+ → Launcher** in the dock.

On native Linux, Super defaults to the Windows logo key. Use **Settings → Controls → Keyboard shortcuts** to [change Super, search bindings, or reassign and clear shortcuts](DesktopKeys.md#change-shortcuts-on-native-linux).

Use **F11** on the island or **Settings → Display & graphics → Full screen** to switch display modes. On Wayland the game remembers your window size or maximized state while fullscreen. On WSLg it removes the old title bar and shadow surfaces before changing size, then creates a new frame when you return.

Right-click a shortcut in either right-hand corner or choose **Settings → Island HUD → Edit HUD**. **Devices** suggests wearables, paired gadgets and device controls for the top right. **App Shortcuts** suggests installed apps and island tools for the bottom right. Search either tab for a specific shortcut. **+** adds a shortcut. An arrow on a tile moves it from the other corner. Use the arrows in the list to reorder shortcuts and **×** to remove one. **Clear corner** empties the selected corner. **Remove all** clears both and hides the frame rate. Changes save automatically. Even with both corners empty, you can press **Esc** on the island to open Settings and choose **Island HUD → Edit HUD → Restore defaults**.

**Icon size** scales the HUD shortcut artwork and buttons. Set **Direction** independently in Devices and App Shortcuts to lay out a single row, a vertical stack, or both. Devices grow down and App Shortcuts grow up when a direction uses vertical space. Custom app artwork fills its shortcut by default. Turn on **Circles behind custom icons** to show a circular button around it.

On a Linux integrated GPU, try **Settings → Display & graphics → Low** for smoother movement or **Balanced** for more detail. Both keep the desktop and pointer at the window's full resolution. Use **3D render scale** to adjust the preset’s resolution from 50% to 100%. **Frame rate limit** caps the visible island. Automatic keeps the existing launch and battery limits. See [4K performance on Intel graphics](LinuxPerformance.md#4k-on-integrated-intel-graphics).

Choose **Settings → Controls → Mouse pointer → Glove** to use a white glove that points at buttons and grips objects during a drag. Choose **System** to restore the default. Text fields, resize handles and apps with their own cursor images retain their usual feedback.

Click the ground to walk to a destination, or hold and drag to draw up to 40 metres of trail. When the trail is full, Kitt finishes the walk at the marker. Release and press again to start another trail.

Click a computer to use its saved apps and workspaces. On the shared desktop, use **All apps** to choose another installed application. [Desk profiles](Corners.md)

Use a computer on the island and select **All apps**. Open **Google Chrome**, **Firefox**, **T3 Code** or another installed Linux application. Choose **Layout → Dwindle**, then **New → Mousepad** to split the focused pane. In **Settings → Desktop → Window layout**, set the default layout or choose **Top** or **Bottom** for the dock. The dock keeps that position when you focus an app or return to the island. Desks with a saved layout keep it until you select **Use default**. Click either app to type directly into it. The **F1 → App windows** guide has the controls.

The dock starts at the top in **Reserve space** mode, with app windows below it. Change the edge or visibility in **Settings → Desktop → Window layout**. The stock window has a 4 px black border, 12 px rounded corners, and shadows off. Hover at the top to see the title or at the upper corner to find the controls.

Edit `[desktop.windows]` to set the title bar, border width and color, corner radius, and shadow on open app windows. Saving applies the changes in about a second. For `border_color`, use `"palette"` to follow the desktop outline color, or supply a hex color or a `"$name"` variable from the palette. Tiled window spacing is controlled by `[desktop.layout].tile_gap_px`. [game.toml](../game/game.toml)

Drag the title bar to move a floating window or swap tiles. With the title bar hidden, hover the top edge to see the title. The fullscreen app view uses the whole display.

### Find a sound

Click the **gold equalizer** on the window shelf to see what is playing. When the shelf is empty, the button appears by the island clock. Click a title to open its player, switch computers or bring a minimized or detached window back. A speaker badge marks each playing app. The list also includes Cove Radio, records and in-game video players.

Use **Pause** and **Resume** for players with media controls. **Mute** silences only that app's active streams. The controls use the app's private MPRIS session and a launch-specific audio tag. Stream detection needs `pactl` and a PulseAudio server or PipeWire's Pulse service. On Arch, install `libpulse` and `pipewire-pulse`.

Each hosted app launch gets one row. For apps without media sessions, sustained playback appears after a brief delay, and idle streams and short notification sounds stay hidden. These players can still offer mute. When Chrome reports a single playing tab in a recognized English or Chinese tab strip, clicking its title selects that tab. Otherwise the game brings up the owning window.

### Appearance and typing

Open **Settings → Appearance**. **Dark** and **Light** switch the game interface immediately, including the HUD and the Files overlay. Nooken starts in Dark. **System** follows the desktop appearance when available and lets hosted apps choose their theme. Supported Linux apps and websites follow the preference, although some toolkits apply it when they launch. Appearance is saved separately from island lighting.

Copy and paste across Linux apps, computers and corners in the same game session. Use **Ctrl + C** and **Ctrl + V** in browsers and editors. Most terminals use **Ctrl + Shift + C** and **Ctrl + Shift + V**. Keep the source open for images, rich text, file lists and large copies. Nooken can retain a completed plain text copy up to 1 MiB in memory after the source closes. This clipboard has no history. Native Linux keeps app copies inside the game and can [paste text from the host](#dictation-on-native-linux) into the focused app.

Return to the island and press **Ctrl + V** to place a copy under the pointer. Open Pockets, a chest or an island USB drive to paste there instead. Plain text becomes a note, a single HTTP or HTTPS address becomes a web compass and pictures become photos. Copy up to 64 files of any type, including videos. For raw clipboard data over 64 MiB, copy the file itself. The game reads the selection only when you paste. Copy again inside an app after switching out to the host to use the in-game selection. The Paste button in Pockets still previews text and pictures.

The numeric keypad follows Num Lock. Turn it on for numbers and off for navigation. The operators and keypad Enter have their own key codes.

### Dictation on native Linux

Run the speech tool on the Linux desktop that runs Nooken. Click a text field inside a hosted app and use the tool's global shortcut. On the Nooken Sway login, these two tools can run together.

| Tool | Shortcut | One-time host setup |
| --- | --- | --- |
| [Voxtype](https://voxtype.io/docs/) | Press **Ctrl + Alt + D** to start, then press again to finish. | Install the daemon and a model. In `~/.config/voxtype/config.toml`, set `enabled = false` under `[hotkey]`, then `mode = "paste"` and `paste_keys = "ctrl+v"` under `[output]`. Sway runs `voxtype record toggle`. |
| [Superwhisper](https://superwhisper.com/linux) | Hold **Ctrl + Alt + S** while speaking, then release. | Choose a model and run `superwhisper shortcuts set hold "Ctrl+Alt+S"`. Use **Ctrl + Alt + Esc** to cancel on the Nooken login. |

Enable the installed tools' user services with `systemctl --user enable --now voxtype.service superwhisper.service` (omit any you haven't installed). The dedicated and portable Wayland logins start the graphical session for enabled services. On an existing desktop such as Hyprland, keep its shortcut manager. Bind Voxtype's toggle there and use Superwhisper's desktop setup. In both cases, the tools and their audio settings, models and history belong to your Linux account.

Other tools can put plain UTF-8 text on the host clipboard and send **Ctrl + V**, **Ctrl + Shift + V** or **Shift + Insert**. Nooken translates a paste into **Ctrl + Shift + V** for its terminal and terminal-based agents. The Sway login accepts GlobalShortcuts requests for **Ctrl + Alt + S**, **Ctrl + Alt + Shift + S**, **Ctrl + Alt + Shift + V** and **Ctrl + Alt + Esc**. Requests for **F9** or right Alt use **Ctrl + Alt + S** to keep game controls available. Only one tool can claim each shortcut.

Host paste requires a Wayland compositor with `ext-data-control-v1` or `wlr-data-control-unstable-v1`, such as Sway. The game reads up to 1 MiB of text on a paste shortcut, including one sent by a dictation tool. It clears the temporary offer on focus loss or after two seconds. A newer in-game copy takes priority. This does not import the mouse selection or send the transcript to the island. To make a note, copy the text in the app first. X11 and console sessions running via Weston do not provide this bridge. WSLg uses the Windows clipboard integration.

### All apps

Press **Ctrl + Alt + A** from the island or from a focused app. **All apps** is also available on each computer, through **F8**, and in the dock. The heading shows where your app will run.

- Search by name or keyword. Press **Enter** for the selected tile. Use **↑ / ↓** for rows, **Alt + ← / →** for columns and **Page Up / Page Down** for pages. **Esc** goes back to your window.
- **Open or resume** returns to an existing window. **New window**, **Shift + Enter** and the dock’s **+** open another window. Browsers opened this way on a physical computer can use separate profiles. Portable desktops keep using the shared browser profile.
- **Browser** opens the installed system browser by default. Choose Firefox or Chrome in the stock layout settings to prefer one of them. If the preference is unavailable, Nooken opens the system browser or another installed browser it can host.
- **Terminal** follows the desktop terminal preference where available. Nooken checks the terminal configured through XDG or the session environment, then uses an installed terminal such as Kitty, Foot, Konsole or Alacritty.
- Open the list again or press **F5** after installing or removing a program. Nooken reads Linux desktop launchers and icons on a background thread. It skips hidden, disabled, terminal-only and unusable entries. The desktop metadata stays in Linux. A selected program runs with the permissions of your Linux account.
- App tiles, HUD shortcuts, window lists, the dock and the backs of VR windows use installed application icons. CLI shortcuts use the system terminal icon when the tool ships without one.
- To use your own app icon, choose **Icon folder** or put a PNG, WebP or SVG up to 4 MiB in `$XDG_DATA_HOME/nooken/icons` (normally `~/.local/share/nooken/icons`). Name it after the app as shown in **All apps**, such as `Telegram.svg`, or use the app ID, such as `chrome.png`. Names are case-insensitive and an ID match takes priority. Press **F5** in **All apps** to apply additions, changes and removals. Removing the file restores the installed artwork.
- For a trusted program with no menu entry, choose **Add app → Choose program**, select a Linux executable, name it and click **Add shortcut**. This creates a link under `$XDG_DATA_HOME/nooken/shortcuts` (normally `~/.local/share/nooken/shortcuts`). Remove it from **Add app** to delete the link. The executable stays in place. Custom arguments belong in an installed desktop entry.
- Open the Launcher with **Super + Space**, **Ctrl + Alt + K** or the yellow plus in the dock. Search for an app by name and choose the **App** result to open a new window. Switch to **Windows** to focus or restore a particular window, or press **Shift + Enter** on it to open another. The Launcher also searches chats, files and saved profiles across desks. Recent and repeated app use raises suggestions.

### Virtual screens

The island starts with virtual screens hidden. While walking, press **V** or click the headset in the upper right to wear it. You can also equip it in the VR Headset plugin settings. This is a wearable for your character. No VR hardware is required.

The headset reveals the current workspace’s live, unminimized screens in the current area. Taking it off hides their 3D surfaces and disables their click targets. You can still use the dock and flat windows, and the apps keep running. Putting it back on restores the screens at their current positions. The physical computer, TV and other island objects remain in place.

**Settings → Integrations → Plugins → VR Headset** disables the wearable and its 3D controls during play. Re-enable it to restore the previous wear choice and screen placements.

| To | Use |
| --- | --- |
| Resume work on a computer | Select the app on the computer, or choose **Resume windows**. Click the desk name in the dock to pick a workspace or switch computers. |
| Open shared apps on the island | **Ctrl + L** opens your chosen browser, **Ctrl + T** opens T3 Code and **Ctrl + K** opens Mousepad. |
| Use shared profiles | Open an app from the island or a Portable desktop. **F8 → Personal apps** also uses those profiles. |
| Resume a project | From the island, press **Ctrl + Space** to resume this project or **Ctrl + Shift + 1–6** to switch to an assigned project. |
| Find another window | **Ctrl + Alt + K** or the magnifying glass in the dock. Search all computers by project, nickname, app, number, status, or active window title. Click the pencil to name a numbered profile. |
| Follow agent work | In the Launcher, choose **Agents** to find agent windows. Click an agent character to reopen its app. |
| Use the same app profile | Press **Ctrl + N** inside the browser or pull a tab away from the tab strip and release. Both windows share your session and cookies. Move, resize, minimize or close them independently. Drag a tab to the other window’s tab strip to put it back. |
| Open an isolated instance | From a physical computer, choose **+** in the dock or **F8 → New window**. |
| Minimize and restore | Click the active app in the dock to minimize it. A yellow line marks a minimized app. Click it again to restore it. Right-click an app for more window actions. |
| Switch focus | Click an app or its dock button. **Ctrl + F8** cycles through this workspace's apps. Add **Shift** to reverse. |
| Tile windows | Choose **Dwindle** to split the focused pane recursively or **Tiled** for the even grid. Choose **Niri** to browse a horizontal strip with **Shift + wheel**. Drag a title onto another tile to swap them. Drag the main divider where shown to resize both sides, or double-click it to reset. |
| Float and snap | Choose **Floating**. Drag a title to move, an outer edge to resize, a side to snap to a half or a corner to snap to a quarter. The top edge maximizes. **Esc** cancels a drag. |
| Drop an item onto the island | Drag a file from a hosted Wayland app or drag an image, selected text, or a link from the hosted browser. Release over visible scenery when **Copy here** appears. Switch to **Floating** if tiled windows fill your view. [Drop locations and Undo](IslandGuide.md#bring-files-into-the-world). |
| Maximize and restore | Double-click the title or use the expand button. Choosing another window restores the group. |
| Open one VR screen | Click a floating screen or point at it and press **E**. Only that app opens, centered at its current size. Other apps keep running. |
| Leave an app | **Super + Shift + Esc** returns to the island without changing your headset. In WSLg, use **Ctrl + left Alt + Shift + Esc** as an alternative. **Esc** goes to the app. Click a dock icon on the island to reopen the full desk in its saved layout. |
| Work in 3D | Right-click the app’s dock icon and choose **View on the island** to bring it in front of you with the headset. A new screen takes its proportions from the open app. Drag to move and scroll during the drag for depth. Drag an edge or corner to scale the screen and its live image together. The app keeps its original resolution. Right-drag left or right to turn through 360°. Hold **Shift** and right-drag up or down to tilt up to 20° either way. Screens stay level. **Shift + E** types directly on the screen under the pointer. |
| Arrange screens | With an app focused, open **Super + F8 → Arrange screens** (or **Wear VR headset**). From the island, use **F8**. **Gather here** centers the selected app and spaces the other active screens around it at their individual sizes. The camera pulls back when needed to show the group. Drag edges or corners or use the wheel to scale a screen. Use **Shift + wheel** for depth. Select **Done** to save the arrangement. |
| Add a screen | In Arrange, click **+** to the left, right or above the selected screen. Click the matching frame to choose an app or launch a new one. **Esc** in the picker discards the preview. Unused slots stay hidden. |
| Close an application | Click **×** to request a normal quit. The app can ask about unsaved work. Closing the last visible window on a workspace returns you to the game. **Detach** in the picker disconnects the display and leaves its app in that computer's **F8** list. |

Window titles take 28 to 32 physical pixels, even when the island UI scales up. App fullscreen hides the entire bar. On Wayland, hover over a link, text field or resize handle to see the app's cursor. Moving across tiles leaves the keyboard with the current app until you click another one.

Use **Settings → Desktop → Window layout → Window appearance → Corner radius** to shape the Nooken frame. Hosted Wayland apps such as Chrome draw square corners when they honor the compositor's edge hints. An app can still draw its own shapes inside that frame.

**Save work before quitting Nooken.** Quitting closes the hosted clients. A physical computer remembers the app profiles that were open, their workspaces, and whether they were minimized. Island objects, headset choice, saved files, named app slots, the selected desk, app sets, layout mode, split ratio, manual floating positions, snaps and 3D placements survive a restart. Use **Resume windows** on the computer or reopen a single **Recent** profile in Quick find.

### What a computer owns

The physical computer determines the app profile. Moving, renaming or assigning it to another corner keeps its apps. A project without a computer can use its **Portable** desktop. Previously saved desk profiles remain available from their original corner.

Firefox, Chrome, T3 Code, Mousepad and Calculator use separate app data for each computer and numbered instance. You may need to sign in to new profiles. The original Personal Firefox and T3 profiles stay in place. T3 manages its own projects and conversations. On supported T3 Nightly versions, the local workspace can open while the system keyring is busy. Nooken preserves the saved connection catalog if the keyring does not respond. The game does not import Windows conversations or open a project inside T3 on your behalf.

Player apps use your desktop keyring through their private session buses. The app's supervisor passes `org.freedesktop.secrets` requests to the keyring on your session bus so T3 Code, the GitHub CLI and other libsecret clients can keep their sign-ins across game restarts. Electron picks a keyring only on desktops it recognizes, so on Nooken it would keep sign-ins as plain text. T3 starts with `--password-store=gnome-libsecret`, and so does every Electron app you open from the app picker, such as the Claude desktop app. Nooken recognizes Electron by the `resources/app.asar` it ships beside its executable or that its launcher script starts. Other apps never receive the switch, and a `--password-store` already set in the app's desktop entry is kept. If your session bus cannot start a keyring, the supervisor reports it as unavailable at once. A keyring that is starting or restarting gets two seconds before requests fail. Disposable QA profiles use only their isolated services.

Terminal, Codex CLI, Claude Code and OpenCode start in the selected project directory, or in the Personal directory outside a work corner. Their shell and CLI settings stay with the physical computer. The Linux account supplies OS permissions and system services.

**F8 → Claude Code** opens the interactive CLI. Configure it in the Linux account that runs the game, including inside WSL. Use the app’s own session picker to resume work.

[Working agents](WorkingAgents.md) stay active when their Linux window is minimized. Click a worker or press **E** beside it to return to the right app. T3 Code and OpenCode automatically report work and input requests. Codex CLI reports a limited set of work states. Launch with `NOOKEN_T3_EVENTS=0`, `NOOKEN_OPENCODE_EVENTS=0` or `NOOKEN_CODEX_EVENTS=0` to disable the respective integration. Pip’s own Codex conversations work independently of these options.

**M → Files** opens the project drawer. Select a supported text file and choose **Open in Mousepad** to edit the original. Copying to Pockets or USB creates a separate island item. Quick find can open a folder by project name without listing its contents.

Use **+** in the dock for another independently managed window. Nooken allocates screens as apps, links and dialogs open. Minimized and detached apps can stay open while you launch others. A client's own secondary windows and dialogs share its Wayland display. The app's minimum size can require scaling or margins in a small tile. Use maximize for more room.

## Files inside the game

When you plug in USB storage, Nooken posts a notification and shows a USB stick icon while a volume is connected. Click it and choose **Open** or **Eject** for the drive you want. Wait for Nooken to say you can unplug it. If the drive is busy, close any files on it and try again. Native Linux uses [UDisks](https://storaged.org/udisks/docs/gdbus-org.freedesktop.UDisks2.Drive.html). In Nooken WSL, Windows-owned drives use [Windows safe removal](https://learn.microsoft.com/windows/win32/api/cfgmgr32/nf-cfgmgr32-cm_request_device_ejectw) and open in File Explorer when the drive is only available to Windows.

Open **Files** from Launcher with **Super + Shift + F** or **Ctrl + left Alt + Shift + F**. GNOME Files opens in the current computer and starts in its project folder. You can tile it, minimize it and find it again in Launcher. Its operating system actions, including moves and deletes, affect real files.

When Chrome is the Linux default app for a file, clicking the island copy opens it in the current Nooken Chrome profile with its tabs, extensions and sign-in.

Links in an app’s own scheme, such as `t3code://` after a browser sign-in, go to the copy of that app that is open in Nooken. With several copies open, the link goes to the one that last opened a web page, if that was in the past 15 minutes. Otherwise a copy on the computer the link came from is preferred, then the one you used last. If none is open, Nooken starts the app with its usual profile. Nooken does not pass these links to apps running outside the game.

Open, save and folder requests show the Linux file picker inside Nooken, using the same frame as other app windows. The Linux portal selects the picker. In sessions without a file picker portal, including a standard Nooken WSL installation, the game displays the standard GTK chooser. Press **Esc** or use the window’s close button to cancel. Managed Firefox and Chrome use the same chooser for uploads, downloads and **Ctrl + O**.

Ubuntu 24.04 users can run `bash platform/linux/install-files.sh` for the Files app in Launcher. The installer extracts a private Nautilus runtime into `~/.local/opt/nooken-files`. Set `NOOKEN_DISABLE_NAUTILUS=1` to skip that app integration.

## Build on Linux

Build and run the game as your regular Linux user. In a terminal, run `sudo apt update` before installing the dependencies below. When prompted, enter your Linux account password. If your WSL user has no sudo access, a distribution owner can use `wsl.exe -d Nooken -u root --cd /root` from PowerShell to administer packages, then `exit` to return to their regular account.

Use an x86-64 Linux Wayland session, Rust 1.94 or newer, and the Godot 4.8 Linux standard binary on PATH or at `~/.local/bin/godot`. The [compositor](../platform/linux/compositor/README.md#build) uses a pinned Smithay revision. The first build verifies and patches the source under the user's cache and downloads locked Cargo dependencies. You can keep your current Wayland session and system compositor.

```sh
sudo apt install build-essential pkg-config git patch libffi-dev libexpat1-dev \
  libwayland-dev libwayland-bin wayland-protocols libdrm-dev libpixman-1-dev libxkbcommon-dev libpam0g-dev xkb-data \
  libegl-dev libgles-dev libgbm-dev libspa-0.2-dev libclang-dev \
  libmpv2 libpulse0 pulseaudio-utils \
  libasound2t64 libdecor-0-plugin-1-cairo libwayland-egl1 libegl1 libgl1-mesa-dri \
  libgl1 mesa-vulkan-drivers vulkan-tools wayland-utils galculator gtk-3-examples \
  mousepad evince xfce4-terminal dbus-x11 dbus-daemon xwayland fonts-dejavu-core fonts-liberation rsync \
  python3-gi gir1.2-gtk-3.0 curl ca-certificates gnupg xz-utils libnss3 libnspr4 \
  libsecret-1-0 libnotify4 libx11-xcb1 libdbus-glib-1-2 libgbm1 xdg-utils ripgrep \
  libappstream5 libatomic1 libseccomp2 poppler-utils util-linux udisks2 \
  libpipewire-0.3-dev pipewire-bin libpipewire-0.3-modules libspa-0.2-modules
bash platform/linux/install-agents.sh
bash platform/linux/install-t3.sh
bash platform/linux/install-browser.sh
bash platform/linux/install-files.sh
bash platform/linux/install-foot.sh
bash scripts/launch/linux.sh --prepare
bash scripts/launch/linux.sh
```

On a 64-bit x86 Linux player, choose an app icon in the tutorial and select **Install** if the agent is missing. Nooken installs it under `~/.local/opt/nooken` for your account on native Linux or WSL, then opens the provider’s sign-in when you select **Sign in**. Installed agents are ready to select.

For Chrome, install the [Google Chrome stable Linux package](https://www.google.com/chrome/) in this Linux system. The Firefox installer is separate. The Chrome shortcut expects `google-chrome-stable` and the standard `google-chrome.desktop` launcher. The default release enables X11 support. Install Xwayland for applications that require it.

Install your normal hardware Vulkan driver on native Linux. The optional app installers use verified downloads under the current user's home. [T3 Nightly](https://github.com/pingdotgg/t3code/releases/tag/v0.1.18-nightly.20261221.6559) runs with Electron's sandbox enabled. On Arch and Omarchy, the T3 installer can extract the package with `bsdtar` and `xz`. [OpenCode](https://github.com/anomalyco/opencode/releases/tag/v2.5.1) and Codex require a login on a fresh machine. Use `opencode auth login` and `codex login`. The [OpenCode configuration](https://opencode.ai/v2/docs/config/) can select a default model. Credentials, test responses and user configuration stay outside this repository.

[Foot](../platform/linux/install-foot.sh) is an optional low-latency terminal for new OpenCode windows. The installer extracts three Ubuntu 24.04 packages under `~/.local/opt/nooken/foot` without changing PATH or the system terminal. Use `NOOKEN_OPENCODE_TERMINAL=xfce` for the previous Xfce terminal. On another distribution use `NOOKEN_OPENCODE_TERMINAL=foot` with `/usr/bin/foot` installed. If Xfce Terminal is missing, the Terminal, Codex and OpenCode shortcuts automatically use an installed Foot. They still open in the selected project folder.

Keep the checkout on the Linux filesystem. The launcher builds from `platform/linux/bridge/Cargo.toml`, using the shared Rust sources. It synchronizes island resources into `~/.cache/nooken/island`, builds the extension and compositor under `~/.cache/nooken` and imports assets with Linux Godot. Set `NOOKEN_IMPORT=1` to force reimport. The normal game profile is under `~/.local/share/GameOS/Nooken`. The XDG environment can relocate those paths. Do not edit the generated project.

## Camera and microphone in WSLg

On native Linux, hosted apps use the system camera and microphone. In WSLg, choose **Default** or **RDP Source** for the Windows microphone. If the launcher starts without a PulseAudio address, it uses the WSLg audio socket. Allow the calling site to use each device in the browser.

The optional **Nooken Camera** bridges one Windows webcam to x86-64 WSL. It requires Windows `ffmpeg.exe` on the WSL path, Linux `/usr/bin/ffmpeg`, access to the video device and a DirectShow camera that supports 1280×720 MJPEG at 30 fps. To list camera names, run `ffmpeg.exe -hide_banner -list_devices true -f dshow -i dummy` in Windows.

Build [v4l2loopback](https://github.com/v4l2loopback/v4l2loopback) (tested with 0.15.4) for the **running WSL kernel** with its matching configuration and symbols. Repeat the module installation after a kernel change. On a WSL distribution with systemd, run the following from the checkout with the built module available and replace the example camera name.

```bash
sudo install -Dm644 v4l2loopback.ko "/usr/local/lib/nooken/modules/$(uname -r)/v4l2loopback.ko"
sudo install -m644 platform/linux/wsl/nooken-camera-device.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now nooken-camera-device.service
mkdir -p ~/.config/nooken
printf '%s\n' 'AVerMedia PW513' > ~/.config/nooken/wsl-camera
```

Restart Nooken and choose **Nooken Camera** in the app. A local reader must start streaming for the physical camera to open. The helper passes the frames through a local pipe and releases the camera when the last reader stops. Other local apps with access to the video device can also request video while Nooken is running. Remove the `wsl-camera` config and restart the player to disable the bridge.

To check both real devices while the player is running, use `python3 -B tests/linux/compositor/test_media.py ~/.cache/nooken/player-compositor/libnooken_wayland.so`. This opens the camera and microphone twice in a disposable Chrome profile with a local test page and reports frame counts and audio activity. It saves no recordings.

### Presenting from Chrome

In Meet, choose **Present now**. For a single app, open the other window first and leave it unminimized. Select **Window** in Chrome, choose the app in Nooken, then confirm **Share** in both dialogs. **Entire Screen** shares the game, including its notifications and any other apps you bring into view. The Windows or Linux desktop outside the game stays private. You can stop from the game’s **Stop sharing** button or from Chrome.

Window and game capture send video only, up to 1920 × 1080 at 24 fps. For tab audio, use Chrome’s **Tab** option and open the material in another tab of that browser. Nooken grants one share at a time. Each grant starts its own temporary PipeWire server. The helper builds automatically when `pkg-config` can find `libpipewire-0.3`. On Arch install `pipewire`, `libpipewire` and `python-gobject`.

Use `bash scripts/launch/linux.sh --test-share` to check consent, changing pixels, and stopping both capture modes with two disposable Chrome windows. It uses local pages and never joins a call. To check WebGL 1 and 2 against the hardware renderer, run `python3 -B tests/linux/compositor/test_webgl.py --require-hardware ~/.cache/nooken/player-compositor/libnooken_wayland.so` after building the player.

Run `bash scripts/launch/linux.sh --test-audio` to check playback, isolation, mute, pause and jumping to a background Chrome tab with two disposable profiles. This plays local test tones. `node --test tests/linux/t3_preview_test.cjs` exercises the browser control and pointer rules offline.

### Reading PDF documents

Click an island PDF or select **Open in default app** in its file details. The PDF opens in a separate window from Nooken using your Linux desktop’s file association. On Nooken WSL, use the association registered in the Linux distribution. To change the reader, set the default for PDF documents in your desktop or file manager.

Run `bash scripts/launch/linux.sh --test-pdf` to check the default-app handoff with an isolated PDF association and island profile.

## WSLg graphics

Use [WSL2 with WSLg](https://learn.microsoft.com/en-us/windows/wsl/tutorials/gui-apps) and a current Windows display driver. Confirm `wayland-info` finds the parent display and `/dev/dxg` is present. For hardware Vulkan on this machine, build the private Mesa Dozen runtime once.

```sh
sudo apt install patch python3-venv python3-packaging python3-yaml python3-mako \
  python3-ply ninja-build flex bison libelf-dev libzstd-dev libexpat1-dev \
  libudev-dev libdisplay-info-dev zlib1g-dev
bash platform/linux/build-dzn.sh
bash scripts/launch/linux.sh
```

[Dozen](../platform/linux/build-dzn.sh) is experimental and reports non-conformance. It translates Vulkan to Direct3D 12 on this WSLg host. The launcher selects the private Vulkan driver for the game only. It leaves system drivers untouched. `NOOKEN_GPU=0` selected the RTX 5090 here. Check the Godot startup log and use the GPU index shown by the build script if needed. `NOOKEN_RENDERER=system` uses the system Vulkan loader. `NOOKEN_RENDERER=gl` selects the OpenGL fallback. Without the private runtime, WSLg falls back to OpenGL automatically. Native Linux uses system Vulkan by default. If every render device is an unaccelerated VirtIO GPU, Nooken uses OpenGL automatically.

On the private Dozen path the console summarizes the experimental driver status once. The unabridged driver output, including the Windows graphics probe, is in `${XDG_CACHE_HOME:-$HOME/.cache}/nooken/wslg-renderer.log`. Unexpected driver messages and errors still appear in the console.

The [small texture fix](../platform/linux/dzn-wsl-nvidia.patch) uses Mesa's existing aligned transfer fallback on NVIDIA. Without it, small uploads including the white texture used by Godot's UI could become transparent. An isolated test of 4×4 and 64×64 white textures reproduced the problem. The corrected images matched and the AMD control was unchanged. Dozen also rendered a 2×2 grid or a dark cast with layered SSAO. A [single-pass contact shader](../game/assets/shaders/contact.gdshader) samples resolved depth and normals on this path. High retains 4× MSAA, soft shadows, ACES, glow and distance blur. Native Vulkan retains Godot's regular SSAO.

The [upload changes](../platform/linux/dzn-wsl-uploads.patch) reuse a zero-filled region and one upload buffer per eligible command buffer. Run `bash platform/linux/build-dzn.sh` again after updating an older checkout. The script checks all three patches, including the [large SHM transfer](../platform/linux/dzn-wsl-present.patch), before reusing a build.

### Optional Godot 4.8 Wayland fixes

If the Linux player sometimes stays running after closing the window, see [Godot issue 123059](https://github.com/godotengine/godot/issues/123059). The optional build below applies a [small change](../platform/linux/godot-4.8-wayland-exit.patch) to the Wayland event loop. It checks for shutdown before blocking on the next display event. This build also [closes a file descriptor](../platform/linux/godot-4.8-wayland-cursor.patch) after creating each custom cursor buffer. Rebuild once to include the [fullscreen fix](../platform/linux/godot-4.8-wayland-fullscreen.patch) for tilers that keep a window maximized. The [native Intel fix](../platform/linux/godot-4.8-wayland-intel.patch) also keeps the same Vulkan presentation mode while switching VSync on an integrated GPU. Godot uses Wayland frame callbacks to synchronize. WSLg and discrete GPUs keep their previous presentation paths.

With the patched engine Nooken sends app-provided cursor images straight to the outer Wayland pointer. On stock Godot 4.8, the game draws these images in the viewport to avoid the descriptor leak. This temporarily pauses direct fullscreen presentation while a custom image is visible. Standard named cursors use the system pointer on both builds.

The [startup fix](../platform/linux/godot-4.8-wayland-startup.patch) makes attention requests safe when the compositor has no activation service or seat. It reports optional protocol status with `--verbose` and still warns if no window decorations are available. WSLg uses libdecor for window controls and Wayland frame callbacks for VSync. Per-window icons and app-requested activation depend on the host compositor.

The [keyboard focus patch](../platform/linux/godot-4.8-wayland-focus.patch) makes `Window.has_focus()` track Wayland keyboard enter and leave events. A chooser can keep handling keys while the pointer is over another monitor. The [fullscreen output patch](../platform/linux/godot-4.8-wayland-retarget.patch) lets a fullscreen game select another monitor without an intermediate windowed resize. The launcher checks the engine's capability markers. Rebuild older private engines to include both changes. Older display-enabled builds still move through a windowed configure. The [shutdown patch](../platform/linux/godot-4.8-wayland-wakeup.patch) wakes the event thread through a private pipe. It joins that thread before the final display roundtrip. The [worker pool patch](../platform/linux/godot-4.8-worker-drain.patch) wakes idle workers when the last low-priority tasks finish so that script cleanup can complete. Run the [shutdown probe](../tests/linux/window_management/README.md) to check both paths.

The [companion window patch](../platform/linux/godot-4.8-wayland-companions.patch) lets the dedicated Wayland session place a live Godot dock above apps and the shared island camera behind them. The packaged Linux player includes this engine. Choose a display under **Settings → Displays → Secondary display view** to use the live camera, the island wallpaper, or a solid color. Live views start at full resolution and remember a separate angle for each display.

```sh
sudo apt install git scons python3-zstandard
JOBS=4 bash platform/linux/build-godot.sh
```

The build uses a pinned Godot 4.8 source checkout in `${XDG_CACHE_HOME:-$HOME/.cache}/nooken/wayland-engine` on Linux x86-64. Allow several gigabytes for both targets. The first build compiles an editor (`godot-4.8`) and a release template (`godot-4.8-run`) from the same patched source. The second executable adds build time, cache space and Linux ZIP size. The system Godot installation and any open game stay unchanged.

The next managed launch uses the release template. Source launches, asset imports, `--prepare`, the high-refresh presenter's pack export and the launcher's dedicated QA modes use the editor. Set `GODOT` to choose a specific executable, for example `GODOT=godot bash scripts/launch/play.sh` for the editor on your path. Remove both cached executables to stop using private builds.

## Verification

```sh
cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib
NOOKEN_COMPOSITOR_LIBRARY=/path/to/libnooken_wayland.so \
  cargo test --locked --manifest-path platform/linux/bridge/Cargo.toml --lib -- --ignored --test-threads=1 link_tests
bash scripts/launch/linux.sh --verify-island --measure
bash scripts/launch/linux.sh --test-wayland
bash scripts/launch/linux.sh --test-fullscreen
bash scripts/launch/linux.sh --test-graphics
bash scripts/launch/linux.sh --test-workspace
bash scripts/launch/linux.sh --test-profiles
bash scripts/launch/linux.sh --test-windows
bash scripts/launch/linux.sh --test-screen-layout
bash scripts/launch/linux.sh --test-hud
bash scripts/launch/linux.sh --test-tutorial
bash scripts/launch/linux.sh --test-launch
bash scripts/launch/linux.sh --test-surfaces
bash scripts/launch/linux.sh --test-watch
bash scripts/launch/linux.sh --test-interapp
bash scripts/launch/linux.sh --test-cursor
bash scripts/launch/linux.sh --test-shortcuts
bash scripts/launch/linux.sh --test-keybindings  # Native Linux, including a fresh process to check saved keys
bash scripts/launch/linux.sh --test-focus
bash scripts/launch/linux.sh --test-apps
bash scripts/launch/linux.sh --test-controls
bash scripts/launch/linux.sh --test-files
bash scripts/launch/linux.sh --test-file-interactions
bash scripts/launch/linux.sh --test-app-drop
bash scripts/launch/linux.sh --test-t3-crew
bash scripts/launch/linux.sh --test-agent-visits
GODOT="$HOME/.local/bin/godot" /usr/bin/python3 -I -B -m unittest discover -s tests/linux/mcp
```

The **t3-crew** test opens the installed T3 Code in an empty, disposable profile. It replays synthetic run and tool statuses to check the rabbit’s appearance, independent work, input requests, window restoration and retirement. It runs without a provider request.

The **tutorial** test walks away from the pin before returning, rejects small drags and tilts, practices both camera keys and zooms both ways. It drops a sample file, unpacks a practice chair, retries a placement and plants flowers. It opens a browser with a disposable profile and Calculator, tries Tiled and Niri, switches focus, restores the layout and replays the tour from Settings. It relaunches the player to verify unfinished, completed, skipped and older saves.

The **launch** test opens a disposable island in the graphical player, checks that the loading screen appears before play and records first-use frame times. It saves a screenshot in the test directory. Nooken submits render samples at the saved graphics preset before revealing the island. Godot also keeps its per-driver shader and pipeline caches in the local profile.

The **agent-visits** test opens two offline OpenCode terminals, replays their activities and clicks each worker in the game. It checks the temporary single-window view, reply acknowledgement, follow-ups, arrival and departure effects, and right-click actions.

The **app-drop** test launches a disposable GTK drag source through the T3 slot. It checks cancellation, placement of a real MP4, file hashes, multiple selections and Undo. It requires GTK 3 and PyGObject.

The **file-interactions** test opens an island document with a disposable GTK default app and checks the resulting window. It also launches Wayland and X11 apps from Terminal, opens files through both shell commands and the portal, and checks that a host-only association fails inside the game. It follows a link in a test app’s own scheme with that app closed, then open. It uses GTK 3, PyGObject, D-Bus, Xwayland and a supported terminal.

The **link_tests** use a small [single-instance app](../tests/game/fixtures/link_app.py) on private displays, with one, several or no copies open and another copy outside the game. They need GTK 3, PyGObject, D-Bus and the shared MIME database tools.

The **focus** test checks radio, rain, the record player, TV picture-in-picture, agent notices, pause and resume, and shutdown while the island is frozen.

The **shortcuts** test drives the launcher, private Firefox page, Mousepad, Calculator, Terminal, visor, tiling, numbered workspaces and Focus with viewport input. It measures game CPU, process RSS, Godot render memory and frame updates. Add `--work-ultra` to exercise [Focus](LinuxPerformance.md#focus-with-live-apps) at Ultra quality.

The **fullscreen** test starts in a normal or tiled window. It checks F11, Settings, the agent command, changing VSync without leaving fullscreen, repeated transitions, restored window dimensions and WSLg frame visibility on a disposable island.

The **graphics** test walks a repeatable route, checks the 3D and desktop resolutions, enters and leaves Focus and switches graphics presets. The [performance guide](LinuxPerformance.md#4k-on-integrated-intel-graphics) describes the presets and how to test them.

The native **apps** suite needs Chrome stable, Firefox, Galculator, Xwayland and FFmpeg. It opens both browsers on local HTML, checks picture-in-picture against a generated video, sends real clicks, text and wheel input, checks the dock and desk choice, adds and removes a personal shortcut and discovers new Wayland and X11 entries. The **controls** suite uses the real MCP stdio client and visible game controls on a disposable island. See the [MCP checks](../platform/linux/mcp/README.md#verify).

The cursor test uses Chrome and Firefox with disposable profiles and a local page. Use a Wayland session with a pointer. It checks both cursor protocols, hidden pointers, custom image hotspots, title controls, scrolling, focus across tiles and fullscreen transitions.

The island diagnostic uses a clean profile. The Wayland test checks native pointer and keyboard input, app redraws, resize, 3D ray hits, static reattachment, UI pixels, color and timing. To compare world colors with a matching Windows capture, set `NOOKEN_WINDOWS_REFERENCE` to its absolute path before running `--test-wayland` at 1600 × 960. The workspace check uses disposable browser and T3 profiles, a local HTML fixture and a terminal. It exercises T3 redraw, navigation, focus switching and rendering. Linux desktop tests use native Wayland windows.

The profile check opens three isolated Firefox profiles on one local fixture and verifies persistence after a clean restart, then launches two T3 processes. The window check drives the game UI on two computers assigned to the same project, exercises real app input, resizing, swapping, snapping and the dock, and checks a second Firefox instance. It toggles the headset and verifies hidden screens cannot receive clicks. The screen layout check turns the camera, brings Firefox into view, gathers at a custom scale, tries each add button and places Calculator beside it. These checks use private test directories. The same suites run with `--high-refresh` before the test switch.

The optional live check `bash scripts/launch/linux.sh --test-workspace --agents` sends two short arithmetic prompts from an empty working directory through the terminal, using the signed-in Codex account and the Xiaomi Token Plan CN MiMo v2.6 Pro model in OpenCode. This can consume provider quota. The test does not submit a T3 conversation. Diagnostic logs and replies are local to the private test directory printed at startup.

## Boundaries and next steps

Each hosted app connects to its own [Smithay display](../platform/linux/compositor/README.md). Rust composites shared memory on the CPU and uses GLES for scenes with DMA-BUFs. The [Rust window manager](../platform/window-manager/README.md) controls placements, focus and motion. The bridge copies changed frames into Godot and the engine uploads them to the GPU. Flat and spatial views share a texture.

Chrome can use GPU compositing on native Linux when the private display supports [GPU buffers](../platform/linux/compositor/README.md#gpu-buffers) and the bridge uses native BGRA pixels. WSL, software renderers and the RGBA fallback keep shared-memory presentation. Set `NOOKEN_RENDER_NODE=none` before launch to force shared memory for all private displays. Chrome can still use hardware WebGL on either path. On WSL, Mesa uses the Windows GPU through D3D12.

Each top-level window gets a screen as it opens, including new windows from the same process. A dialog with a parent opens floating, and a modal dialog takes focus when you click its parent. Menus and tooltips remain with their owner and can clip at its edge. The game joins its displays to a session clipboard. IME and transparent OS-wide notification routing still need work.

Nooken gives each app session its own Wayland display and D-Bus session. Programs started from Terminal, Codex, Claude Code or OpenCode inherit that session. Their Wayland and X11 windows appear in the window list. In-game file opens and the hosted `xdg-open` and `gio open` commands follow the user's Linux file associations. Documents open with a disposable profile, so they cannot join a window outside the game. Links in an app's own scheme use the profile of the open copy instead. Nooken matches the handler to an app in its own launch registry and never writes the link to a log. Nooken reports an error if the association requires a Windows app or cannot open a managed window. Hosted apps still have access to files in the real home directory. Save work before closing the game.

Native Wayland clients are preferred. On compatible builds a private, on-demand [Xwayland server](../platform/linux/compositor/README.md#optional-x11-applications) also handles legacy X11 clients. Some apps need accelerated GLX, desktop portals, a system tray, a specific bus or a different sandbox setup. Single-instance programs may decline a new window. A client that unmaps its only surface has two seconds to remap before the game releases its display. Use the game’s minimize control to keep a window on the dock.

For a standalone desktop, prioritize drag-and-drop between separate launches, a notification service and session recovery with saved tile order. Measure DMA-BUF import with synchronization on native Linux before attempting a direct DRM/KMS login session. Use [local MCP tools](../platform/linux/mcp/README.md) for settings, travel, construction, applications, windows and status notices. New meshes and mechanics go through normal source changes, testing and version control.
