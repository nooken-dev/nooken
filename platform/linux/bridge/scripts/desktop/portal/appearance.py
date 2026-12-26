"""Settings portal shared by the two private launchers.

The bridge prepends this file to each Python command. The launcher imports
Gio and GLib only when available and only connects to its own session bus.
"""

DESKTOP = "org.freedesktop.portal.Desktop"
PORTAL = "/org/freedesktop/portal/desktop"
SETTINGS = "org.freedesktop.portal.Settings"
SETTINGS_XML = f"""<node>
  <interface name="{SETTINGS}">
    <property name="version" type="u" access="read"/>
    <signal name="SettingChanged"><arg type="s"/><arg type="s"/><arg type="v"/></signal>
    <method name="ReadAll"><arg type="as"/><arg type="a{{sa{{sv}}}}" direction="out"/></method>
    <method name="Read"><arg type="s"/><arg type="s"/><arg type="v" direction="out"/></method>
    <method name="ReadOne"><arg type="s"/><arg type="s"/><arg type="v" direction="out"/></method>
  </interface>
</node>"""


class Appearance:
    def __init__(self, bus):
        self.bus = bus
        self.settings = self.values(os.environ.get("NOOKEN_APP_THEME", "system"))
        self.info = Gio.DBusNodeInfo.new_for_xml(SETTINGS_XML)
        bus.register_object(PORTAL, self.info.lookup_interface(SETTINGS), self.read,
                            lambda *_: GLib.Variant("u", 2))
        # DO_NOT_QUEUE prevents taking over if another service releases the name.
        result = bus.call_sync(
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
            "RequestName", GLib.Variant("(su)", (DESKTOP, 4)), GLib.VariantType.new("(u)"),
            Gio.DBusCallFlags.NO_AUTO_START, 1000, None)
        if result.unpack() != (1,):
            raise RuntimeError

    @staticmethod
    def values(theme):
        # The standard preference also drives web prefers-color-scheme.
        # GTK 3 on Wayland asks for the GNOME interface namespace instead.
        scheme = {"dark": 1, "light": 2}.get(theme, 0)
        name = {"dark": "prefer-dark", "light": "prefer-light"}.get(theme, "default")
        return {
            "org.freedesktop.appearance": {"color-scheme": GLib.Variant("u", scheme)},
            "org.gnome.desktop.interface": {
                "color-scheme": GLib.Variant("s", name),
                "gtk-theme": GLib.Variant("s", "Adwaita-dark" if theme == "dark" else "Adwaita"),
                # With a partial Settings portal GTK reports zero Xft
                # antialiasing and DPI. Chrome then rasterizes its tab labels
                # with binary edges. A virtual screen has no fixed RGB stripe
                # order, so use grayscale coverage at the default 96 dpi.
                "font-antialiasing": GLib.Variant("s", "grayscale"),
                "font-hinting": GLib.Variant("s", "slight"),
                "text-scaling-factor": GLib.Variant("d", 1.0),
            },
        }

    def read(self, _bus, _sender, _path, _interface, method, parameters, invocation):
        if method == "ReadAll":
            namespaces, = parameters.unpack()
            found = {}
            for name, entries in self.settings.items():
                if not namespaces or any(
                        not pattern or pattern == name or
                        (pattern.endswith("*") and name.startswith(pattern[:-1]))
                        for pattern in namespaces):
                    found[name] = entries
            invocation.return_value(GLib.Variant("(a{sa{sv}})", (found,)))
            return
        name, key = parameters.unpack()
        value = self.settings.get(name, {}).get(key)
        if value is None:
            invocation.return_dbus_error("org.freedesktop.portal.Error.NotFound", "No override")
            return
        # Legacy Read intentionally has one more level of variant than ReadOne.
        if method == "Read":
            value = GLib.Variant("v", value)
        invocation.return_value(GLib.Variant("(v)", (value,)))

    def set_theme(self, theme):
        if theme not in ("dark", "light", "system"):
            return
        previous = self.settings
        self.settings = self.values(theme)
        for name, entries in self.settings.items():
            for key, value in entries.items():
                if not value.equal(previous[name][key]):
                    self.bus.emit_signal(None, PORTAL, SETTINGS, "SettingChanged",
                                         GLib.Variant("(ssv)", (name, key, value)))
