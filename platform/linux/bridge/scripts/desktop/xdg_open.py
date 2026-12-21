#!/usr/bin/python3 -I
"""Open links and documents in the current Puffin Bay session."""
import os
import socket
import subprocess
import sys


def command(value):
    if value.lower().startswith(("https://", "http://")):
        target = os.environ.get("PUFFIN_WEB_LINK_SOCKET")
        if not target:
            raise ValueError
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sender:
            sender.setblocking(False)
            sender.sendto(value.encode("utf-8"), target)
        return None
    directory = os.path.dirname(os.path.realpath(__file__))
    return ["/usr/bin/python3", "-I", "-B", os.path.join(directory, "puffin-open.py"), "--open", value]


def main():
    args = sys.argv[1:]
    gio = os.path.basename(sys.argv[0]) == "gio"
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
