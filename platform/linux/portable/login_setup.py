"""Register the portable player with the system's session picker."""

import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile


SESSION_DIR = Path("/usr/local/libexec/puffin-bay-portable")
ENTRY = Path("/usr/share/wayland-sessions/puffin-bay-portable.desktop")
X11_ENTRY = Path("/usr/share/xsessions/puffin-bay-portable-x11.desktop")
SWAY_PACKAGES = ("sway", "swaybg", "swayidle", "swaylock", "wtype")
SHARED = ("graphical-session", "shortcuts.py")
# Only replace exact, previously shipped sign-in files. Locally edited ones
# still cause registration to stop before the administrator prompt.
PREVIOUS = {
    "session": {"55ff6891e082643771f6ada1e6c9dac8b1cef544ad488823e0b11df5f81375b7",
                "18654e2d7ec2b397c1894abff7b54fdd124c0116a08ac686be9766577cbc3aaf"},
    "sway.conf": {"d631d9fa1067ec25b4af826423d5cb696995e9ae2713e8c62b9f2101fc4ee233"},
    "puffin-bay-portable.desktop": {"8fc2196913156c88d1c5d42c9bb8d505b0baca4a23f25f5a3515b5c8922bd842"},
}
TERMINALS = (
    ("/usr/bin/kitty", "--title=Landside sign-in setup"),
    ("/usr/bin/alacritty", "--title", "Landside sign-in setup", "-e"),
    ("/usr/bin/foot", "--title=Landside sign-in setup"),
    ("/usr/bin/konsole", "--nofork", "-e"),
    ("/usr/bin/gnome-terminal", "--wait", "--"),
    ("/usr/bin/xfce4-terminal", "--disable-server", "-x"),
    ("/usr/bin/xterm", "-T", "Landside sign-in setup", "-e"),
)


def distribution():
    return platform.freedesktop_os_release().get("ID")


