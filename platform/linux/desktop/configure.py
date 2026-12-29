#!/usr/bin/python3
"""Install the root-owned files for Nooken's login session and optional boot target."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import pwd
import re
import shutil
import subprocess
import tempfile

ETC = Path("/etc")
SYSTEMD = ETC / "systemd/system"
CONFIG = ETC / "nooken/desktop"
PAM = ETC / "pam.d"
SOURCE = Path(__file__).resolve().parent
TARGET = "nooken-desktop.target"
SERVICE = "nooken-greeter.service"
STATE = CONFIG / "previous-boot.json"
ENTRY = Path("/usr/share/wayland-sessions/nooken.desktop")
BOOT_ART = ETC / "nooken/boot-art"
BOOT_ART_CONFIG = ETC / "mkinitcpio.conf.d/99-nooken-boot-art.conf"
SESSION_ENTRY = """[Desktop Entry]
Name=Nooken
Comment=Start Nooken in its own Wayland session
Exec=/etc/nooken/desktop/session
TryExec=/etc/nooken/desktop/session
Type=Application
DesktopNames=Nooken
"""


def systemctl(*args):
    return subprocess.check_output(["/usr/bin/systemctl", *args], text=True).strip()


def write(path, content, mode=0o644):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as directory:
        staged = Path(directory) / path.name
        staged.write_bytes(content.encode() if isinstance(content, str) else content)
        staged.chmod(mode)
        staged.replace(path)


def package_paths(distro):
    if distro == "ubuntu":
        return "/usr/sbin/greetd", "/usr/sbin/agreety", "_greetd", 7
    user = "greetd" if distro == "fedora" else "greeter"
    return "/usr/bin/greetd", "/usr/bin/agreety", user, 1


def provision_ubuntu_greetd(greetd):
    if os.access(greetd, os.X_OK):
        return
    # Ubuntu enables the package's display manager alias on a fresh install.
    # The dedicated target has its own service and does not use that alias.
    alias = SYSTEMD / "display-manager.service"
    absent = not alias.exists() and not alias.is_symlink()
    try:
        subprocess.run(["/usr/bin/apt-get", "install", "--no-install-recommends", "greetd"], check=True)
    finally:
        if absent and alias.is_symlink() and alias.readlink().name == "greetd.service":
            alias.unlink()


def lock_policy_ok(path):
    info = path.stat()
    return path.is_file() and info.st_uid == 0 and not (info.st_mode & 0o022)


def install_session(distro, unsupported_gpu):
    lock_policy = PAM / "nooken-lock"
    if not lock_policy.exists() and not lock_policy.is_symlink():
        write(lock_policy, "#%PAM-1.0\n" + (
            "@include common-auth\n@include common-account\n" if distro == "ubuntu"
            else "auth include system-auth\naccount include system-auth\n"))
    if not lock_policy_ok(lock_policy):
        raise ValueError(f"Check the ownership and permissions of {lock_policy}.")

    for name, mode in (("session", 0o755), ("display.conf", 0o644),
                       ("graphical-session", 0o644), ("shortcuts.py", 0o644)):
        write(CONFIG / name, (SOURCE / name).read_bytes(), mode)
    # install.sh runs under umask 077, so new folders start as 0700. greetd
    # starts the session as the player, who must be able to reach it.
    for folder in (CONFIG.parent, CONFIG):
        folder.chmod(0o755)
    gpu_flag = CONFIG / "unsupported-gpu"
    if unsupported_gpu:
        write(gpu_flag, "")
    else:
        gpu_flag.unlink(missing_ok=True)


def check_entry():
    if ENTRY.is_symlink() or (ENTRY.exists() and (
            not ENTRY.is_file() or ENTRY.read_bytes() != SESSION_ENTRY.encode())):
        raise ValueError(f"Refusing to change an existing session at {ENTRY}.")


def register_login(user, distro, unsupported_gpu):
    check_entry()
    if STATE.exists() or systemctl("get-default") == TARGET:
        raise ValueError("Restore the previous desktop before adding a login session.")
    if not all(os.access("/usr/bin/" + binary, os.X_OK) for binary in ("sway", "swayidle")):
        raise ValueError("Install Sway and swayidle before registering the session.")
    check_account(user)
    install_session(distro, unsupported_gpu)
    # Publish last. Login managers can discover this file as soon as it exists.
    if not ENTRY.parent.exists():
        ENTRY.parent.mkdir()
        ENTRY.parent.chmod(0o755)
    write(ENTRY, SESSION_ENTRY)


def remove_login():
    check_entry()
    ENTRY.unlink(missing_ok=True)
    # A running session still uses the shared locker and compositor files.


def check_account(user):
    account = pwd.getpwnam(user)
    if account.pw_uid == 0 or not all(ch.isascii() and (ch.isalnum() or ch in "-_") for ch in user):
        raise ValueError("Choose a regular Linux account for the Nooken session.")
    status = subprocess.check_output(["/usr/bin/passwd", "-S", user], text=True).split()
    if len(status) < 2 or status[1] not in {"P", "PS"}:
        raise ValueError("Set a Linux account password before enabling the session lock.")


def configure(user, distro, unsupported_gpu):
    check_account(user)
    greetd, agreety, greeter, vt = package_paths(distro)
    if distro == "ubuntu":
        provision_ubuntu_greetd(greetd)
    pwd.getpwnam(greeter)
    if not all(os.access(binary, os.X_OK) for binary in (greetd, agreety, "/usr/bin/sway", "/usr/bin/swayidle")):
        raise ValueError("Install greetd, Sway and swayidle before setting up the boot session.")

    saved = json.loads(STATE.read_text()) if STATE.exists() else None
    if saved and saved["user"] != user:
        raise ValueError("Restore the previous desktop before setting up Nooken for another account.")
    if not saved:
        previous = systemctl("get-default")
        if not previous or previous == TARGET:
            raise ValueError("Could not identify the current system boot target.")
        write(STATE, json.dumps({"target": previous, "user": user}) + "\n", 0o600)

    # Authenticate through the distribution's existing account and session stack.
    write(PAM / "nooken-desktop", f"""#%PAM-1.0
