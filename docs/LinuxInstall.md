# Install Puffin Bay on Linux

## Fedora portable player

Run the Fedora 45 x86-64 `.run` from a Wayland desktop. **Try without installing** opens a temporary session. **Install for this account** keeps saves and adds **Puffin Bay (Portable)** to the app menu.

To add **Puffin Bay (Portable)** to Fedora’s sign-in menu, run the downloaded executable with `--add-login-session` from a terminal.

```sh
./Puffin-Bay-REVISION-Fedora45-x86_64.run --add-login-session
```

Use the filename you downloaded. Setup installs the portable player for your account and asks for sudo to register the session. It offers to install Fedora’s Sway packages if needed. Sign out, select your account, and use the gear at the sign-in screen to choose **Puffin Bay (Portable)**. Choose your usual session to use your existing desktop and launchers. Quitting Puffin Bay in the portable session returns to sign-in. Use **Super + Ctrl + L** to lock it.

Use `--remove-login-session` on the same executable to remove the Fedora sign-in option. Installed players can still open through the app menu.

## Managed Linux player

Use an x86-64 Linux account with a working Wayland desktop and graphics driver. The installer supports Omarchy, Arch Linux and Ubuntu 24.04 or newer. On Ubuntu, enable the standard Universe repository. Start from an up-to-date Arch or Omarchy system so Pacman can use its current package databases. You need access to the private Puffin Bay repository and sudo for system packages.

Clone to your Linux home directory, then run the installer as the account that will play.

```sh
git clone https://github.com/milewski/puffin-bay.git
cd puffin-bay
bash platform/linux/install.sh
```

The installer installs the distribution’s build and runtime packages, provisions Rust and Godot 4.8 as needed, and prepares the managed player. It opens Puffin Bay on Wayland. If you ran setup from a text console or over SSH, open **Puffin Bay** in your app menu once you’re back on your desktop.

Choose a desktop mode and select **Continue**. Complete or skip the tutorial, go through agent setup, then choose which plugins to enable. Change them later in **Settings → Integrations → Plugins**.

- **Alongside your desktop** opens the island inside your current desktop. Use the app menu or `~/.local/bin/puffin-bay` to launch it again. Your Linux desktop continues to handle login and locking.
- **Boot into Puffin Bay** opens a terminal for system setup. Finish the sudo prompts and return to the game. On the next boot the PC opens the Puffin Bay lock screen. Unlock with the Linux password for the account that ran setup. Use **Super + Ctrl + L** or **Settings → System → Computer settings → Power → Lock** to lock again. The dedicated session also locks after ten minutes of inactivity, when the lid closes, and before suspend. Quitting returns to the text login prompt.

First-run desktop setup appears before the tutorial on a fresh native Wayland profile. If you chose a desktop mode at installation, the tutorial opens first. Existing islands go straight to the game. Use the commands below to change the boot mode on an existing installation. WSLg runs alongside Windows.

## Install on behalf of a player

From a committed checkout, use the chosen mode explicitly. Ask which mode the owner wants before setting up dedicated boot. Run the script as the player, with sudo available for any package or boot changes. Arrange repository access through the owner’s GitHub sign-in or an authorized checkout. Enter administrator credentials at the setup terminal when prompted.

```sh
# App menu entry and managed player on the current desktop
bash platform/linux/install.sh --mode alongside

# Boot this Linux account into Puffin Bay
bash platform/linux/install.sh --mode dedicated

# Show the selected boot target
systemctl get-default
```

The dedicated command selects `puffin-bay-desktop.target`. It takes effect at reboot. From a normal desktop, save your open work before rebooting. After reboot, verify the Puffin Bay lock screen, unlock with the Linux account password, and check the running revision in **Settings → System → Game updates**. Lock again with **Super + Ctrl + L** to verify that the session secures the display and resumes the island after unlock.

The Razer’s installation uses greetd, a minimal Sway compositor and the game’s Wayland/PAM locker. The script uses the same components with portable display defaults. The game fills the screen and manages its own app windows. Ubuntu uses `apt` and the system’s `common-auth` / `common-account` policies. Arch and Omarchy use Pacman and `system-auth`. The script sets the Sway NVIDIA compatibility flag when the NVIDIA module is loaded. Pass `--allow-unsupported-gpu` with dedicated mode to set it explicitly. Use the normal graphics driver for the hardware. [Sway on NVIDIA](https://wiki.archlinux.org/title/Sway#NVIDIA)

The default managed player lives in `~/.local/opt/puffin-bay/player`. Both modes use the same island save under `~/.local/share/GameOS/Puffin Bay` with the standard XDG paths. Update through **Settings → System → Game updates**. See [managed Linux updates](Linux.md#game-updates) for repository authentication.

## Restore the previous desktop

From another terminal, or from a text console opened with **Ctrl + Alt + F3**, sign into your regular Linux account and run the restore command from the checkout. The previous boot target returns on the next reboot. Your island and app-menu launcher are still available.

```sh
cd ~/puffin-bay
bash platform/linux/install.sh --restore-desktop
sudo reboot
```

If the game exits with an error, the session starts it again. A run of at least a minute resets the retry count. If the game fails three times in a row within a minute of starting, greetd returns to the text login prompt. Use another console for recovery. Read boot and session messages with `journalctl -b -u puffin-bay-greeter.service`. Game launch output is in `~/.cache/puffin/terminal.log` with the standard XDG paths. [greetd configuration](https://manpages.ubuntu.com/manpages/noble/man5/greetd.5.html)
