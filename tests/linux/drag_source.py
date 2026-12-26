#!/usr/bin/python3
"""Disposable Wayland client for the island drag-and-drop test."""
import ctypes as c
import os
from pathlib import Path

import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, Gtk

root = Path(os.environ["NOOKEN_WORKSPACE_QA"])
assert root.is_absolute() and root.name.startswith("workspace.")
files = [root / "Bay + snow #1 雪.mp4", root / "Pier.md"]
assert files[0].is_file()
files[1].write_text("Notes from the pier.\n", encoding="utf-8")
opaque = root / "Sample.xyz"
opaque.write_bytes(b"\x00\xfe\x42")


# Gtk.Clipboard.set_with_data is not exposed by PyGObject.
class Target(c.Structure):
    _fields_ = [("target", c.c_char_p), ("flags", c.c_uint), ("info", c.c_uint)]


clip = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
gtk = c.CDLL("libgtk-3.so.0")
ptr = c.c_void_p
gtk.gtk_selection_data_get_target.argtypes = [ptr]
gtk.gtk_selection_data_get_target.restype = ptr
gtk.gtk_selection_data_set.argtypes = [ptr, ptr, c.c_int, c.c_char_p, c.c_int]
gtk.gtk_clipboard_set_with_data.argtypes = [ptr, ptr, c.c_uint, ptr, ptr, ptr]
targets = (Target * 2)(Target(b"text/uri-list", 0, 0), Target(b"text/plain", 0, 1))


@c.CFUNCTYPE(None, ptr, ptr, c.c_uint, ptr)
def copy_files(_clip, data, info, _user):
    raw = b"plain text fallback" if info else "".join(
        f"{item.as_uri()}\r\n" for item in [*files, opaque]).encode()
    gtk.gtk_selection_data_set(data, gtk.gtk_selection_data_get_target(data), 8, raw, len(raw))


def key(_win, event):
    char = Gdk.keyval_name(event.keyval)
    if char == "i":
        pix = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, 42, 36)
        pix.fill(0x123456AA)
        clip.set_image(pix)
    elif char == "l":
        clip.set_text("https://example.org/from-app", -1)
    elif char == "f":
        assert gtk.gtk_clipboard_set_with_data(hash(clip), targets, 2, copy_files, None, None)
    elif char == "t":
        clip.set_text("Private notes · 岸\n", -1)
    return True


def send(_widget, _context, data, _info, _time):
    items = files if (root / "multiple").exists() else files[:1]
    data.set_uris([item.as_uri() for item in items])


window = Gtk.Window(title="File transfer test")
window.connect("key-press-event", key)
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
