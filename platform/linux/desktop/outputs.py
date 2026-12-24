#!/usr/bin/env python3
"""Keep the dedicated seat usable while its game surface or a monitor is asleep."""

import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time


HEADER = struct.Struct("<6sII")
MAGIC = b"i3-ipc"
COMMAND, OUTPUTS, TREE = 0, 3, 4
CONNECTOR = re.compile(r"[A-Za-z0-9_.-]{1,80}\Z")
CAMERA_TITLE = "Puffin Bay camera · "
APP_TITLE = "Puffin Bay app · "
DEFAULT_BACKGROUND = {"mode": "wallpaper", "color": "#000000"}


class Sway:
    def __init__(self):
        self.socket = Path(os.environ["SWAYSOCK"])

    def call(self, kind, message=""):
        payload = message.encode()
        with socket.socket(socket.AF_UNIX) as channel:
            channel.settimeout(2)
            channel.connect(str(self.socket))
            channel.sendall(HEADER.pack(MAGIC, len(payload), kind) + payload)
            with channel.makefile("rb") as stream:
                header = stream.read(HEADER.size)
                if len(header) != HEADER.size:
                    raise OSError("Incomplete Sway reply")
                magic, size, reply = HEADER.unpack(header)
                if magic != MAGIC or reply != kind or size > 8 * 1024 * 1024:
                    raise OSError("Invalid Sway reply")
                return json.loads(stream.read(size))

    def command(self, command):
        return all(result["success"] for result in self.call(COMMAND, command))

    def outputs(self):
        return [
            output for output in self.call(OUTPUTS)
            if output["active"] and output.get("power", output.get("dpms", True))
            and CONNECTOR.fullmatch(output["name"]) and output["name"] != "__i3"
        ]


def state_folder(sway):
    path = Path(os.environ["XDG_RUNTIME_DIR"]) / ("puffin-bay-" + sway.socket.stem)
    path.mkdir(mode=0o700, exist_ok=True)
    return path


def read(path):
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


def write(path, value):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        staged = Path(temporary.name)
        try:
            temporary.write(json.dumps(value, ensure_ascii=False).encode())
            temporary.flush()
            staged.replace(path)
        finally:
            staged.unlink(missing_ok=True)


def windows(tree):
    def visit(node, output="", workspace=""):
        if node["type"] == "output":
            output = node["name"]
        if node["type"] == "workspace":
            workspace = node["name"]
        if node.get("pid") and node.get("app_id"):
            yield node | {"output": output, "workspace": workspace}
        for child in node.get("nodes", []) + node.get("floating_nodes", []):
            yield from visit(child, output, workspace)

    return list(visit(tree))


def game_window(views):
    return next((view for view in views if view["app_id"] == "GameOS"
                 and not (view.get("name") or "").startswith((CAMERA_TITLE, APP_TITLE))), None)


def move_window(sway, view, output):
    target = output["name"]
    if view["output"] == target:
        return sway.command(f'[con_id={view["id"]}] focus')
    return sway.command(f'[con_id={view["id"]}] move container to output {target}, focus')


def send(folder, **message):
    write(folder / f"command-{time.time_ns()}-{os.getpid()}.json", message)


def adjacent(outputs, current, direction):
    origin = next((output for output in outputs if output["name"] == current), None)
    if origin is None:
        return outputs[0] if outputs else None

    def center(output):
        rect = output["rect"]
        return [rect["x"] + rect["width"] / 2, rect["y"] + rect["height"] / 2]

    axis = 0 if direction in ("left", "right") else 1
    sign = -1 if direction in ("left", "up") else 1
    start = center(origin)
    choices = []
    for output in outputs:
        point = center(output)
        along = (point[axis] - start[axis]) * sign
        if along > 0:
            across = abs(point[1 - axis] - start[1 - axis])
            choices.append((along + across, output["name"], output))
    return min(choices)[2] if choices else None


def action(sway, folder, command, argument):
    outputs = sway.outputs()
    views = windows(sway.call(TREE))
    game = game_window(views)
    focused = next((view for view in views if view.get("focused")), None)
    if command == "move":
        if not focused or argument not in ("left", "right", "up", "down"):
            return
        target = adjacent(outputs, focused["output"], argument)
    else:
        target = next((output for output in outputs if output["name"] == argument), None)
    if not target:
        return
    name = target["name"]
    if command == "apps":
        sway.command(f"focus output {name}; exec /usr/bin/fuzzel --output={name}")
        return
    if command == "play" or (focused and game and focused["id"] == game["id"]):
        send(folder, action="play" if command == "play" else "app", output=name)
    elif focused and not (focused.get("name") or "").startswith(CAMERA_TITLE):
        title = (focused.get("name") or "").removesuffix(" (DEBUG)")
        if game and game["output"] == name and title.startswith(APP_TITLE):
            send(folder, action="return", window=title)
        elif game and game["output"] == name and game["workspace"] == target.get("current_workspace"):
            workspace = f"Apps-{name}"
            sway.command(f"workspace {workspace}; move workspace to output {name}; "
                         f'[con_id={focused["id"]}] move container to workspace {workspace}, focus')
        else:
            move_window(sway, focused, target)


