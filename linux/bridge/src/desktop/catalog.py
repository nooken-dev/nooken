"""Read Linux desktop metadata without launching apps or opening a display."""

import base64
import functools
import json
import os
import re
import shutil
import signal
import stat
import sys

import gi

# A broken filesystem or icon loader must not leave a refresh pending forever.
signal.alarm(8)

# Login sessions usually provide the export paths. WSLg may have no session
# setup at all. Respect an explicitly configured XDG search path.
if not os.environ.get("XDG_DATA_DIRS"):
    data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    os.environ["XDG_DATA_DIRS"] = ":".join([
        os.path.join(data, "flatpak/exports/share"),
        "/usr/local/share", "/usr/share",
        "/var/lib/flatpak/exports/share", "/var/lib/snapd/desktop",
    ])

gi.require_version("Gtk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, Gio, GLib, Gtk

theme = Gtk.IconTheme.new()
theme.set_custom_theme("Adwaita")  # Includes hicolor and pixmaps fallback.
size = 48
field = re.compile(r"%.|%$", re.DOTALL)
display_keys = {"DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET",
                "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS"}
search_path = os.pathsep.join(p for p in os.get_exec_path() if os.path.isabs(p))


@functools.lru_cache(maxsize=256)
def png(path):
    """Never send the original file, image metadata or full-size pixels."""
    info = os.stat(path)
    if not stat.S_ISREG(info.st_mode) or info.st_size > 2 * 1024 * 1024:
        return ""
    fmt, width, height = GdkPixbuf.Pixbuf.get_file_info(path)
    if not fmt or not (0 < width <= 4096 and 0 < height <= 4096):
        return ""
    pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, size, size, True)
    ok, raw = pixbuf.save_to_bufferv("png", [], [])
    if ok and len(raw) <= 16 * 1024:
        return base64.b64encode(raw).decode("ascii")
    return ""


def icon_for(icon):
    try:
        if isinstance(icon, Gio.FileIcon):
            path = icon.get_file().get_path()
        elif isinstance(icon, Gio.ThemedIcon):
            found = theme.lookup_by_gicon(icon, size, Gtk.IconLookupFlags.FORCE_SIZE)
            path = found and found.get_filename()
        else:
            return ""
        if path and path.lower().endswith((".png", ".svg", ".svgz", ".xpm", ".ico")):
            return png(path)
    except (GLib.Error, ValueError, OSError):
        pass  # A broken or missing icon should never hide an application.
    return ""


def desktop_icon(apps, *ids):
    for desktop_id in ids:
        app = apps.get(desktop_id)
        if app:
            image = icon_for(app.get_icon())
            if image:
                return image
    return ""


def shortcut_icons(apps, pdf):
    # A built-in shortcut can use a different wrapper or arguments from the
    # distribution's launcher. Read its icon without borrowing that command.
    ids = {
        "firefox": ("firefox.desktop", "org.mozilla.firefox.desktop"),
        "chrome": ("google-chrome.desktop", "com.google.Chrome.desktop"),
        "t3": ("com.t3tools.T3Code.desktop",),
        "editor": ("org.xfce.mousepad.desktop", "mousepad.desktop"),
        "terminal": ("xfce4-terminal.desktop", "foot.desktop", "org.codeberg.dnkl.foot.desktop"),
        "calculator": ("galculator.desktop",),
        "opencode": ("opencode.desktop", "ai.opencode.desktop"),
        "codex": ("codex.desktop", "com.openai.codex.desktop"),
        "claude": ("claude-code.desktop", "claude.desktop"),
        "animation": ("gtk3-demo.desktop", "org.gtk.Demo4.desktop"),
    }
    icons = {kind: desktop_icon(apps, *desktop_ids) for kind, desktop_ids in ids.items()}
    firefox = os.path.expanduser("~/.local/opt/puffin-firefox/icon.png")
    icons["firefox"] = icon_for(Gio.FileIcon.new(Gio.File.new_for_path(firefox))) or icons["firefox"]
    icons["terminal"] = icons["terminal"] or icon_for(Gio.ThemedIcon.new("utilities-terminal"))
    viewers = {
        "papers": ("org.gnome.Papers.desktop",),
        "evince": ("org.gnome.Evince.desktop", "evince.desktop"),
        "zathura": ("org.pwmt.zathura.desktop", "zathura.desktop"),
    }
    icons["pdf"] = desktop_icon(apps, *viewers.get(pdf, ()))
    return {kind: image for kind, image in icons.items() if image}


def linux_program(name, search=search_path):
    # WSL adds Windows programs to PATH. Interop programs open outside the
    # nested display instead of presenting a Linux GUI.
    path = shutil.which(name, path=search)
    if not path or not os.path.isabs(path) or not os.path.isfile(path):
        return None
    for candidate in (path, os.path.realpath(path)):
        if candidate.lower().endswith((".exe", ".cmd", ".bat", ".com", ".desktop")):
            return None
        if os.path.basename(candidate) in ("wslview", "wsl-open"):
            return None
    return path


def resolve_env(args):
    # Keep legitimate "env NAME=value app" launchers, but resolve the program
    # with the effective PATH. Never let env select the parent display.
    i, search = 0, search_path
    while i < len(args):
        word = args[i]
        if word == "--":
            i += 1
            break
        if word in ("-u", "--unset") and i + 1 < len(args):
            if args[i+1] in display_keys:
                return False
            i += 2
        elif word.startswith("--unset=") and word.split("=", 1)[1] not in display_keys:
            i += 1
        elif word.startswith("-"):
            return False
        else:
            break
    while i < len(args) and "=" in args[i]:
        key, value = args[i].split("=", 1)
        if key in display_keys:
            return False
        if key == "PATH":
            search = os.pathsep.join(p for p in value.split(os.pathsep) if os.path.isabs(p))
        i += 1
    if i >= len(args):
        return False
    target = linux_program(args[i], search)
    if not target or os.path.basename(target) == "env":
        return False
    args[i] = target
    return True