auth include greetd
account include greetd
session required pam_env.so conffile={CONFIG}/session.env readenv=0
session include greetd
""")
    write(CONFIG / "session.env", "XDG_SESSION_TYPE DEFAULT=wayland\nXDG_SESSION_DESKTOP DEFAULT=Nooken\n")
    install_session(distro, unsupported_gpu)

    session = CONFIG / "session"
    write(CONFIG / "greetd.toml", f"""[terminal]
vt = {vt}
text_mode = true

[general]
service = "nooken-desktop"
source_profile = false
runfile = "/run/nooken-greetd.run"

[default_session]
command = "{agreety} --cmd {session}"
user = "{greeter}"

[initial_session]
command = "{session} boot"
user = "{user}"
""")
    wait_for_drm = "/usr/bin/omarchy-system-wait-drm"
    pre_start = f"ExecStartPre=-{wait_for_drm}\n" if distro == "omarchy" and shutil.which(wait_for_drm) else ""
    write(SYSTEMD / SERVICE, f"""[Unit]
Description=Nooken login
After=systemd-user-sessions.service plymouth-quit-wait.service display-manager.service getty@tty{vt}.service
Conflicts=display-manager.service getty@tty{vt}.service

[Service]
{pre_start}ExecStart={greetd} --config {CONFIG}/greetd.toml
IgnoreSIGPIPE=no
SendSIGHUP=yes
TimeoutStopSec=30s
KeyringMode=shared
Restart=on-failure
RestartSec=1s
""")
    write(SYSTEMD / TARGET, f"""[Unit]
