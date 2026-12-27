#!/usr/bin/python3 -I
"""Open links and documents in the current Nooked session."""
import os
import re
import socket
import subprocess
import sys


def command(value):
    if value.lower().startswith(("https://", "http://", "nooken://install/")):
        target = os.environ.get("NOOKEN_WEB_LINK_SOCKET")
        if not target:
            raise ValueError
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sender:
            sender.setblocking(False)
            sender.sendto(value.encode("utf-8"), target)
        return None
    directory = os.path.dirname(os.path.realpath(__file__))
    return ["/usr/bin/python3", "-I", "-B", os.path.join(directory, "nooked-open.py"), "--open", value]


def started_by_glib(args):
    """Run a program for GLib, unless it was chosen to open an app's own link.

    Firefox and other GTK apps start the handler themselves. That copy would
    have the profile of the app that asked, or reach one outside the game.
    """
    os.environ["GIO_LAUNCHED_DESKTOP_FILE_PID"] = str(os.getpid())
    try:
        with open(os.environ["GIO_LAUNCHED_DESKTOP_FILE"], encoding="utf-8") as entry:
            types = re.findall(r"^MimeType\s*=(.*)", entry.read(), re.MULTILINE)
        schemes = re.findall(r"x-scheme-handler/([^;\s]+)", ";".join(types).lower())
        for value in args[1:]:
            if value.partition(":")[0].lower() in set(schemes) - {"http", "https", "file"}:
                args = command(value)
                if args is None:
                    sys.exit(0)
                break
    except (KeyError, OSError, UnicodeError):
        pass
    os.execvp(args[0], args)


def main():
    args = sys.argv[1:]
    name = os.path.basename(sys.argv[0])
    if name == "gio-launch-desktop":
        started_by_glib(args)
    gio = name == "gio"
    if gio:
        if args[:1] != ["open"]:
            os.execv("/usr/bin/gio", ["gio", *args])
        args = args[1:]
    if args[:1] == ["--"]:
        args = args[1:]
    if not args or (not gio and len(args) != 1) or args[0].startswith("-"):
        return 1
    try:
        for value in args[:-1]:
            launch = command(value)
            if launch:
                subprocess.Popen(launch)
        launch = command(args[-1])
        if launch:
            os.execv(launch[0], launch)
    except (OSError, UnicodeError, ValueError):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
