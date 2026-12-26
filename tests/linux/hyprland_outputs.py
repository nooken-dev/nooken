"""Show a disposable two-output Sway session on two physical Hyprland displays.

Only the private Sway process connects to the parent display. Hyprland receives
window requests for that child. Layout and power commands stay on private IPC.
"""

from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
from threading import Event


NAMES = ("WL-1", "WL-2")


def query(resource):
    return json.loads(subprocess.check_output(["hyprctl", "-j", resource], timeout=5))


@dataclass(frozen=True)
class Monitor:
    """The presentation geometry and the existing workspace we may place our test window on."""

    number: int
    position: tuple[int, int]
    size: tuple[int, int]
    refresh: float
    workspace: int


def topology():
    monitors = query("monitors")
    if len(monitors) != 2 or any(m["scale"] != 1 or m["transform"] != 0 or m.get("disabled") for m in monitors):
        raise ValueError("Use two active, unrotated Hyprland monitors at scale 1 for this test")
    monitors.sort(key=lambda m: (m["x"], m["y"]))
    result = tuple(Monitor(m["id"], (m["x"], m["y"]), (m["width"], m["height"]),
                           m["refreshRate"], m["activeWorkspace"]["id"]) for m in monitors)
    if any(type(m.workspace) is not int or m.workspace < 1 for m in result) or result[0].workspace == result[1].workspace:
        raise ValueError("The two test monitors need distinct numbered workspaces")
    return result


def target_window(child, window, monitor):
    """Recheck PID inside the dispatch so a vanished parent can never target the active app."""
    address = window["address"]
    if child.poll() is not None or window["pid"] != child.pid or not re.fullmatch(r"0x[0-9a-fA-F]+", address):
        raise RuntimeError("Cannot identify the nested compositor window")
    if window["monitor"] != monitor.number:
        request = f"move({{window=w, workspace={monitor.workspace}, follow=false}})"
    elif not window["fullscreen"]:
        request = 'fullscreen({window=w, mode="fullscreen", action="set"})'
    else:
        return tuple(window["size"]) == monitor.size and tuple(window["at"]) == monitor.position
    command = (
        f'local w = hl.get_window("address:{address}")\n'
        f'if w and w.pid == {child.pid} then hl.dispatch(hl.dsp.window.{request}) end'
    )
    result = subprocess.check_output(["hyprctl", "eval", command], text=True, timeout=5)
    if result.strip() != "ok":
        raise RuntimeError("Hyprland refused to place the private compositor window")
    return False


@dataclass(frozen=True)
class Host:
    """Snapshot taken before starting the nested Wayland backend."""

    display: Path
    monitors: tuple[Monitor, Monitor]

    @classmethod
    def current(cls):
        display = Path(os.environ.get("XDG_RUNTIME_DIR", "")) / os.environ.get("WAYLAND_DISPLAY", "")
        if not display.is_absolute() or not display.is_socket():
            raise ValueError("No parent Wayland socket")
        monitors = topology()
        workspaces = {m.workspace for m in monitors}
        if any(w["mapped"] and w["workspace"]["id"] in workspaces for w in query("clients")):
            raise ValueError("Choose two empty Hyprland workspaces to avoid retiling other apps")
        return cls(display, monitors)

    def layout(self):
        first, second = self.monitors
        return {NAMES[0]: (*first.size, 0), NAMES[1]: (*second.size, first.size[0])}

    def aligned(self, child):
        """Reattached Wayland outputs get new windows, often tiled on the same monitor."""
        windows = {}
        for window in query("clients"):
            if window["pid"] != child.pid or not window["mapped"]:
                continue
            match = re.search(r"\bWL-[0-9]+\b", window["title"])
            if match:
                name = match.group()
                if name not in NAMES or name in windows:
                    raise RuntimeError("Unexpected nested Wayland outputs")
                windows[name] = window
        if len(windows) != 2:
            return False
        ready = True
        for name, monitor in zip(NAMES, self.monitors, strict=True):
            if not target_window(child, windows[name], monitor):
                ready = False
        return ready

    @contextmanager
    def present(self, child, wait_for):
        """Wait for fullscreen before boot and keep both parent windows placed across reconnects."""
        wait_for(child, lambda: self.aligned(child), "the two fullscreen Hyprland windows")
        finished = Event()

        def maintain():
            while not finished.wait(0.08):
                self.aligned(child)

        with ThreadPoolExecutor(max_workers=1) as worker:
            task = worker.submit(maintain)
            try:
                yield
            finally:
                finished.set()
                task.result()
        wait_for(child, lambda: self.aligned(child), "the recovered Hyprland windows")