def bar_config(output, play_here):
    def run(command):
        return shlex.join([sys.executable, str(Path(__file__).resolve()), command, output])

    return {
        "output": output, "layer": "overlay", "position": "top", "height": 34,
        "modules-left": ["custom/apps", "sway/workspaces"],
        "modules-center": ["wlr/taskbar"],
        "modules-right": ["custom/move", "custom/play"] if play_here else ["custom/move", "custom/resume"],
        "sway/workspaces": {"all-outputs": False, "sort-by-number": True},
        "wlr/taskbar": {
            "all-outputs": False, "format": "{icon} {title}", "icon-size": 18, "max-length": 26,
            "tooltip-format": "{title}", "on-click": "activate", "on-click-middle": "close",
        },
        "custom/apps": {"format": " Apps ", "tooltip-format": f"Launch an app on {output}", "on-click": run("apps")},
        "custom/move": {"format": " Move here ", "tooltip-format": "Move the focused window to this display",
                        "on-click": run("move-here")},
        "custom/play": {"format": " Play here ", "tooltip-format": "Play on this display", "on-click": run("play")},
        "custom/resume": {"format": " Resume game ", "tooltip-format": "Return to the island", "on-click": run("play")},
    }


def stop(process):
    if process and process.poll() is None:
        process.terminate()
        try:
            process.wait(1)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def backgrounds(preferences, outputs):
    default = preferences.get("default_background", DEFAULT_BACKGROUND)
    if not isinstance(default, dict):
        default = DEFAULT_BACKGROUND
    saved = preferences.get("backgrounds", {})
    if not isinstance(saved, dict):
        saved = {}
    result = {}
    for output in outputs:
        name = output["name"]
        value = saved.get(name, default)
        if not isinstance(value, dict):
            value = default
        color = value.get("color", "#000000")
        mode = value.get("mode", "wallpaper")
        result[name] = {
            "mode": mode if mode in ("wallpaper", "camera", "solid") else "wallpaper",
            "color": color if isinstance(color, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", color) else "#000000",
        }
    return result


def manage(sway, folder, wallpaper):
    config = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "puffin-bay/displays.json"
    state = folder / "outputs.json"
    for command in folder.glob("command-*.json"):
        command.unlink(missing_ok=True)
    config_bar = folder / "waybar.json"
    style = Path(__file__).with_name("outputs.css")
    bar = backdrop = None
    last_bar = last_backgrounds = last_state = None
    last_display = None
    stopping = False

    def exit_soon(*_):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, exit_soon)
    signal.signal(signal.SIGINT, exit_soon)
    try:
        while not stopping:
            try:
                outputs = sway.outputs()
                views = windows(sway.call(TREE))
            except (OSError, ValueError):
                if not sway.socket.exists():
                    break
                time.sleep(.4)
                continue
            game = game_window(views)
            live = {output["name"]: output for output in outputs}
            current = game["output"] if game else None
            if game and live and (current not in live or (last_display and last_display not in live)):
                # Sway may have already rehomed the workspace after unplug. It can still
                # be hidden under the current workspace on the surviving display.
                target = live.get(current) or next(iter(live.values()))
                if move_window(sway, game, target):
                    current = target["name"]
            if current is not None:
                last_display = current

            preferences = read(config)
            modes = backgrounds(preferences, outputs)
            if modes != last_backgrounds and shutil.which("swaybg"):
                argv = ["swaybg"]
                for name, entry in modes.items():
                    argv += ["-o", name]
                    if entry["mode"] == "wallpaper":
                        argv += ["-m", "fill", "-i", wallpaper]
                    else:
                        argv += ["-m", "solid_color", "-c", entry["color"]]
                replacement = subprocess.Popen(argv) if modes else None
                stop(backdrop)
                backdrop = replacement
                last_backgrounds = modes

            visible = {output["name"]: output.get("current_workspace") for output in outputs}
            bars = sorted((name, name != current) for name in live
                          if name != current or (game and game["workspace"] != visible[name]))
            if bars != last_bar and shutil.which("waybar"):
                stop(bar)
                bar = None
                if bars:
                    write(config_bar, [bar_config(name, play_here) for name, play_here in bars])
                    bar = subprocess.Popen(["waybar", "-l", "warning", "-c", str(config_bar), "-s", str(style)])
                last_bar = bars

            # Skip the camera's draw while a fullscreen app covers its output.
            covered = sorted({view["output"] for view in views if view.get("fullscreen_mode")
                              and view["workspace"] == visible.get(view["output"])})
            snapshot = {
                "game": current, "outputs": [{"name": name, "rect": live[name]["rect"]} for name in sorted(live)],
                "backgrounds": modes, "covered": covered,
                "apps": {(view["name"] or "").removesuffix(" (DEBUG)"): view["output"] for view in views
                         if (view.get("name") or "").startswith(APP_TITLE)},
            }
            if snapshot != last_state:
                write(state, snapshot)
                last_state = snapshot
            time.sleep(.4)
    finally:
        stop(bar)
        stop(backdrop)
        state.unlink(missing_ok=True)


if __name__ == "__main__":
    sway = Sway()
    folder = state_folder(sway)
    command, argument = sys.argv[1:]
    if command == "watch":
        manage(sway, folder, argument)
    else:
        action(sway, folder, command, argument)
