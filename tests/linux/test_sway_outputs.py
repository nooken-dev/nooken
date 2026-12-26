#!/usr/bin/python3 -I
"""Exercise nooken-outputs on two private headless Sway outputs.

Run /usr/bin/python3 -I tests/linux/test_sway_outputs.py /path/to/nooken-outputs.
Requires Sway with the pixman renderer, swaymsg, swaybg and GTK 3 introspection.
The test launches all clients on its own socket and creates a disposable HOME.
"""

import argparse
from contextlib import ExitStack
import json
import os
from pathlib import Path
import signal
import stat
import subprocess
import sys
import tempfile
import time


LEFT = "HEADLESS-1"
RIGHT = "HEADLESS-2"
PROJECT = Path(__file__).resolve().parents[2]
WALLPAPER = PROJECT / "game/assets/art/samples/Pier.bin"


def companion_rules():
    """Exercise the installed placement rules without starting the desktop or binding host keys."""
    config = (PROJECT / "platform/linux/desktop/display.conf").read_text(encoding="utf-8")
    rules = [line for line in config.splitlines()
             if line.startswith(("for_window ", "no_focus ")) and "workspace" in line and "title=" in line]
    assert any(line.startswith("no_focus ") for line in rules)
    return "\n".join(rules) + "\n"


def client(application, title):
    """Create a real Wayland surface with an explicit app_id on this test seat only."""
    import gi
    from gi.repository import GLib

    GLib.set_prgname(application)
    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, Gtk

    if Gdk.Display.get_default().get_name() != os.environ["WAYLAND_DISPLAY"]:
        raise RuntimeError("The fixture did not connect to the private Wayland display")
    window = Gtk.Window(title=title)
    window.set_default_size(320, 220)
    window.connect("destroy", Gtk.main_quit)
    window.show_all()
    Gtk.main()


def background():
    """Record the exact command before replacing this wrapper with the real swaybg."""
    root = Path(os.environ["XDG_RUNTIME_DIR"])
    stalled = (root / "stall").exists()
    if stalled:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    with (root / "wallpapers").open("a") as log:
        print(json.dumps([os.getpid(), *sys.argv[1:]]), file=log)
    if stalled:
        signal.pause()
    else:
        os.execv("/usr/bin/swaybg", ["swaybg", *sys.argv[1:]])


