"""Resolve Linux desktop entries for discovery and managed document opens."""

import base64
import functools
import json
import os
import re
import shutil
import signal
import socket
import stat
import subprocess
import sys

import gi

# A broken filesystem or icon loader must not leave a refresh pending forever.
signal.alarm(8)

mode = sys.argv[1] if len(sys.argv) == 3 else ""
# Hosted apps ask with --open. The game answers a link by starting its handler
# with the app's own profile (--deliver) or a disposable one (--isolate).
opening = mode in ("--open", "--deliver", "--isolate")
checking = mode == "--chrome-handler"
relayed_keyring = os.environ.pop("NOOKEN_APP_KEYRING", "") == "1"
regular = os.environ.copy()
profile_data = regular.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
LINK_LIMIT = 32 * 1024
if opening:
    # Resolve choices from the user's regular desktop configuration even
    # when the requesting application has a separate profile.
    for key in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_DATA_DIRS"):
        original = os.environ.get(f"NOOKEN_ASSOCIATIONS_{key}")
        if original:
            os.environ[key] = original
        else:
            os.environ.pop(key, None)

# Login sessions usually provide the export paths. WSLg may have no session
# setup at all. Respect an explicitly configured XDG search path.
if not os.environ.get("XDG_DATA_DIRS"):
    data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    os.environ["XDG_DATA_DIRS"] = ":".join([
        os.path.join(data, "flatpak/exports/share"),
        "/usr/local/share", "/usr/share",
        "/var/lib/flatpak/exports/share", "/var/lib/snapd/desktop",
    ])

# The portable profile has its own writable home. Read the host desktop
# associations and launchers without using that home for application state.
if host_config := os.environ.get("NOOKEN_DESKTOP_CONFIG_HOME"):
    os.environ["XDG_CONFIG_HOME"] = host_config
if host_data := os.environ.get("NOOKEN_DESKTOP_DATA_HOME"):
    os.environ["XDG_DATA_DIRS"] = host_data + ":" + ":".join([
        os.path.join(host_data, "flatpak/exports/share"), os.environ["XDG_DATA_DIRS"]
    ])

from gi.repository import Gio, GLib

if not (opening or checking):
    gi.require_version("Gtk", "3.0")
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf, Gtk

    theme = Gtk.IconTheme.new()
    theme.set_custom_theme("Adwaita")  # Includes hicolor and pixmaps fallback.
size = 48
field = re.compile(r"%.|%$", re.DOTALL)
display_keys = {"DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET",
                "XAUTHORITY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
                "DBUS_STARTER_ADDRESS", "DBUS_STARTER_BUS_TYPE", "SESSION_MANAGER"}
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


def shortcut_icons(apps):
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
    firefox = os.path.expanduser("~/.local/opt/nooken-firefox/icon.png")
    icons["firefox"] = icon_for(Gio.FileIcon.new(Gio.File.new_for_path(firefox))) or icons["firefox"]
    icons["terminal"] = icons["terminal"] or icon_for(Gio.ThemedIcon.new("utilities-terminal"))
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


def electron_app(program):
    # Electron chooses the system keyring only on desktops it recognizes, and
    # Nooken is not one of them. Detect its runtime beside the executable,
    # or in the binary or app.asar a launcher script starts, so the bridge can
    # ask for the keyring explicitly. Other programs never get the switch.
    def runtime(path):
        resources = os.path.join(os.path.dirname(path), "resources")
        return any(os.path.isfile(os.path.join(resources, name))
                   for name in ("app.asar", "default_app.asar", "app/package.json"))

    try:
        real = os.path.realpath(program)
        with open(real, "rb") as source:
            head = source.read(65536)
    except OSError:
        return False
    if head.startswith(b"\x7fELF"):
        return runtime(real)
    if not head.startswith(b"#!"):
        return False
    for word in re.findall(rb"/[\w.+@/-]+", head):
        path = os.fsdecode(word)
        if os.path.isfile(path) and (path.endswith(".asar") or runtime(os.path.realpath(path))):
            return True
    return False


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
    return target


def command(app, target=None):
    # GIO handles key-file escaping. Tokenize before inserting metadata so
    # spaces, shell punctuation and percent signs in a name stay literal.
    _, argv = GLib.shell_parse_argv(app.get_commandline())
    binary = linux_program(argv[0]) if argv else None
    if not binary:
        return None
    replacements = {"%c": app.get_name(), "%k": app.get_filename(), "%%": "%"}
    # Unknown fields invalidate the entry. Expand file fields after parsing
    # so a document name cannot become additional arguments.
    replacements.update(("%" + code, "") for code in "fFuUdDnNvm")
    if target:
        path, uri = target
        replacements.update({"%f": path or "", "%F": path or "", "%u": uri, "%U": uri})
    args = []
    uses_target = False
    for word in argv[1:]:
        if word == "%i":
            icon = app.get_string("Icon")
            if icon:
                args.extend(["--icon", icon])
        else:
            uses_target |= any(code in ("%f", "%F", "%u", "%U") for code in field.findall(word))
            expanded = field.sub(lambda m: replacements[m[0]], word)
            if expanded or not word:
                args.append(expanded)
    if target and not uses_target:
        args.append(path or uri)
    program = resolve_env(args) if os.path.basename(binary) == "env" else binary
    if not program:
        return None
    return binary, args, program


