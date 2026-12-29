# Install Nooken on Linux

For [voice typing in hosted apps](Linux.md#dictation-on-native-linux), install your dictation tool in the host account. The Wayland login setup installs the portal and paste helpers. To upgrade an older portable login, run the new executable with `--add-login-session` and sign in to Nooken again. For a dedicated installation, rerun boot setup after updating the player.

## CachyOS portable player

Open the CachyOS x86-64 `.run` from your Wayland or X11 desktop. Choose **Try without installing** and **Continue** to start fullscreen and begin the tutorial. Quitting clears the trial profile. The launcher lists your installed apps, and the Browser shortcut uses Firefox or Cachy Browser when available.

Choose **Install for this account** and **Continue** to keep saves, add an app menu launcher and register **Nooken (Portable)** with your login manager. Approve the administrator prompt. A terminal opens for approval when the desktop has no graphical authentication agent. Setup installs Sway and its lock tools from the configured CachyOS repositories if they are missing. Sign out after setup confirms registration. Choose **Nooken (Portable)** in the login screen's session picker. The **Nooken (Portable, X11)** entry is provided for X11 setups. Your existing desktop remains available in the same picker.

On a No Desktop installation, run the `.run` from an active local Linux console with graphics drivers available. The terminal login works independently of graphical session registration. A graphical session picker is available when the system has a graphical login manager. Use `--remove-login-session` on the executable to remove its sign-in entries.

## Fedora portable player

Open the Fedora 45 x86-64 `.run` from a Wayland desktop. Choose **Install for this account** and **Continue** to keep your saves, add an app menu entry and register **Nooken (Portable)** for Fedora sign-in. Approve the administrator prompt to register the session and install Sway packages from Fedora’s repositories if needed. Wait for the sign-in confirmation before signing out. While setup runs, you can open the installed player from the app menu. If you cancel, open the downloaded file again to retry sign-in setup.

Sign out, select your account, and choose **Nooken (Portable)** from the gear at the sign-in screen. Choose your usual desktop from the same menu to use your existing launchers. The portable player has its own executable and save folder. Quitting Nooken in the portable session returns to sign-in. Use **Super + Ctrl + L** to lock it.

Choose **Try without installing** to play in a temporary session.

Use `--remove-login-session` on the same executable to remove the Fedora sign-in option.

## Managed Linux player

Use an x86-64 Linux account with a working Wayland desktop and graphics driver. The installer supports Omarchy, Arch Linux, CachyOS, Fedora Workstation 45+ with DNF, Ubuntu 24.04+ and Pop!_OS 24.04+. On Ubuntu, enable the standard Universe repository. Update Arch, CachyOS or Omarchy before installing so Pacman can use its current package databases. Use sudo for system packages. The terminal installer downloads a public Nooken game release. No GitHub account is required.

If Ubuntu or Pop!_OS is missing `curl`, install it first with `sudo apt update && sudo apt install curl`.

Run the [installer](https://sh.nooken.dev/install.sh) as the account that will play. It downloads the prebuilt Linux ZIP and verifies the archive checksum and player revision against the values pinned in the script. Add `-s -- --check` after `bash` to check the host and release availability without installing the player.

```sh
curl -fsS https://sh.nooken.dev | bash
```

For a development build, install [Git LFS](https://git-lfs.com/), clone to your Linux home directory, and run the installer from the checkout.

```sh
git lfs install
git clone --single-branch --no-tags --recurse-submodules https://github.com/nooken-dev/nooken.git nooken
cd nooken
bash platform/linux/install.sh
```

The installer installs the distribution’s build and runtime packages, provisions Rust and Godot 4.8 as needed, and prepares the managed player. It opens Nooken on Wayland. If you ran setup from a text console or over SSH, open **Nooken** in your app menu once you’re back on your desktop.

On Omarchy, Arch and Ubuntu, choose a desktop mode and select **Continue**. On Fedora, select a mode at the command line as shown below. Complete or skip the tutorial, go through agent setup, then choose which plugins to enable. Change them later in **Settings → Integrations → Plugins**.

- **Alongside your desktop** opens the island inside your current desktop. Use the app menu or `~/.local/bin/nooken` to launch it again. Your Linux desktop continues to handle login and locking.
- **Boot into Nooken** opens a terminal for system setup. Finish the sudo prompts and return to the game. On the next boot the PC opens the Nooken lock screen. Unlock with the Linux password for the account that ran setup. Use **Super + Ctrl + L** or **Settings → System → Computer settings → Power → Lock** to lock again. The dedicated session also locks after ten minutes of inactivity, when the lid closes, and before suspend. Quitting returns to the text login prompt.

First-run desktop setup appears before the tutorial on a fresh native Wayland profile. If you chose a desktop mode at installation, the tutorial opens first. Existing islands go straight to the game. Use the commands below to change the boot mode on an existing installation. WSLg runs alongside Windows.

## Install on behalf of a player

From a committed checkout, use the chosen mode explicitly. Ask which mode the owner wants before setting up dedicated boot. Run the script as the player, with sudo available for any package or boot changes. Enter administrator credentials at the setup terminal when prompted.

```sh
# App menu entry and managed player on the current desktop
bash platform/linux/install.sh --mode alongside

# Register a Wayland login choice and keep your existing desktop
bash platform/linux/install.sh --mode login

# Remove that login choice without deleting the app or saves
bash platform/linux/install.sh --remove-login-session

# Boot this Linux account into Nooken
bash platform/linux/install.sh --mode dedicated

# Show the selected boot target
systemctl get-default
```

Login mode installs a system-wide **Nooken** entry for Wayland session pickers such as GDM and SDDM. Sign out and select it with the account that installed the player. Choose your usual desktop at the same prompt to switch back. Automatic login and the standard Omarchy greeter can bypass the picker. In that case, run the app from your desktop or sign out and run `/etc/nooken/desktop/session` from a local text console after login. WSLg supports only the app. Restore dedicated boot before adding a login entry.

The dedicated command selects `nooken-desktop.target`. It takes effect at reboot. From a normal desktop, save your open work before rebooting. After reboot, unlock with the Linux account password or use [Omarchy drive-unlock sign-in](#brand-the-omarchy-drive-unlock-screen) if enabled. Check the running revision in **Settings → System → Game updates**. Lock again with **Super + Ctrl + L** to verify that the session secures the display and resumes the island after unlock.

The Razer’s installation uses greetd, a minimal Sway compositor and the game’s Wayland/PAM locker. The script uses the same components with portable display defaults. The game fills the screen and manages its own app windows. Ubuntu and Pop!_OS use `apt` and the system’s `common-auth` / `common-account` policies. Arch, CachyOS and Omarchy use Pacman. Fedora uses DNF. The Pacman and DNF systems use `system-auth`. The script sets the Sway NVIDIA compatibility flag when the NVIDIA module is loaded. Pass `--allow-unsupported-gpu` with dedicated mode to set it explicitly. Use the normal graphics driver for the hardware. [Sway on NVIDIA](https://wiki.archlinux.org/title/Sway#NVIDIA)

The default managed player lives in `~/.local/opt/nooken/player`. Both modes use the same island save under `~/.local/share/GameOS/Nooken` with the standard XDG paths. Update through **Settings → System → Game updates**. See [managed Linux updates](Linux.md#game-updates) for repository authentication.

## Brand the Omarchy drive-unlock screen

On Omarchy 4.6 with its Quickshell boot splash, install the stacked Nooken logo from the game release or source checkout. This rebuilds the boot images with the same centered pixel bear and wordmark used by the Nooken session locker. The new artwork appears at the next boot.

```sh
bash platform/linux/install.sh --omarchy-boot-art
```

For one password entry in Dedicated mode, enable drive-unlock sign-in. The graphical LUKS2 prompt signs the machine's Nooken account in after accepting the system drive passphrase. Anyone with that drive passphrase can enter the Dedicated session. If the drive unlocks automatically, uses a console prompt or has LUKS2 tokens enrolled, Nooken asks for your Linux account password. The session lock during regular use also asks for the Linux account password.

```sh
bash platform/linux/install.sh --omarchy-boot-art --disk-unlock-sign-in
```

Run `bash platform/linux/install.sh --omarchy-boot-art` again to keep the artwork and bring back the separate account-password prompt on boot. With Alongside mode, Omarchy's own desktop sign-in policy applies. [Omarchy boot splash and login](https://github.com/omacom/omarchy/blob/v4.6.0/docs/boot-splash.md)

To restore Omarchy's boot artwork, run `bash platform/linux/install.sh --restore-omarchy-boot-art` and reboot when ready.

## Use multiple monitors

Open **Settings → Display & graphics → Displays**. Select a connected monitor to see its resolution and refresh rate, then choose **Move game here**. In the dedicated session, drag display tiles to arrange them. They snap together when released. Use the arrow buttons or edit **Horizontal (X)** and **Vertical (Y)** for exact positions. Select **Apply positions** to save the arrangement. The dedicated session remembers the game display and moves the game to an available display if you unplug it.

The dedicated session also detects displays that Sway reports as powered off. Nooken moves to the visible workspace of an available display and stays there when the other display wakes. Use **Move game here** or **Play here** to switch back.

Each display renders the island view, dock, Launcher and app windows together. Extra displays start with their own game workspace. The dock uses the same controls, theme and screen edge across displays and stays available in every background mode. Use **+** to open the Launcher, the workspace buttons to switch workspaces on that display and **Windows** to bring an open app forward. Drag a window by its title bar or top border between displays, or use **Move here** to send the focused app to that display. The same in-game window and app session move together. Open apps return to the game display when their monitor disconnects. Choose **Settings → Display & graphics → Displays → Workspace background** for each monitor.

- **Island wallpaper** shows a static image of the island.
- **Live island camera** shows the current island. Right-drag to look, middle-drag to pan, and scroll to fly forwards or backwards. Select **Play here** to glide to the character and move gameplay to that display. The extra camera has its own frame and resolution limits and pauses behind fullscreen apps.
- **Solid color** starts with black. Enter an RGB hex color such as `#123031` and select **Apply color**.

- **Super + Ctrl + Space** opens the app launcher on the focused display.
- **Super + Ctrl + Shift + arrow** moves the focused game window to the monitor in that direction.
- **Super + Ctrl + 1–4** switches among game workspaces on the current display. Add **Shift** to send the focused window to one of them.
- **Super + Ctrl + Shift + Q** closes the focused app window.

VSync follows the game display. Frame limits and battery saver still apply. On a regular Linux desktop, set the physical arrangement in that desktop’s Settings. The [patched Godot runtime](Linux.md#optional-godot-48-wayland-fixes) enables the fullscreen display picker there. Arrange WSLg monitors in Windows Settings.

## Restore the previous desktop

From another terminal, or from a text console opened with **Ctrl + Alt + F3**, sign into your regular Linux account and run the installed restore command. The previous boot target returns on the next reboot. Your island and app-menu launcher are still available.

```sh
bash ~/.local/opt/nooken/player/current/platform/linux/install.sh --restore-desktop
sudo reboot
```

If the game exits with an error, the session starts it again. A run of at least a minute resets the retry count. If the game fails three times in a row within a minute of starting, greetd returns to the text login prompt. Use another console for recovery. Read boot and session messages with `journalctl -b -u nooken-greeter.service`. Game launch output is in `~/.cache/nooken/terminal.log` with the standard XDG paths. [greetd configuration](https://manpages.debian.org/bookworm/greetd/greetd.5.en.html)
