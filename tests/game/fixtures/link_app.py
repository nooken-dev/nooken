#!/usr/bin/env python3
"""A single-instance app for testing links in an app's own scheme.

Like Electron, it keeps its lock in XDG_CONFIG_HOME. Starting it again passes
the link to the copy that holds the lock. Every copy appends JSON lines to a
log. To make a copy open something, write the address to its "open" file. With
"glib " in front, it uses GLib in place of xdg-open, as Firefox does. With
--several, every start opens a window, which answers a link with another one.

Usage: link_app.py LOG [--host] [--name=NAME] [option...] [link]
"""
import fcntl
import json
import os
import signal
import socket
import subprocess
import sys

log = sys.argv[1]
options = [arg for arg in sys.argv[2:] if arg.startswith("-")]
link = next((arg for arg in sys.argv[2:] if not arg.startswith("-")), "")
name = next((arg.split("=", 1)[1] for arg in options if arg.startswith("--name=")), "Link app")
config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
folder = os.path.join(config, name.lower().replace(" ", "-"))
os.makedirs(folder, mode=0o700, exist_ok=True)


def record(event, **values):
    with open(log, "a", encoding="utf-8") as output:
        output.write(json.dumps(dict(event=event, name=name, config=config, folder=folder, **values)) + "\n")


lock = open(os.path.join(folder, "lock"), "w", encoding="utf-8")
address = os.path.join(folder, "socket")
try:
    if "--several" not in options:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sender:
        # An address in a deep profile can be too long for a socket.
        os.chdir(folder)
        sender.sendto(link.encode("utf-8"), "socket")
    sys.exit(0)

os.chdir(folder)
if os.path.lexists(address):
    os.unlink("socket")
inbox = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
inbox.bind("socket")
record("start", display=os.environ.get("WAYLAND_DISPLAY", ""), link=link)

if "--host" in options:
    # A copy on the user's own desktop. It needs no window for these tests.
    signal.alarm(120)
    while True:
        received = inbox.recv(65536).decode("utf-8")
        record("link" if received else "raise", link=received)

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk

window = Gtk.Window(title=name)
window.set_default_size(560, 300)
window.connect("destroy", Gtk.main_quit)
text = Gtk.Label()
text.set_line_wrap(True)
body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=24, margin=32)
body.pack_start(text, True, True, 0)
window.add(body)


def show(message):
    text.set_markup(f'<span size="x-large">{GLib.markup_escape_text(message)}</span>')


def receive(value):
    record("link", link=value)
    show("Link received\n" + value)
    if "--several" in options:
        Gio.AppInfo.launch_default_for_uri("puffin-test://from/portal", None)


def incoming(*_):
    value = inbox.recv(65536).decode("utf-8")
    if value:
        receive(value)
    else:
        record("raise", link="")
    return True


def outgoing():
    try:
        with open("open", encoding="utf-8") as request:
            target = request.read().strip()
        os.unlink("open")
    except FileNotFoundError:
        return True
    if target.startswith("glib "):
        Gio.AppInfo.launch_default_for_uri(target.removeprefix("glib "), None)
    else:
        subprocess.Popen(["xdg-open", target])
    return True


show("Waiting for a link")
if link:
    receive(link)
GLib.io_add_watch(inbox.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN, incoming)
GLib.timeout_add(50, outgoing)
window.show_all()
Gtk.main()