def runs(app):
    """The program an entry starts and its fixed arguments, without a document."""
    binary, args, program = command(app)
    if program != binary:
        args = args[args.index(program)+1:]
    real = os.path.realpath(program)
    # Every snap command is a link to one program. Its name tells them apart.
    return [program if os.path.basename(real) == "snap" else real, *args]


def stamp(path):
    info = os.stat(path)
    return info.st_dev, info.st_ino, *divmod(info.st_ctime_ns, 1_000_000_000)


def entry(app):
    if not app.should_show() or app.get_boolean("Terminal") or not app.get_commandline():
        return None
    invocation = command(app)
    if not invocation:
        return None
    binary, args, program = invocation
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
    browser = "WebBrowser" in categories or "x-scheme-handler/https" in (app.get_supported_types() or [])
    return dict(id=app.get_id(), name=name[:160], icon=icon_for(app.get_icon()),
                window_ids=list(filter(None, (app.get_id().removesuffix(".desktop"), app.get_startup_wm_class()))),
                file_manager="FileManager" in categories,
                browser=browser,
                terms=" ".join(filter(None, terms))[:512],
                source=app.get_filename(), source_stamp=stamp(app.get_filename()),
                binary=binary, args=args, cwd=cwd, electron=electron_app(program), runs=runs(app))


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


def terminal_id(terminals):
    resolver = linux_program("xdg-terminal-exec")
    if resolver:
        try:
            answer = subprocess.run([resolver, "--print-id"], stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, check=True, text=True, timeout=1.5,
                                    env=dict(os.environ, XTE_CACHE_ENABLED="0"))
            chosen = answer.stdout.strip().split(":", 1)[0]
            if chosen in terminals:
                return chosen
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    # Smaller desktops may ship the preference list without the resolver.
    desktop_names = [name.lower() for name in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":") if name]
    preferences = [name + "-xdg-terminals.list" for name in desktop_names] + ["xdg-terminals.list"]
    folders = [GLib.get_user_config_dir(), *GLib.get_system_config_dirs()]
    for root in folders:
        for name in preferences:
            try:
                with open(os.path.join(root, name), encoding="utf-8") as config:
                    for line in config:
                        candidate = line.strip().removeprefix("+").split(":", 1)[0]
                        if candidate in terminals:
                            return candidate
            except (OSError, UnicodeError):
                continue
    return ""


def terminal_choice(apps, entries):
    # Match explicit defaults by program, preserving any verified desktop arguments.
    terminals = {item["id"]: item for item in entries
                 if "TerminalEmulator" in (apps[item["id"]].get_categories() or "").split(";")}
    if preferred := linux_program(os.environ.get("TERMINAL", "")):
        invoked = os.path.realpath(preferred)
        for item in terminals.values():
            if os.path.realpath(item["binary"]) == invoked:
                return item
        if os.path.basename(preferred) not in ("xdg-terminal-exec", "x-terminal-emulator"):
            return dict(binary=preferred, args=[], source=preferred, source_stamp=stamp(preferred))
    if chosen := terminal_id(terminals):
        return terminals[chosen]
    if default := Gio.AppInfo.get_default_for_uri_scheme("terminal"):
        if default.get_id() in terminals:
            return terminals[default.get_id()]
    if alternative := linux_program("x-terminal-emulator"):
        for item in terminals.values():
            if os.path.realpath(item["binary"]) == os.path.realpath(alternative):
                return item
        return dict(binary=alternative, args=[], source=alternative, source_stamp=stamp(alternative))
    return None


