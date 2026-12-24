#!/usr/bin/env python3
"""Keep the dedicated seat usable while its game surface or a monitor is asleep."""

import json
import os
from pathlib import Path
import re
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


def pause_for_workspace(folder):
    # Stop submitting to the main swapchain before Sway hides its surface.
    ticket = str(time.time_ns())
    ready = folder / ("paint-paused-" + ticket)
    send(folder, action="pause-view", ticket=ticket)
    deadline = time.monotonic() + .45
    while not ready.exists() and time.monotonic() < deadline:
        time.sleep(.02)
    ready.unlink(missing_ok=True)


def resume_workspace(sway, game, outputs):
    current = next((output for output in outputs if output["name"] == game["output"]), None)
    if current and current.get("current_workspace") != game["workspace"]:
        sway.command(f'[con_id={game["id"]}] focus')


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
    if command in ("apps-focused", "workspace-number"):
        target = next((output for output in outputs if output.get("focused")), None)
    elif command == "move":
        if not focused or argument not in ("left", "right", "up", "down"):
            return
        target = adjacent(outputs, focused["output"], argument)
    else:
        target = next((output for output in outputs if output["name"] == argument), None)
    if not target:
        return
    name = target["name"]
    if command == "apps-focused":
        panel = read(folder / "outputs.json").get("panels", {}).get(name, {})
        if panel.get("visible"):
            send(folder, action="dock", output=name, key="open-apps")
        else:
            sway.command(f"exec /usr/bin/fuzzel --output={name}")
        return
    if command == "workspace-number":
        if argument in ("11", "12", "13", "14"):
            if game and game["output"] == name and game["workspace"] == target.get("current_workspace") != argument:
                pause_for_workspace(folder)
            sway.command(f"workspace number {argument}")
        return
    if command == "play" and game:
        resume_workspace(sway, game, outputs)
    if command == "play" or (focused and game and focused["id"] == game["id"]):
        send(folder, action="play" if command == "play" else "app", output=name)
    elif focused and not (focused.get("name") or "").startswith(CAMERA_TITLE):
        title = (focused.get("name") or "").removesuffix(" (DEBUG)")
        if game and game["output"] == name and title.startswith(APP_TITLE):
            resume_workspace(sway, game, outputs)
            send(folder, action="return", window=title)
        elif game and game["output"] == name and game["workspace"] == target.get("current_workspace"):
            workspace = f"Apps-{name}"
            pause_for_workspace(folder)
            sway.command(f"workspace {workspace}; move workspace to output {name}; "
                         f'[con_id={focused["id"]}] move container to workspace {workspace}, focus')
        else:
            move_window(sway, focused, target)


def panel_action(sway, folder, output, command, argument):
    if command in ("play", "move-here"):
        action(sway, folder, command, output)
    elif command == "dock":
        send(folder, action="dock", output=output, key=argument)
    elif command == "focus":
        views = windows(sway.call(TREE))
        if any(view["output"] == output and view["id"] == argument for view in views):
            sway.command(f"[con_id={argument}] focus")
    elif command == "workspace":
        tree = sway.call(TREE)
        screen = next((node for node in tree["nodes"] if node["name"] == output), None)
        if screen and any(node["name"] == argument and node["type"] == "workspace" for node in screen["nodes"]):
            sway.command(f"workspace --no-auto-back-and-forth {json.dumps(argument, ensure_ascii=False)}")


def panels(outputs, tree, views, game):
    nodes = {node["name"]: node for node in tree["nodes"]}
    result = {}
    for output in outputs:
        name, current = output["name"], output.get("current_workspace")
        game_here = game is not None and game["output"] == name
        workspace_nodes = nodes.get(name, {}).get("nodes", [])
        result[name] = {
            "game_here": game_here,
            "visible": not game_here or game["workspace"] != current,
            "rect": output["rect"],
            "scale": output.get("scale", 1),
            "workspaces": [{"name": node["name"], "active": node["name"] == current}
                           for node in workspace_nodes if node["type"] == "workspace"],
            "windows": [{"id": view["id"], "name": window_label(view),
                         "active": view.get("focused", False)} for view in views if view["output"] == name
                        and view is not game and not (view.get("name") or "").startswith(CAMERA_TITLE)],
        }
    return result


def window_label(view):
    title = view.get("name") or view["app_id"]
    if title.startswith(APP_TITLE):
        return title[len(APP_TITLE):].partition(" · ")[2]
    return title


def assign_companions(sway, output):
    # Map companion surfaces on the right output before Vulkan submits their first frame.
    name = output.replace(".", r"\.")
    camera = json.dumps(f"^{CAMERA_TITLE}{name}( |$)", ensure_ascii=False)
    app = json.dumps(f"^{APP_TITLE}{name} · ", ensure_ascii=False)
    return sway.command(f'for_window [app_id="GameOS" title={camera}] move container to output {output}; '
                        f'for_window [app_id="GameOS" title={app}] move container to output {output}')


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
    for frame in folder.glob("dock-*.frame"):
        frame.unlink(missing_ok=True)
    panel_host = subprocess.Popen([sys.executable, "-I", str(Path(__file__).resolve()), "panels", ""])
    backdrop = None
    last_backgrounds = last_state = None
    last_display = None
    assigned = set()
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
                tree = sway.call(TREE)
                views = windows(tree)
            except (OSError, ValueError):
                if not sway.socket.exists():
                    break
                time.sleep(.4)
                continue
            game = game_window(views)
            live = {output["name"]: output for output in outputs}
            for name in live.keys() - assigned:
                if assign_companions(sway, name):
                    assigned.add(name)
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
            # Skip the camera's draw while a fullscreen app covers its output.
            covered = sorted({view["output"] for view in views if view.get("fullscreen_mode")
                              and view["workspace"] == visible.get(view["output"])})
            snapshot = {
                "game": current, "outputs": [{"name": name, "rect": live[name]["rect"]} for name in sorted(live)],
                "backgrounds": modes, "covered": covered,
                "panels": panels(outputs, tree, views, game),
                "game_visible": bool(game and game["workspace"] == visible.get(game["output"])),
                "apps": {(view["name"] or "").removesuffix(" (DEBUG)"): view["output"] for view in views
                         if (view.get("name") or "").startswith(APP_TITLE)},
            }
            if snapshot != last_state:
                write(state, snapshot)
                last_state = snapshot
            time.sleep(.4)
    finally:
        stop(panel_host)
        stop(backdrop)
        state.unlink(missing_ok=True)


if __name__ == "__main__":
    sway = Sway()
    folder = state_folder(sway)
    command, argument = sys.argv[1:]
    if command == "watch":
        manage(sway, folder, argument)
    elif command == "panels":
        sys.path.insert(0, str(Path(__file__).parent))
        from panel_host import run

        run(sway, folder, panel_action, send, read, write)
    else:
        action(sway, folder, command, argument)
