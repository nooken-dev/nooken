#!/usr/bin/python3
"""A native, account-free picture viewer for the window management exercise."""

import os
from pathlib import Path
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk


def main(name):
    image = Path(__file__).with_name(f"{name}.jpg")
    display = Gdk.Display.get_default()
    if display is None or display.get_name() != os.environ["WAYLAND_DISPLAY"]:
        raise RuntimeError("The viewer needs the game's private Wayland display")
    window = Gtk.Window(title=name, decorated=False)
    window.set_default_size(640, 400)
    window.connect("destroy", Gtk.main_quit)
    photo = Gtk.EventBox()
    caption = Gtk.Label(label=name, halign=Gtk.Align.START, valign=Gtk.Align.END)
    photo.add(caption)
    window.add(photo)
    style = Gtk.CssProvider()
    style.load_from_data(f"""
        #photo {{
            background: #142d36 url("{image.as_uri()}") center / cover no-repeat;
        }}
        #caption {{
            font: bold 16px Sans;
            margin: 14px;
            padding: 7px 12px;
            background: rgba(5, 22, 29, .78);
            border-radius: 8px;
            color: white;
        }}
    """.encode())
    for widget, identifier in ((photo, "photo"), (caption, "caption")):
        widget.set_name(identifier)
        widget.get_style_context().add_provider(style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    def pick(_widget, event):
        caption.set_text(f"★  {name}")
        window.set_title(f"{name} picked {int(event.x)} {int(event.y)}")

    def key(_widget, event):
        if event.keyval == Gdk.KEY_f:
            caption.set_text(name)
            window.set_title(f"{name} cleared")

    photo.connect("button-press-event", pick)
    window.connect("key-press-event", key)
    window.show_all()
    Gtk.main()


if __name__ == "__main__":
    main(sys.argv[1])
