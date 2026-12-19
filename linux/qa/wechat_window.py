#!/usr/bin/python3
"""Simulate WeChat's changing X11 size hints without an account."""
import os
from pathlib import Path

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, Gtk

display = Path(os.environ["WAYLAND_DISPLAY"])
assert display.is_socket() and display.match("puffin-??????/wayland")
assert display.parent.parent == Path(os.environ["XDG_RUNTIME_DIR"])
assert Path(os.environ["XAUTHORITY"]).parent == display.parent
assert os.environ["GDK_BACKEND"] == "x11"

window = Gtk.Window(decorated=False)
window.set_default_size(280, 380)
window.connect("destroy", Gtk.main_quit)
button = Gtk.Button(label="Sign in")
window.add(button)
minimum = (280, 380)
signed_in = False
clicked = False


def advertise_size(width, height):
    hints = Gdk.Geometry()
    hints.min_width, hints.min_height = minimum
    hints.max_width, hints.max_height = width, height
    window.get_window().set_geometry_hints(
        hints, Gdk.WindowHints.MIN_SIZE | Gdk.WindowHints.MAX_SIZE)
    stage = "clicked" if clicked else ("chat" if signed_in else "sign-in")
    window.set_title(f"QA WeChat {stage} {width}x{height}")


def configured(_window, event):
    advertise_size(event.width, event.height)
    return False


def press(_button):
    global minimum, signed_in, clicked
    if signed_in:
        clicked = True
    else:
        signed_in = True
        minimum = (420, 408)
        button.set_label("Open conversation")
    advertise_size(*window.get_size())


button.connect("clicked", press)
window.connect("configure-event", configured)
window.show_all()
advertise_size(280, 380)
Gtk.main()
