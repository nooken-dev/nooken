"""Register the optional Fedora sign-in session for the portable player."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


ASSETS = Path(__file__).resolve().parent
SESSION_DIR = Path("/usr/local/libexec/puffin-bay-portable")
ENTRY = Path("/usr/share/wayland-sessions/puffin-bay-portable.desktop")
SWAY_PACKAGES = ("sway", "swayidle", "swaylock")


def sudo(*args):
    subprocess.run(["/usr/bin/sudo", "--", *args], check=True)


def session_files():
    return (
        ("session", SESSION_DIR / "session", "755"),
        ("sway.conf", SESSION_DIR / "sway.conf", "644"),
        ("puffin-bay-portable.desktop", ENTRY, "644"),
    )


def installed_file(name, destination):
    if destination.is_symlink() or (destination.exists() and not destination.is_file()):
        raise ValueError(f"An existing path is using {destination}.")
    if not destination.is_file():
        return False
    if destination.read_bytes() != (ASSETS / name).read_bytes():
        raise ValueError(f"An existing file is using {destination}.")
    return True


def register(home, player):
    player = player.resolve(strict=True)
    if player.name != "Puffin-Bay.run" or player.parent.name != "puffin-bay-portable-login" or not os.access(player, os.X_OK):
        raise ValueError("The portable sign-in player is missing.")
    link = home / ".local/share/puffin-bay-portable-login/login-player"
    if link.exists() and not link.is_symlink():
        raise ValueError(f"An existing path is using {link}.")
    changes = [(name, destination, mode) for name, destination, mode in session_files()
               if not installed_file(name, destination)]
    packages = [name for name in SWAY_PACKAGES if not os.access("/usr/bin/" + name, os.X_OK)]
    if packages:
        sudo("/usr/bin/dnf", "install", *packages)
    if changes:
        for folder in (SESSION_DIR, ENTRY.parent):
            if not folder.is_dir():
                sudo("/usr/bin/install", "-d", "-m", "755", "--", folder)
        for name, destination, mode in changes:
            sudo("/usr/bin/install", "-m", mode, "--", ASSETS / name, destination)
    link.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=link.parent) as staged:
        pointer = Path(staged) / "login-player"
        pointer.symlink_to(player)
        pointer.replace(link)


def remove():
    registered = [destination for name, destination, _mode in reversed(session_files())
                  if installed_file(name, destination)]
    if registered:
        sudo("/usr/bin/rm", "--", *registered)


def main():
    try:
        if os.geteuid() == 0:
            raise ValueError("Run this from your Fedora account. The setup prompts for sudo if needed.")
        if sys.argv[1] == "add":
            register(Path.home(), Path(sys.argv[2]))
            print("Sign out, select your account, then choose Puffin Bay (Portable) from the sign-in gear menu.")
        elif sys.argv[1] == "remove":
            remove()
            print("Removed Puffin Bay (Portable) from the sign-in menu.")
        else:
            return 2
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Puffin Bay sign-in setup: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