def command(app):
    # GIO handles key-file escaping. Tokenize before inserting metadata so
    # spaces, shell punctuation and percent signs in a name stay literal.
    _, argv = GLib.shell_parse_argv(app.get_commandline())
    binary = linux_program(argv[0]) if argv else None
    if not binary:
        return None
    replacements = {"%c": app.get_name(), "%k": app.get_filename(), "%%": "%"}
    # The launcher opens an app without files or URLs. Discard deprecated
    # field codes as well. Unknown codes invalidate an Exec line.
    replacements.update(("%" + code, "") for code in "fFuUdDnNvm")
    args = []
    for word in argv[1:]:
        if word == "%i":
            icon = app.get_string("Icon")
            if icon:
                args.extend(["--icon", icon])
        else:
            expanded = field.sub(lambda m: replacements[m[0]], word)
            if expanded or not word:
                args.append(expanded)
    if os.path.basename(binary) == "env" and not resolve_env(args):
        return None
    return binary, args


def stamp(path):
    info = os.stat(path)
    return info.st_dev, info.st_ino, *divmod(info.st_ctime_ns, 1_000_000_000)


def entry(app):
    if not app.should_show() or app.get_boolean("Terminal") or not app.get_commandline():
        return None
    invocation = command(app)
    if not invocation:
        return None
    binary, args = invocation
    cwd = app.get_string("Path") or None
    if cwd and not (os.path.isabs(cwd) and os.path.isdir(cwd)):
        return None
    name = " ".join(app.get_name().split())
    if not name:
        return None
    terms = [app.get_string("Name"), app.get_generic_name(),
             os.path.basename(binary), *app.get_keywords()]
    # Resolve Files by desktop role. Translated labels, a folder icon or
    # advertising support for directories alone do not imply a file manager.
    categories = (app.get_categories() or "").split(";")
    return dict(id=app.get_id(), name=name[:160], icon=icon_for(app.get_icon()),
                file_manager="FileManager" in categories,
                terms=" ".join(filter(None, terms))[:512],
                source=app.get_filename(), source_stamp=stamp(app.get_filename()),
                binary=binary, args=args, cwd=cwd)


def files_entry(binary):
    # The private runtime deliberately installs no system .desktop entry.
    # Its launcher is a symlink into the versioned package tree.
    source_stamp = stamp(binary)
    base = os.path.dirname(os.path.realpath(binary))
    svg = os.path.join(base, "usr/share/icons/hicolor/scalable/apps/org.gnome.Nautilus.svg")
    icon = (icon_for(Gio.FileIcon.new(Gio.File.new_for_path(svg)))
            or icon_for(Gio.ThemedIcon.new("org.gnome.Nautilus"))
            or icon_for(Gio.ThemedIcon.new("folder")))
    return dict(id="nautilus", name="Files", icon=icon,
                terms="GNOME Nautilus files folders directories file manager",
                binary=binary, args=[], cwd=None, source=binary, source_stamp=source_stamp)


entries = []
# GIO resolves desktop IDs, user overrides, Hidden tombstones, TryExec,
# localized keys, NoDisplay and desktop-specific visibility rules.
desktop_apps = {app.get_id(): app for app in Gio.AppInfo.get_all()}
for app in desktop_apps.values():
    try:
        item = entry(app)
        if item:
            entries.append(item)
    except (GLib.Error, ValueError, KeyError, OSError):
        continue
# Only the bridge can supply the canonical Files executable. Keep all
# desktop entries and the registered handler when it is unavailable.
manager = None
options = dict(zip(sys.argv[1::2], sys.argv[2::2]))
files = options.get("--files")
if files and linux_program(files):
    try:
        manager = files_entry(files)
    except OSError:
        pass  # Uninstalled during the scan.
if manager:
    entries = [item for item in entries if item["id"] != "org.gnome.Nautilus.desktop"]
    entries.append(manager)
else:
    default = Gio.AppInfo.get_default_for_type("inode/directory", False)
    manager = next((item for item in entries if default and item["id"] == default.get_id()), None)
if not manager:
    manager = min((item for item in entries if item["file_manager"]),
                  key=lambda item: item["id"], default=None)
for item in entries:
    item["file_manager"] = item is manager
# A player may choose a portable program without a .desktop launcher.
# Store a single private symlink, never shell source or argument strings.
folder = os.path.join(GLib.get_user_data_dir(), "puffin-bay", "shortcuts")
try:
    info = os.lstat(folder)
    if stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid():
        with os.scandir(folder) as files:
            for link in files:
                try:
                    if (not link.is_symlink() or not link.name.endswith(".app")
                            or link.stat(follow_symlinks=False).st_uid != os.getuid()):
                        continue
                    path = os.readlink(link.path)
                    label = link.name[:-4]
                    if (not label or not label.isprintable() or not path.isprintable()
                            or not os.path.isabs(path) or not linux_program(path)):
                        continue
                    base = os.path.basename(path)
                    entries.append(dict(id="user-shortcut:"+link.name, name=label[:160],
                                        terms="shortcut portable " + base, binary=path, args=[],
                                        source=link.path, cwd=None,
                                        icon=icon_for(Gio.ThemedIcon.new(base))))
                except (OSError, GLib.Error, ValueError):
                    continue
except OSError:
    pass
entries.sort(key=lambda item: (item["name"].casefold(), item["id"]))
print(json.dumps(dict(apps=entries, icons=shortcut_icons(desktop_apps, options.get("--pdf")))))
