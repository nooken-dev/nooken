"""Put the game's dock surface above the companion workspace's windows."""

import json

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
gi.require_version("GtkLayerShell", "0.1")
gi.require_foreign("cairo")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk, GtkLayerShell


class Surface:
    def __init__(self, monitor, clicked):
        self.window = Gtk.Window()
        self.window.set_decorated(False)
        self.window.set_app_paintable(True)
        self.window.set_visual(self.window.get_screen().get_rgba_visual())
        self.window.get_style_context().add_class("puffin-dock")
        GtkLayerShell.init_for_window(self.window)
        GtkLayerShell.set_namespace(self.window, "puffin-bay-dock")
        GtkLayerShell.set_layer(self.window, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_monitor(self.window, monitor)
        self.contents = Gtk.Fixed()
        self.image = Gtk.Image()
        self.window.add(self.contents)
        self.contents.put(self.image, 0, 0)
        self.window.connect("key-press-event", self.key_pressed)
        self.buttons = []
        self.clicked = clicked
        self.modified = 0

    def key_pressed(self, _window, event):
        if event.keyval != Gdk.KEY_Escape:
            return False
        self.clicked({"command": "dock", "argument": "close"})
        return True

    def update(self, frame, pixels):
        top = frame["edge"] == "top"
        GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.TOP, top)
        GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.BOTTOM, not top)
        GtkLayerShell.set_exclusive_zone(self.window, frame["reserve"])
        if hasattr(GtkLayerShell, "set_keyboard_mode"):
            mode = GtkLayerShell.KeyboardMode.ON_DEMAND if frame["menu"] else GtkLayerShell.KeyboardMode.NONE
            GtkLayerShell.set_keyboard_mode(self.window, mode)
        width, height = frame["width"], frame["height"]
        pixbuf = GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(pixels), GdkPixbuf.Colorspace.RGB, True, 8,
                                               width, height, width * 4)
        self.image.set_from_surface(Gdk.cairo_surface_create_from_pixbuf(pixbuf, frame["scale"], None))
        for button in self.buttons:
            self.contents.remove(button)
        self.buttons.clear()
        for item in frame["buttons"]:
            x, y, width, height = item["bounds"]
            button = Gtk.Button()
            button.get_style_context().add_class("puffin-dock-hit")
            button.get_accessible().set_name(item["name"])
            button.set_size_request(width, height)
            button.connect("clicked", lambda _button, item=item: self.clicked(item))
            self.contents.put(button, x, y)
            self.buttons.append(button)
        self.window.resize(frame["width"] // frame["scale"], frame["height"] // frame["scale"])
        self.window.show_all()


def run(sway, folder, panel_action, send, read, write):
    display = Gdk.Display.get_default()
    if not display or not GtkLayerShell.is_supported():
        raise SystemExit("The Puffin Bay dock requires a Wayland layer-shell compositor.")
    style = Gtk.CssProvider()
    style.load_from_data(b"window.puffin-dock, button.puffin-dock-hit { background: transparent; border: 0; "
                         b"box-shadow: none; padding: 0; min-width: 0; min-height: 0; }")
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    catalog = {}

    def inventory(_monitor=None):
        catalog.clear()
        catalog.update({app.get_id(): app for app in Gio.AppInfo.get_all()
                        if app.get_id() and app.get_display_name() and app.should_show()})
        apps = [{"id": key, "name": app.get_display_name()} for key, app in catalog.items()]
        write(folder / "dock-apps.json", {"apps": sorted(apps, key=lambda app: app["name"].casefold())})

    monitor = Gio.AppInfoMonitor.get()
    monitor.connect("changed", inventory)
    inventory()
    surfaces = {}
    snapshot = folder / "outputs.json"
    modified_snapshot = 0
    visible_outputs = set()

    def clicked(name, item):
        command, argument = item["command"], item["argument"]
        try:
            if command == "launch":
                app = catalog.get(argument)
                if app and any(output["name"] == name for output in sway.outputs()):
                    sway.command(f"focus output {name}")
                    app.launch([], display.get_app_launch_context())
                send(folder, action="dock", output=name, key="close")
            else:
                panel_action(sway, folder, name, command, argument)
                if command in ("focus", "workspace"):
                    send(folder, action="dock", output=name, key="close")
        except (OSError, GLib.Error) as error:
            print(f"Puffin Bay dock: {error}", flush=True)

    def monitor_for(rect):
        for index in range(display.get_n_monitors()):
            result = display.get_monitor(index)
            geometry = result.get_geometry()
            if all(getattr(geometry, key) == rect[key] for key in ("x", "y", "width", "height")):
                return result
        return None

    def sync():
        nonlocal modified_snapshot, visible_outputs
        try:
            modified = snapshot.stat().st_mtime_ns
        except OSError:
            return GLib.SOURCE_CONTINUE
        if modified != modified_snapshot:
            modified_snapshot = modified
            visible_outputs = {name for name, panel in read(snapshot).get("panels", {}).items() if panel["visible"]}
        frames = {name: folder / f"dock-{name}.frame" for name in visible_outputs}
        for name in surfaces.keys() - frames.keys():
            surfaces.pop(name).window.destroy()
        for name, path in frames.items():
            surface = surfaces.get(name)
            try:
                modified = path.stat().st_mtime_ns
                if surface and surface.modified == modified:
                    continue
                with path.open("rb") as stream:
                    frame = json.loads(stream.readline())
                    pixels = stream.read()
            except (OSError, ValueError):
                continue
            screen = monitor_for(frame["rect"])
            if not screen or len(pixels) != frame["width"] * frame["height"] * 4:
                continue
            if surface is None:
                surface = Surface(screen, lambda item, name=name: clicked(name, item))
                surfaces[name] = surface
            else:
                GtkLayerShell.set_monitor(surface.window, screen)
            surface.update(frame, pixels)
            surface.modified = modified
        return GLib.SOURCE_CONTINUE

    GLib.timeout_add(100, sync)
    Gtk.main()
