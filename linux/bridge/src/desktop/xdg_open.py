#!/usr/bin/python3 -I
"""Keep hosted HTTP links in Puffin Bay and let xdg-open handle other inputs."""
import os
import socket
import sys


def main():
    args = sys.argv[1:]
    if len(args) == 1 and args[0].lower().startswith(("https://", "http://")):
        target = os.environ.get("PUFFIN_WEB_LINK_SOCKET")
        if not target:
            return 1
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sender:
                sender.setblocking(False)
                sender.sendto(args[0].encode("utf-8"), target)
        except (OSError, UnicodeError):
            return 1
        return 0
    # xdg-open may consult BROWSER for some non-web arguments.
    os.environ.pop("BROWSER", None)
    os.execv("/usr/bin/xdg-open", ["xdg-open", *args])


if __name__ == "__main__":
    sys.exit(main())