def include_x11_session():
    if distribution() != "cachyos":
        return False
    manager = Path("/etc/systemd/system/display-manager.service").resolve().name
    return (X11_ENTRY.exists() or X11_ENTRY.is_symlink()
            or os.environ.get("XDG_SESSION_TYPE") == "x11"
            or (os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"))
            or manager in ("lxdm.service", "xdm.service", "slim.service"))


def session_files(include_x11=False):
    files = (
        ("session", SESSION_DIR / "session", 0o755),
        *((name, SESSION_DIR / name, 0o644) for name in SHARED),
        ("sway.conf", SESSION_DIR / "sway.conf", 0o644),
        ("puffin-bay-portable.desktop", ENTRY, 0o644),
    )
    if include_x11:
        files += (("x11-session", SESSION_DIR / "x11-session", 0o755), (X11_ENTRY.name, X11_ENTRY, 0o644))
    return files


def bundled_files():
    source = Path(__file__).resolve().parent
    return {name: ((source.parent / "desktop" if name in SHARED else source) / name).read_text(encoding="utf-8")
            for name, _, _ in session_files(include_x11_session())}


def installed_files(assets, *, removing=False):
    if SESSION_DIR.is_symlink() or (SESSION_DIR.exists() and not SESSION_DIR.is_dir()):
        raise ValueError(f"An existing path is using {SESSION_DIR}.")
    installed = []
    for name, destination, _ in session_files(X11_ENTRY.name in assets):
        if destination.is_symlink() or (destination.exists() and not destination.is_file()):
            raise ValueError(f"An existing path is using {destination}.")
        if destination.is_file():
            content = destination.read_bytes()
            if content != assets[name].encode("utf-8"):
                if hashlib.sha256(content).hexdigest() not in PREVIOUS.get(name, ()):
                    raise ValueError(f"An existing file is using {destination}.")
                if not removing:
                    continue
            installed.append(destination)
    return installed


def missing_packages():
    missing = [name for name in SWAY_PACKAGES if not os.access("/usr/bin/" + name, os.X_OK)]
    if not os.access("/usr/bin/wl-copy", os.X_OK):
        missing.append("wl-clipboard")
    arch = distribution() == "cachyos"
    for module, package in (("dbus", "python-dbus" if arch else "python3-dbus"),
                            ("gi", "python-gobject" if arch else "python3-gobject")):
        if importlib.util.find_spec(module) is None:
            missing.append(package)
    if not any(Path(root, "xdg-desktop-portal").is_file() for root in ("/usr/lib", "/usr/libexec")):
        missing.append("xdg-desktop-portal")
    if not Path("/usr/share/xdg-desktop-portal/portals/gtk.portal").is_file():
        missing.append("xdg-desktop-portal-gtk")
    return missing


def authorize(action, assets, graphical):
    # Capture the bundled code and files before prompting. The privileged process
    # does not read scripts or assets from the user's writable extraction folder.
    source = Path(__file__).read_text(encoding="utf-8")
    mode = "graphical" if graphical else "terminal"
    command = ["/usr/bin/python3", "-I", "-c", source, "system", action, json.dumps(assets), mode]
    sudo = ["/usr/bin/sudo", "--", *command]
    if not graphical:
        subprocess.run(sudo, cwd="/", check=True)
        return
    try:
        subprocess.run(["/usr/bin/pkexec", "--disable-internal-agent", *command], cwd="/", check=True)
        return
    except FileNotFoundError:
        if distribution() != "cachyos":
            raise
    except subprocess.CalledProcessError as error:
        # A canceled authentication must not open a second password prompt.
        if error.returncode != 127 or distribution() != "cachyos":
            raise
    terminal = next((args for args in TERMINALS if os.access(args[0], os.X_OK)), None)
    if terminal is None:
        raise ValueError("No administrator prompt is available. Run the executable with --add-login-session from a terminal.")
    subprocess.run([*terminal, *sudo], cwd="/", check=True)


def write_session_file(destination, content, mode):
    with tempfile.TemporaryDirectory(dir=destination.parent) as staged:
        temporary = Path(staged) / destination.name
        temporary.write_bytes(content.encode("utf-8"))
        temporary.chmod(mode)
        temporary.replace(destination)


def apply_system(action, assets, graphical):
    files = session_files(distribution() == "cachyos" and X11_ENTRY.name in assets)
    if action not in ("add", "remove") or set(assets) != {name for name, _, _ in files}:
        raise ValueError("Invalid sign-in setup request.")
    ENTRY.parent.mkdir(parents=True, exist_ok=True)
    lock = os.open(ENTRY.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        installed = installed_files(assets, removing=action == "remove")
        if action == "remove":
            for destination in reversed(installed):
                destination.unlink()
            return
        if packages := missing_packages():
            if distribution() == "cachyos":
                command = ["/usr/bin/pacman", "-S", "--needed"]
                if graphical:
                    command.append("--noconfirm")
            else:
                command = ["/usr/bin/dnf", "--repo=fedora,updates", "install"]
                if graphical:
                    command.append("--assumeyes")
            subprocess.run([*command, *packages], check=True)
        SESSION_DIR.mkdir(parents=True, exist_ok=True)
        for name, destination, mode in files:
            if destination not in installed:
                destination.parent.mkdir(parents=True, exist_ok=True)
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
            if len(installed_files(assets)) != len(assets):
                raise ValueError("Sign-in registration did not finish.")
        pointer.replace(link)


def remove():
    assets = bundled_files()
    if installed_files(assets, removing=True):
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
            raise ValueError("Run Landside from your own account.")
        if len(args) == 2 and args[0] in ("add", "add-graphical"):
            register(Path.home(), Path(args[1]), graphical=args[0] == "add-graphical")
            print("Sign out, select your account, then choose Landside (Portable) from the sign-in session menu.")
        elif args == ["remove"]:
            remove()
            print("Removed Landside (Portable) from the sign-in menu.")
        else:
            return 2
    except subprocess.CalledProcessError as error:
        print(f"Landside sign-in setup ended with status {error.returncode}.", file=sys.stderr)
        return 1
    except (OSError, ValueError) as error:
        print(f"Landside sign-in setup: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