def wait_for(description, check, timeout=6):
    """Wait for an observable state change without assuming a polling phase."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if result := check():
            return result
        time.sleep(0.025)
    raise AssertionError(f"Timed out waiting for {description}")


def stop(process):
    """Keep a failed assertion from leaving a compositor, watcher or client running."""
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=4)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=2)


def placement(node, process, output=None, *, sticky=None):
    """Resolve a fixture process through both Sway tree branches."""
    if node["type"] == "output":
        output = node["name"]
    if node.get("pid") == process.pid:
        if sticky is not None:
            assert node["sticky"] == sticky, (node["app_id"], node["name"], node["sticky"])
        return output
    for child in node.get("nodes", []) + node.get("floating_nodes", []):
        if name := placement(child, process, output, sticky=sticky):
            return name
    return None


class Session:
    """No host Wayland socket, bus, credentials or preferences enter this session."""

    def __init__(self, root, binary, cleanup):
        self.root = root
        self.binary = binary
        self.cleanup = cleanup
        self.log = cleanup.enter_context((root / "session.log").open("wb"))
        self.environment = {
            "PATH": f"{root}:/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": str(root),
            "XDG_RUNTIME_DIR": str(root), "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_SESSION_TYPE": "wayland", "WLR_BACKENDS": "headless",
            "WLR_HEADLESS_OUTPUTS": "2", "WLR_LIBINPUT_NO_DEVICES": "1",
            "WLR_RENDERER": "pixman", "GDK_BACKEND": "wayland",
            "NO_AT_BRIDGE": "1", "GSETTINGS_BACKEND": "memory",
        }
        wrapper = root / "swaybg"
        wrapper.write_text(Path(__file__).read_text(encoding="utf-8"), encoding="utf-8")
        wrapper.chmod(0o700)
        config = root / "sway.conf"
        config.write_text(
            "xwayland disable\nswaybg_command -\nfocus_follows_mouse no\n"
            "output HEADLESS-1 pos 0 0\noutput HEADLESS-2 pos 1280 0\n"
            + companion_rules()
        )
        self.sway = self.launch("/usr/bin/sway", "-c", config)
        socket = wait_for("private Sway socket", lambda: next(root.glob("sway-ipc.*.sock"), None))
        display = wait_for("private Wayland socket", lambda: next((path for path in root.glob("wayland-*") if path.is_socket()), None))
        self.environment.update(SWAYSOCK=str(socket), WAYLAND_DISPLAY=display.name)
        self.folder = root / f"puffin-bay-{socket.stem}"
        self.state = self.folder / "outputs.json"
        self.preferences = root / "config/puffin-bay/displays.json"
        self.preferences.parent.mkdir(parents=True)
        self.outputs = [entry["name"] for entry in self.query("get_outputs")]
        assert len(self.outputs) == 2 and set(self.outputs) == {LEFT, RIGHT}

    def launch(self, *arguments, **overrides):
        process = subprocess.Popen(arguments, env=self.environment | overrides, stdout=self.log, stderr=subprocess.STDOUT)
        self.cleanup.callback(stop, process)
        return process

    def message(self, *arguments):
        return json.loads(subprocess.check_output(
            ["/usr/bin/swaymsg", "-s", self.environment["SWAYSOCK"], "-r", *arguments],
            env=self.environment, timeout=4, stderr=self.log,
        ))

    def query(self, kind):
        return self.message("-t", kind)

    def command(self, action):
        result = self.message(action)
        assert result and all(reply["success"] for reply in result), (action, result)

    def surface(self, application, title):
        process = self.launch(sys.executable, "-I", __file__, "--client", application, title)
        wait_for(f"mapping {title}", lambda: placement(self.query("get_tree"), process))
        return process

    def hotkey(self, command, argument=""):
        subprocess.run([self.binary, command, argument], check=True, env=self.environment, timeout=5)

    def pending(self):
        paths = sorted(self.folder.glob("command-*.json"))
        assert all(stat.S_IMODE(path.stat().st_mode) == 0o600 for path in paths)
        return [json.loads(path.read_text()) for path in paths]

    def watch(self, dedicated=True):
        process = self.launch(self.binary, "watch", WALLPAPER, NOOKEN_DEDICATED_DESKTOP=str(int(dedicated)))
        wait_for("first topology snapshot", self.state.is_file)
        assert stat.S_IMODE(self.folder.stat().st_mode) == 0o700
        assert stat.S_IMODE(self.state.stat().st_mode) == 0o600
        return process

    def snapshot(self, **expected):
        def read():
            data = json.loads(self.state.read_text())
            return data if all(data[key] == value for key, value in expected.items()) else None

        return wait_for(f"topology {expected}", read)

    def wallpaper(self, count):
        def read():
            log = self.root / "wallpapers"
            records = log.read_text().splitlines() if log.exists() else []
            return json.loads(records[-1]) if len(records) >= count else None

        return wait_for("wallpaper replacement", read)

    def finish(self, watcher, request):
        watcher.send_signal(request)
        assert watcher.wait(timeout=5) == 0
        assert not self.state.exists()
        for record in (self.root / "wallpapers").read_text().splitlines():
            process = json.loads(record)[0]
            assert not Path(f"/proc/{process}").exists(), f"Wallpaper {process} was not reaped"


def exercise(session):
    """Exercise role detection, app transfer, monitor recovery and backdrop lifetime."""
    session.hotkey("apps-focused")
    assert not session.pending()
    stale = session.folder / "command-1-1.json"
    stale.write_text("{}")
    watcher = session.watch()
    assert not stale.exists()
    initial = session.snapshot(game=None, game_rect={}, game_visible=False, covered=[])
    assert [entry["name"] for entry in initial["outputs"]] == [LEFT, RIGHT]
    assert all(entry["visible"] and not entry["game_here"] for entry in initial["panels"].values())
    first = session.wallpaper(1)
    fill = ["-m", "fill", "-i", str(WALLPAPER)]
    assert first[1:] == [part for name in session.outputs for part in ["-o", name, *fill]]
    timestamp = session.state.stat().st_mtime_ns
    external = session.surface("External", "A pre-existing outer app")
    wait_for("scratchpad parking", lambda: placement(session.query("get_tree"), external) == "__i3")
    assert session.state.stat().st_mtime_ns == timestamp, "An unchanged topology should not be republished"
    for name, origin, target in [("Nooken", RIGHT, LEFT), ("Puffin Bay", LEFT, RIGHT), ("Landside", RIGHT, LEFT)]:
        session.command(f"focus output {origin}")
        panel = session.surface("GameOS", f"{name} workspace · {target}")
        wait_for(f"{name} companion on {target}", lambda: placement(session.query("get_tree"), panel) == target)
        assert placement(session.query("get_tree"), panel, sticky=True) == target
        session.hotkey("close-app")
        assert not session.pending()
        print(f"PASS {name} companion mapped to {target} with {origin} focused")
    session.command(f"focus output {LEFT}")
    game = session.surface("GameOS", "Nooken test game")
    current = session.snapshot(game=LEFT, game_visible=True)
    assert current["panels"][LEFT]["game_here"] and not current["panels"][LEFT]["visible"]
    assert current["game_rect"]["width"] > 0
    session.command(f"focus output {RIGHT}")
    for command, argument in [
        ("apps-focused", ""), ("workspace-number", "11"), ("move-workspace", "14"),
        ("close-app", ""), ("move", "right"), ("move", "left"), ("move", "up"),
        ("move", "down"), ("move", "diagonal"), ("workspace-number", "15"), ("play", "missing"),
    ]:
        session.hotkey(command, argument)
    assert session.pending() == [
        {"action": "dock", "output": RIGHT, "key": "open-apps"},
        {"action": "workspace", "output": RIGHT, "index": 1, "move": False},
        {"action": "workspace", "output": RIGHT, "index": 4, "move": True},
        {"action": "close-app", "output": RIGHT},
        {"action": "app", "targets": {LEFT: RIGHT}},
        {"action": "app", "targets": {RIGHT: LEFT}},
        {"action": "app", "targets": {}},
        {"action": "app", "targets": {}},
    ]
    session.command(f"focus output {LEFT}")
    session.command("workspace number 7")
    session.snapshot(game_visible=False)
    session.hotkey("play", RIGHT)
    assert session.pending()[-1] == {"action": "play", "output": RIGHT}
    session.snapshot(game_visible=True)
    print("PASS dedicated parking, title matching, companion placement and ordered hotkeys")

    session.preferences.write_text(json.dumps({"backgrounds": {RIGHT: {"mode": "solid", "color": "#abC123"}}}))
    next_wallpaper = session.wallpaper(2)
    modes = {LEFT: fill, RIGHT: ["-m", "solid_color", "-c", "#abC123"]}
    assert next_wallpaper[1:] == [part for name in session.outputs for part in ["-o", name, *modes[name]]]
    wait_for("retired background", lambda: not Path(f"/proc/{first[0]}").exists())
    session.snapshot(backgrounds={LEFT: {"mode": "camera", "color": "#000000"}, RIGHT: {"mode": "solid", "color": "#abC123"}})
    for lost, survivor, disable, enable in [
        (LEFT, RIGHT, "power off", "power on"), (RIGHT, LEFT, "disable", "enable"),
    ]:
        session.command(f"output {lost} {disable}")
        data = session.snapshot(game=survivor, game_visible=True)
        assert [entry["name"] for entry in data["outputs"]] == [survivor]
        wait_for("game recovery", lambda: placement(session.query("get_tree"), game) == survivor)
        session.command(f"output {lost} {enable}")
        wait_for("display restored", lambda: len(session.snapshot(game=survivor)["outputs"]) == 2)
    session.finish(watcher, signal.SIGINT)
    print("PASS background replacement, sleep, unplug, workspace recovery and interrupt cleanup")

    (session.root / "stall").touch()
    watcher = session.watch(dedicated=False)
    assert not session.pending()
    session.command(f"focus output {LEFT}")
    # A different application can display a matching title without being a companion.
    cover = session.surface("GameOS-Notes", f"Nooken workspace · {RIGHT}")
    assert placement(session.query("get_tree"), cover, sticky=False) == LEFT, "A different application was moved"
    session.command(f"[pid={cover.pid}] fullscreen enable")
    session.snapshot(game=LEFT, game_visible=False, covered=[LEFT])
    session.command(f"[pid={cover.pid}] fullscreen disable")
    session.snapshot(game=LEFT, game_visible=True, covered=[])
    session.finish(watcher, signal.SIGTERM)
    print("PASS fullscreen coverage and forced cleanup of an unresponsive wallpaper")

    (session.root / "stall").unlink()
    watcher = session.watch()
    session.sway.terminate()
    session.sway.wait(timeout=4)
    assert watcher.wait(timeout=5) == 0
    assert not session.state.exists()
    print("PASS compositor shutdown")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="nooken-outputs-", dir="/tmp") as scratch:
        root = Path(scratch)
        try:
            with ExitStack() as cleanup:
                exercise(Session(root, options.binary.resolve(strict=True), cleanup))
        except Exception:
            if (root / "session.log").exists():
                print((root / "session.log").read_text(errors="replace")[-2400:], file=sys.stderr)
            raise


if __name__ == "__main__":
    if Path(sys.argv[0]).name == "swaybg":
        background()
    elif sys.argv[1:2] == ["--client"]:
        client(*sys.argv[2:])
    else:
        main()