def open_default(value):
    target = Gio.File.new_for_commandline_arg(value)
    path = target.get_path()
    uri = target.get_uri()
    if path:
        if not (os.path.isfile(path) or os.path.isdir(path)):
            raise ValueError
        app = target.query_default_handler(None)
    else:
        scheme = target.get_uri_scheme()
        if not scheme or scheme == "file":
            raise ValueError
        app = Gio.AppInfo.get_default_for_uri_scheme(scheme)
        uri = value  # GIO can add a slash that the app does not expect.

    if not isinstance(app, Gio.DesktopAppInfo) or app.get_boolean("Terminal") or not app.get_commandline():
        raise ValueError
    invocation = command(app, (path, uri))
    if not invocation:
        raise ValueError
    binary, args, program = invocation
    chrome = path and os.path.isfile(path) and (
        os.path.realpath(program) == os.path.realpath("/usr/bin/google-chrome-stable")
    )
    if checking:
        if chrome:
            print("chrome")
        return
    if chrome and (inbox := os.environ.get("NOOKEN_WEB_LINK_SOCKET")):
        # Give the game a document request so it can use its managed Chrome
        # profile and display, including for opens initiated by hosted apps.
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
            channel.setblocking(False)
            channel.sendto(b"chrome\0" + path.encode("utf-8"), inbox)
        return
    if not path and mode == "--open" and (inbox := os.environ.get("NOOKEN_WEB_LINK_SOCKET")):
        # Only the game knows which copies of the app are open. The link can
        # hold a sign-in code, so it never goes into a log or an error.
        name = app.get_id() or os.path.basename(app.get_filename())
        request = json.dumps(dict(link=uri, id=name, runs=runs(app))).encode("utf-8")
        if len(request) > LINK_LIMIT:
            raise ValueError
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
            channel.setblocking(False)
            channel.sendto(b"link\0" + request, inbox)
        return

    runtime = os.environ.get("NOOKEN_APP_LAUNCH_DIR")
    if not runtime:
        raise ValueError
    folder = app.get_string("Path")
    if folder:
        if not os.path.isabs(folder):
            raise ValueError
        os.chdir(folder)

    if mode == "--deliver":
        # Same profile, display and bus as the app's open copy, which can then
        # take the link from this process. No copy outside the game shares them.
        if relayed_keyring and electron_app(program) and not any(arg.startswith("--password-store") for arg in args):
            # This can be the app's first copy, which must use the same keyring.
            args.insert(args.index("--") if "--" in args else len(args), "--password-store=gnome-libsecret")
        signal.alarm(0)
        os.execve(binary, [binary, *args], regular)

    # Execute the handler directly. D-Bus activation and shared browser or
    # Electron profiles can forward a document to an existing host window.
    profile = os.path.join(runtime, "default-apps")
    os.makedirs(profile, mode=0o700, exist_ok=True)
    env = os.environ.copy()
    env.setdefault("FLATPAK_USER_DIR", os.path.join(GLib.get_user_data_dir(), "flatpak"))
    for key in ("CONFIG", "DATA", "CACHE", "STATE"):
        env[f"XDG_{key}_HOME"] = os.path.join(profile, key.lower())
    env["GSETTINGS_BACKEND"] = "keyfile"
    env["CHROME_USER_DATA_DIR"] = os.path.join(profile, "chrome")
    if os.path.basename(os.path.realpath(binary)) in ("firefox", "firefox-esr"):
        firefox = os.path.join(profile, "firefox")
        os.makedirs(firefox, mode=0o700, exist_ok=True)
        args = ["--no-remote", "--profile", firefox, *args]
    signal.alarm(0)
    os.execve(binary, [binary, *args], env)


if opening or checking:
    try:
        open_default(sys.argv[2])
    except (OSError, GLib.Error, ValueError, KeyError):
        sys.exit("No compatible Linux default app could open this item inside Nooken.")
    sys.exit(0)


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
terminal = terminal_choice(desktop_apps, entries)
terminal_entries = [item for item in entries
                    if "TerminalEmulator" in (desktop_apps[item["id"]].get_categories() or "").split(";")]
for item in terminal_entries:
    info = desktop_apps[item["id"]]
    for key in ("X-TerminalArgExec", "TerminalArgExec", "X-ExecArg"):
        if info.has_key(key):
            item["execute"] = info.get_string(key)
            break
default_browser = ""
for scheme in ("https", "http"):
    default = Gio.AppInfo.get_default_for_uri_scheme(scheme)
    for item in entries:
        if default and item["id"] == default.get_id():
            item["browser"] = True
            default_browser = item["id"]
            break
    if default_browser:
        break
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
default = Gio.AppInfo.get_default_for_type("inode/directory", False)
if default:
    default_id = "nautilus" if manager and default.get_id() == "org.gnome.Nautilus.desktop" else default.get_id()
    manager = next((item for item in entries if item["id"] == default_id), manager)
if not manager:
    manager = min((item for item in entries if item["file_manager"]),
                  key=lambda item: item["id"], default=None)
for item in entries:
    item["file_manager"] = item is manager
# A player may choose a portable program without a .desktop launcher.
# Store a single private symlink, never shell source or argument strings.
folder = os.path.join(profile_data, "nooken", "shortcuts")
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
                                        source=link.path, cwd=None, electron=electron_app(path),
                                        icon=icon_for(Gio.ThemedIcon.new(base))))
                except (OSError, GLib.Error, ValueError):
                    continue
except OSError:
    pass
entries.sort(key=lambda item: (item["name"].casefold(), item["id"]))
print(json.dumps(dict(apps=entries, icons=shortcut_icons(desktop_apps),
                      default_browser=default_browser, terminal=terminal,
                      terminals=terminal_entries)))
