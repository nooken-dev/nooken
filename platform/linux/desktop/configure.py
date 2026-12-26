#!/usr/bin/python3
"""Install the root-owned files for Landside's optional boot target."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import pwd
import shutil
import subprocess
import tempfile

ETC = Path("/etc")
SYSTEMD = ETC / "systemd/system"
CONFIG = ETC / "puffin-bay/desktop"
PAM = ETC / "pam.d"
SOURCE = Path(__file__).resolve().parent
TARGET = "puffin-bay-desktop.target"
SERVICE = "puffin-bay-greeter.service"
STATE = CONFIG / "previous-boot.json"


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
    return "/usr/bin/greetd", "/usr/bin/agreety", "greeter", 1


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


def configure(user, distro, unsupported_gpu):
    account = pwd.getpwnam(user)
    if account.pw_uid == 0 or not all(ch.isascii() and (ch.isalnum() or ch in "-_") for ch in user):
        raise ValueError("Choose a regular Linux account for the Landside session.")
    greetd, agreety, greeter, vt = package_paths(distro)
    status = subprocess.check_output(["/usr/bin/passwd", "-S", user], text=True).split()
    if len(status) < 2 or status[1] not in {"P", "PS"}:
        raise ValueError("Set a Linux account password before enabling the boot lock.")
    if distro == "ubuntu":
        provision_ubuntu_greetd(greetd)
    pwd.getpwnam(greeter)
    if not all(os.access(binary, os.X_OK) for binary in (greetd, agreety, "/usr/bin/sway", "/usr/bin/swayidle")):
        raise ValueError("Install greetd, Sway and swayidle before setting up the boot session.")

    saved = json.loads(STATE.read_text()) if STATE.exists() else None
    if saved and saved["user"] != user:
        raise ValueError("Restore the previous desktop before setting up Landside for another account.")
    if not saved:
        previous = systemctl("get-default")
        if not previous or previous == TARGET:
            raise ValueError("Could not identify the current system boot target.")
        write(STATE, json.dumps({"target": previous, "user": user}) + "\n", 0o600)

    # Authenticate through the distribution's existing account and session stack.
    write(PAM / "puffin-bay-desktop", f"""#%PAM-1.0
auth include greetd
account include greetd
session required pam_env.so conffile={CONFIG}/session.env readenv=0
session include greetd
""")
    write(CONFIG / "session.env", "XDG_SESSION_TYPE DEFAULT=wayland\nXDG_SESSION_DESKTOP DEFAULT=PuffinBay\n")
    lock_policy = PAM / "puffin-bay-lock"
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

    session = CONFIG / "session"
    write(CONFIG / "greetd.toml", f"""[terminal]
vt = {vt}
text_mode = true

[general]
service = "puffin-bay-desktop"
source_profile = false
runfile = "/run/puffin-bay-greetd.run"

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
Description=Landside login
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
Description=Landside desktop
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    install = actions.add_parser("install")
    install.add_argument("user")
    install.add_argument("distro", choices=("omarchy", "arch", "ubuntu"))
    install.add_argument("--allow-unsupported-gpu", action="store_true")
    actions.add_parser("restore")
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.exit(1, "Landside boot setup requires sudo.\n")
    try:
        with open("/run/lock/puffin-bay-desktop.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if args.action == "restore":
                restore()
            else:
                configure(args.user, args.distro, args.allow_unsupported_gpu)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Landside boot setup: {error}\n")


if __name__ == "__main__":
    main()