Description=Nooken desktop
Requires=multi-user.target {SERVICE}
After=multi-user.target {SERVICE}
AllowIsolate=yes
""")
    systemctl("daemon-reload")
    systemctl("set-default", TARGET)


def restore():
    if not STATE.exists():
        return
    previous = json.loads(STATE.read_text())["target"]
    if systemctl("get-default") == TARGET:
        systemctl("set-default", previous)
    for path in (SYSTEMD / TARGET, SYSTEMD / SERVICE):
        path.unlink(missing_ok=True)
    systemctl("daemon-reload")
    # Keep the session files until after reboot so a running game can still lock.
    STATE.unlink()


def set_boot_art(enable, disk_sign_in=False):
    answer = BOOT_ART / "answer"
    if not enable and not BOOT_ART_CONFIG.exists() and not answer.exists():
        return
    if enable:
        release = dict(line.split("=", 1) for line in (ETC / "os-release").read_text().splitlines() if "=" in line)
        version = release.get("VERSION_ID", "").strip('"')
        if release.get("ID", "").strip('"') != "omarchy" or not re.fullmatch(r"4\.6\.\d+", version):
            raise ValueError("This boot artwork requires the Omarchy 4.6 boot splash.")
        hooks = subprocess.check_output(["/usr/bin/bash", "-c", """
            source <(cat -- /etc/mkinitcpio.conf /etc/mkinitcpio.conf.d/*.conf) || exit
            printf '%s\\n' "${HOOKS[@]}"
        """], text=True).splitlines()
        if "omarchy-splash" not in hooks:
            raise ValueError("The Omarchy Quickshell boot splash is inactive.")
        if disk_sign_in and "encrypt" not in hooks:
            raise ValueError("Disk unlock sign-in requires Omarchy's graphical encrypt hook.")

    # Publish the assets before the drop-in. Restore every file if a
    # rebuild fails, including when the boot tool already updated one kernel.
    sources = {
        BOOT_ART / "Logo.qml": SOURCE / "boot-art/Logo.qml",
        BOOT_ART / "nooken-lock-banner.png": SOURCE.parent / "lock/art/nooken-lock-banner.png",
        answer: SOURCE / "boot-art/answer" if disk_sign_in else None,
        BOOT_ART_CONFIG: SOURCE / "boot-art/nooken-boot-art.conf",
    }
    session = CONFIG / "session"
    if enable and disk_sign_in and STATE.is_file():
        sources[session] = SOURCE / "session"
    if any(path.is_symlink() or (path.exists() and not path.is_file()) for path in sources):
        raise ValueError("A boot artwork path is already in use.")
    previous = {path: (path.read_bytes(), path.stat().st_mode & 0o777) if path.exists() else None
                for path in sources}
    rebuild = ["/usr/bin/omarchy-update-boot-splash"]
    try:
        if enable:
            BOOT_ART.mkdir(mode=0o755, parents=True, exist_ok=True)
            for destination, source in sources.items():
                if source is None:
                    destination.unlink(missing_ok=True)
                else:
                    write(destination, source.read_bytes(), 0o755 if destination == session else 0o644)
        else:
            BOOT_ART_CONFIG.unlink(missing_ok=True)
        subprocess.run(rebuild, check=True)
    except (OSError, subprocess.CalledProcessError):
        for path, content in previous.items():
            if content is None:
                path.unlink(missing_ok=True)
            else:
                write(path, *content)
        subprocess.run(rebuild, check=True)
        raise
    if not enable:
        for path in sources.keys() - {BOOT_ART_CONFIG}:
            path.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    for action in ("install", "login"):
        install = actions.add_parser(action)
        install.add_argument("user")
        install.add_argument("distro", choices=("omarchy", "arch", "ubuntu", "fedora"))
        install.add_argument("--allow-unsupported-gpu", action="store_true")
    actions.add_parser("remove-login")
    actions.add_parser("restore")
    actions.add_parser("boot-art").add_argument("--disk-unlock-sign-in", action="store_true")
    actions.add_parser("restore-boot-art")
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.exit(1, "Nooken boot setup requires sudo.\n")
    try:
        with open("/run/lock/nooken-desktop.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if args.action == "restore":
                restore()
            elif args.action == "boot-art":
                set_boot_art(True, args.disk_unlock_sign_in)
            elif args.action == "restore-boot-art":
                set_boot_art(False)
            elif args.action == "remove-login":
                remove_login()
            elif args.action == "login":
                register_login(args.user, args.distro, args.allow_unsupported_gpu)
            else:
                configure(args.user, args.distro, args.allow_unsupported_gpu)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Nooken boot setup: {error}\n")


if __name__ == "__main__":
    main()
