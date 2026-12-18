#!/usr/bin/python3
"""Disposable Wayland client for the island drag-and-drop test."""
import os
from pathlib import Path

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

root = Path(os.environ["PUFFIN_WORKSPACE_QA"])
assert root.is_absolute() and root.name.startswith("workspace.")
files = [root / "Bay + snow #1 雪.mp4", root / "Pier.md"]
assert files[0].is_file()
files[1].write_text("Notes from the pier.\n", encoding="utf-8")


def send(_widget, _context, data, _info, _time):
    items = files if (root / "multiple").exists() else files[:1]
    data.set_uris([item.as_uri() for item in items])


window = Gtk.Window(title="File transfer test")
window.connect("destroy", Gtk.main_quit)
source = Gtk.EventBox()
source.add(Gtk.Label(label=files[0].name))
source.drag_source_set(Gdk.ModifierType.BUTTON1_MASK,
                       [Gtk.TargetEntry.new("text/uri-list", 0, 0)],
                       Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
source.connect("drag-data-get", send)
source.connect("drag-data-delete", lambda *_: (root / "unexpected-delete").touch())
source.connect("drag-end", lambda *_: (root / "ended").touch())
window.add(source)
window.show_all()
Gtk.main()
