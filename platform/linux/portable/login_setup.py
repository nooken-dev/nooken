"""Register the Fedora sign-in session for the portable player."""

import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


SESSION_DIR = Path("/usr/local/libexec/puffin-bay-portable")
ENTRY = Path("/usr/share/wayland-sessions/puffin-bay-portable.desktop")
SWAY_PACKAGES = ("sway", "swaybg", "swayidle", "swaylock")


def session_files():
    return (
        ("session", SESSION_DIR / "session", 0o755),
        ("sway.conf", SESSION_DIR / "sway.conf", 0o644),
        ("puffin-bay-portable.desktop", ENTRY, 0o644),
    )


def bundled_files():
    source = Path(__file__).resolve().parent
    return {name: (source / name).read_text(encoding="utf-8") for name, _, _ in session_files()}


def installed_files(assets):
    if SESSION_DIR.is_symlink() or (SESSION_DIR.exists() and not SESSION_DIR.is_dir()):
        raise ValueError(f"An existing path is using {SESSION_DIR}.")
    installed = []
    for name, destination, _ in session_files():
        if destination.is_symlink() or (destination.exists() and not destination.is_file()):
            raise ValueError(f"An existing path is using {destination}.")
        if destination.is_file():
            if destination.read_bytes() != assets[name].encode("utf-8"):
                raise ValueError(f"An existing file is using {destination}.")
            installed.append(destination)
    return installed


def missing_packages():
    return [name for name in SWAY_PACKAGES if not os.access("/usr/bin/" + name, os.X_OK)]


def authorize(action, assets, graphical):
    program = ["/usr/bin/pkexec", "--disable-internal-agent"] if graphical else ["/usr/bin/sudo", "--"]
    # Capture the bundled code and files before prompting. The privileged process
    # does not read scripts or assets from the user's writable extraction folder.
    source = Path(__file__).read_text(encoding="utf-8")
    mode = "graphical" if graphical else "terminal"
    subprocess.run([
        *program, "/usr/bin/python3", "-I", "-c", source, "system", action, json.dumps(assets), mode,
    ], cwd="/", check=True)


def write_session_file(destination, content, mode):
    with tempfile.TemporaryDirectory(dir=destination.parent) as staged:
        temporary = Path(staged) / destination.name
        temporary.write_bytes(content.encode("utf-8"))
        temporary.chmod(mode)
        temporary.replace(destination)


def apply_system(action, assets, graphical):
    if action not in ("add", "remove") or set(assets) != {name for name, _, _ in session_files()}:
        raise ValueError("Invalid sign-in setup request.")
    ENTRY.parent.mkdir(parents=True, exist_ok=True)
    lock = os.open(ENTRY.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        installed = installed_files(assets)
        if action == "remove":
            for destination in reversed(installed):
                destination.unlink()
            return
        if packages := missing_packages():
            command = ["/usr/bin/dnf", "--repo=fedora,updates", "install"]
            if graphical:
                command.append("--assumeyes")
            subprocess.run([*command, *packages], check=True)
        SESSION_DIR.mkdir(parents=True, exist_ok=True)
        for name, destination, mode in session_files():
            if destination not in installed:
                write_session_file(destination, assets[name], mode)
    finally:
        os.close(lock)


def register(home, player, graphical=False):
    player = player.resolve(strict=True)
    if player.name != "Puffin-Bay.run" or player.parent.name != "puffin-bay-portable-login" or not os.access(player, os.X_OK):
        raise ValueError("The portable sign-in player is missing.")
    link = home / ".local/share/puffin-bay-portable-login/login-player"
    if link.exists() and not link.is_symlink():
        raise ValueError(f"An existing path is using {link}.")
    assets = bundled_files()
    needs_setup = len(installed_files(assets)) < len(assets) or bool(missing_packages())
    link.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=link.parent) as staged:
        pointer = Path(staged) / "login-player"
        pointer.symlink_to(player)
        if needs_setup:
            authorize("add", assets, graphical)
        pointer.replace(link)


def remove():
    assets = bundled_files()
    if installed_files(assets):
        authorize("remove", assets, False)


def main():
    try:
        args = sys.argv[1:]
        if len(args) == 4 and args[0] == "system" and args[3] in ("graphical", "terminal"):
            if os.geteuid() != 0:
                raise ValueError("Administrator approval is required to update the sign-in menu.")
            os.umask(0o022)
            apply_system(args[1], json.loads(args[2]), args[3] == "graphical")
            return 0
        if os.geteuid() == 0:
            raise ValueError("Run Puffin Bay from your Fedora account.")
        if len(args) == 2 and args[0] in ("add", "add-graphical"):
            register(Path.home(), Path(args[1]), graphical=args[0] == "add-graphical")
            print("Sign out, select your account, then choose Puffin Bay (Portable) from the sign-in gear menu.")
        elif args == ["remove"]:
            remove()
            print("Removed Puffin Bay (Portable) from the sign-in menu.")
        else:
            return 2
    except subprocess.CalledProcessError as error:
        print(f"Puffin Bay sign-in setup ended with status {error.returncode}.", file=sys.stderr)
        return 1
    except (OSError, ValueError) as error:
        print(f"Puffin Bay sign-in setup: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
