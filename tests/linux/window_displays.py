#!/usr/bin/env python3
"""Exercise dedicated displays on a private Sway seat, including a real nested client.

This never adopts the caller's Sway socket or sends a command to physical
outputs. All desktop services use a fresh runtime directory and home.
"""

import argparse
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
import json
import math
import os
from pathlib import Path
import platform
import re
import signal
import subprocess
import tempfile
from threading import Event
import time

import hyprland_outputs
from window_management import backend, digest, encode_video, environment, install_viewers, run_game, timing


def output_size(value):
    """Parse the same pixel dimensions used by the native UI capture runner."""
    match = re.fullmatch(r"([1-9][0-9]{2,3})x([1-9][0-9]{2,3})", value)
    if not match:
        raise argparse.ArgumentTypeError("Use WIDTHxHEIGHT in pixels, for example 1920x1080")
    return int(match[1]), int(match[2])


def output_pair(first, second):
    """Start the two private displays side by side at their requested pixel sizes."""
    return {"HEADLESS-1": (*first, 0), "HEADLESS-2": (*second, first[0])}


def output_span(layout):
    """Bounding size of the two top-aligned, side-by-side displays."""
    return sum(width for width, _, _ in layout.values()), max(height for _, height, _ in layout.values())


OUTPUTS = output_pair((1440, 900), (1280, 800))
SCRIPT = "res://qa/displays_test.gd"


@contextmanager
def service(command, env, log):
    """Reap a private process group even when a Godot test stops early."""
    with log.open("w") as stream, subprocess.Popen(
        command, env=env, stdout=stream, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True,
    ) as child:
        try:
            yield child
            if child.poll() is not None:
                raise RuntimeError(f"{command[0]} stopped unexpectedly. See {log}")
        finally:
            if child.poll() is None:
                os.killpg(child.pid, signal.SIGTERM)
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(child.pid, signal.SIGKILL)
                    child.wait()


def wait_for(child, ready, description):
    deadline = time.monotonic() + 15
    while child.poll() is None and time.monotonic() < deadline:
        value = ready()
        if value:
            return value
        time.sleep(0.05)
    raise RuntimeError(f"Private seat failed to provide {description}")


@contextmanager
def private_outputs(workspace, logs, *, drm_device=None, layout=OUTPUTS, host=None):
    """Only expose a socket created by our child under the fresh directory."""
    runtime = workspace / "run"
    runtime.mkdir(mode=0o700)
    config = workspace / "sway.conf"
    placement = []
    for name, (width, height, left) in layout.items():
        # Nested outputs get their dimensions from the parent's fullscreen configure.
        mode = "" if host else f"mode {width}x{height} "
        placement.append(f"output {name} {mode}pos {left} 0 scale 1\n")
    config.write_text(
        "xwayland disable\nswaybg_command -\ndefault_border none\nfocus_follows_mouse no\n"
        'for_window [app_id="GameOS" title="^Puffin Bay workspace"] floating enable, border none, sticky enable\n'
        'no_focus [app_id="GameOS" title="^Puffin Bay workspace"]\n'
        + "".join(placement)
    )
    env = {
        "PATH": os.environ["PATH"], "HOME": str(workspace), "XDG_RUNTIME_DIR": str(runtime),
        "LANG": "C.UTF-8",
        "WLR_RENDERER": "gles2" if drm_device else "pixman", "WLR_LIBINPUT_NO_DEVICES": "1", "XDG_SESSION_TYPE": "wayland",
    }
    if drm_device:
        env["WLR_RENDER_DRM_DEVICE"] = str(drm_device)
    # Only Sway sees the parent socket. The game and recorder receive the private display.
    if host:
        parent = dict(env, WLR_BACKENDS="wayland", WLR_WL_OUTPUTS="2", WAYLAND_DISPLAY=str(host.display))
    else:
        parent = dict(env, WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS=str(len(layout)))
    with service(["sway", "--unsupported-gpu", "-c", config], parent, logs / "sway.log") as sway:
        socket = wait_for(sway, lambda: next(runtime.glob(f"sway-ipc.*.{sway.pid}.sock"), None), "its IPC socket")
        display = wait_for(sway, lambda: next((p for p in runtime.glob("wayland-*") if p.is_socket()), None), "Wayland")
        if not socket.is_socket():
            raise RuntimeError("Invalid private Sway socket")
        def configured():
            outputs = json.loads(subprocess.check_output(
                ["swaymsg", "-s", socket, "-r", "-t", "get_outputs"], env=env, timeout=5,
            ))
            geometry = {item["name"]: tuple(item["rect"][key] for key in ("width", "height", "x")) for item in outputs}
            return geometry == layout and all(item["active"] and item["scale"] == 1 for item in outputs)

        def keyboard_ready():
            seats = json.loads(subprocess.check_output(
                ["swaymsg", "-s", socket, "-r", "-t", "get_seats"], env=env, timeout=5,
            ))
            return any(item["name"] == "seat0" and item["capabilities"] & 2 for item in seats)

        with host.present(sway, wait_for) if host else nullcontext():
            wait_for(sway, configured, "the requested private display geometry")
            keyboard_env = dict(env, WAYLAND_DISPLAY=str(display))
            with service(["wtype", "-s", "480000"], keyboard_env, logs / "keyboard.log") as keyboard:
                wait_for(keyboard, keyboard_ready, "a private Wayland keyboard")
                yield display, socket, env
    if host and hyprland_outputs.topology() != host.monitors:
        raise RuntimeError("The physical monitor layout or active workspaces changed during the test")


def pacing(transcript):
    """Require a complete measurement on the same game output in both configurations."""
    samples = [json.loads(line.removeprefix("DISPLAY_PACING ")) for line in transcript.splitlines()
               if line.startswith("DISPLAY_PACING ")]
    if [item["configuration"] for item in samples] != ["one output", "two outputs"]:
        raise ValueError("Missing or duplicated one- or two-output pacing data")
    if samples[0]["size"] != samples[1]["size"]:
        raise ValueError("Changing the game resolution invalidated the pacing comparison")
    for sample in samples:
        if any(not math.isfinite(sample[key]) or sample[key] <= 0 for key in ("fps", "frame_ms_p95", "intervals")):
            raise ValueError(f"Invalid draw intervals in {sample}")
    return samples


def capture_region(outputs, layout=OUTPUTS):
    """Only record the two disposable scale-one outputs the game just arranged."""
    expected = set(layout)
    if expected not in (set(OUTPUTS), set(hyprland_outputs.NAMES)):
        raise ValueError("Unexpected output names for a private recording")
    if len(outputs) != len(expected) or {item["name"] for item in outputs} != expected:
        raise ValueError("Unexpected outputs on the private recording seat")
    for item in outputs:
        width, height, _ = layout[item["name"]]
        rect = item["rect"]
        if not item["active"] or item["scale"] != 1 or (rect["width"], rect["height"]) != (width, height):
            raise ValueError("The private recording geometry changed")
    left = min(item["rect"]["x"] for item in outputs)
    top = min(item["rect"]["y"] for item in outputs)
    right = max(item["rect"]["x"] + item["rect"]["width"] for item in outputs)
    bottom = max(item["rect"]["y"] + item["rect"]["height"] for item in outputs)
    if (right - left, bottom - top) != output_span(layout):
        raise ValueError("Arrange the private displays side by side before recording")
    return f"{left},{top} {right - left}x{bottom - top}"


def request_frames(frames, region, marker, finished, env):
    """Pipeline JPEG encoding while sampling the private seat at most once per 60 Hz tick."""
    pending = deque()
    # grim waits for the next output update before encoding. Let it finish
    # writing the previous JPEG while both outputs present the next frame.
    workers = 4
    interval_ns = 1_000_000_000 // 60
    deadline = time.monotonic_ns()
    with ThreadPoolExecutor(max_workers=workers) as writers:
        sequence = 0
        while marker.is_dir():
            if len(pending) == workers:
                yield pending.popleft()
            if finished.wait(max(0, deadline - time.monotonic_ns()) / 1e9) or not marker.is_dir():
                break
            path = frames / f"capture-{sequence}.jpg"
            command = ["grim", "-t", "jpeg", "-q", "94", "-s", "1", "-g", region, path]
            requested = time.monotonic_ns()
            pending.append((requested // 1000, path, writers.submit(
                subprocess.run, command, env=env, capture_output=True, timeout=5,
            )))
            sequence += 1
            deadline = requested + interval_ns
        yield from pending


def record_outputs(workspace, env, finished, layout=OUTPUTS):
    """Read the fixed desktop region while the game moves and recovers a client."""
    runtime = (workspace / "run").resolve(strict=True)
    if "WAYLAND_SOCKET" in env or runtime.parent != workspace.resolve():
        raise ValueError("Refusing a redirected Wayland connection")
    for key in ("WAYLAND_DISPLAY", "SWAYSOCK"):
        path = Path(env[key]).resolve(strict=True)
        if path.parent != runtime or not path.is_socket():
            raise ValueError("Refusing to record outside the disposable seat")
    marker = workspace / "capture-outputs"
    while not marker.is_dir():
        if finished.wait(0.02):
            return []
    outputs = subprocess.check_output(["swaymsg", "-r", "-t", "get_outputs"], env=env, timeout=5)
    region = capture_region(json.loads(outputs), layout)
    frames = workspace / "frames"
    frames.mkdir()
    times = []
    # Timestamp requests in seat order. JPEG writes can finish out of order.
    for now, path, capture in request_frames(frames, region, marker, finished, env):
        result = capture.result()
        if result.returncode:
            # A disable can invalidate a pending screencopy frame. Bound the
            # retry to the short interval during which that output disappears.
            if times and now - times[-1] < 400_000:
                continue
            raise RuntimeError(f"Cannot capture the private displays: {result.stderr.decode(errors='replace')}")
        path.rename(frames / f"{len(times)}.jpg")
        times.append(now)
    return times


def film(command, workspace, env, destination, layout):
    """Stop recording before encoding. A failed game must never leave the recorder running."""
    finished = Event()
    with ThreadPoolExecutor(max_workers=1) as worker:
        capture = worker.submit(record_outputs, workspace, env, finished, layout)
        try:
            transcript = run_game([*command, "--record-outputs"], env, destination / "game.log", timeout=180)
        finally:
            finished.set()
        times = capture.result()
    if len(times) < 60:
        raise RuntimeError("Incomplete recording of the private outputs")
    encode_video(workspace / "frames", times, destination / "window-displays.mp4")
    return transcript, timing(times)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", required=True, type=Path, help="Linux --prepare build with PUFFIN_STAGE_QA=1")
    parser.add_argument("--godot", required=True, type=Path, help="Godot 4.8 built with the companion and keyboard focus patches")
    parser.add_argument("--out", required=True, type=Path, help="New results directory")
    parser.add_argument("--drm-device", type=Path, help="Use this GLES2 render node for Sway instead of the default Pixman renderer")
    output_mode = parser.add_mutually_exclusive_group()
    output_mode.add_argument("--sizes", nargs=2, type=output_size, metavar=("FIRST", "SECOND"),
                             help="Two private output sizes in pixels, for example 1920x1080 2560x1440")
    output_mode.add_argument("--hyprland", action="store_true",
                             help="Show the private outputs fullscreen on two empty Hyprland workspaces")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--measure", action="store_true", help="Report one- and two-output draw cadence")
    mode.add_argument("--video", action="store_true", help="Use grim and FFmpeg to record both private outputs during a transfer")
    options = parser.parse_args()
    if "microsoft" in platform.release().lower():
        parser.error("Dedicated display controls require native Linux. Use window_management_suites.py --private on WSL.")
    host = None
    if options.hyprland:
        try:
            host = hyprland_outputs.Host.current()
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            parser.error(str(error))
        layout = host.layout()
    else:
        layout = output_pair(*options.sizes) if options.sizes else OUTPUTS
    if options.video and any(length % 2 for length in output_span(layout)):
        parser.error("The combined video width and height must both be even for H.264")
    godot = options.godot.resolve(strict=True)
    island = (options.build / "island").resolve(strict=True)
    compositor = (options.build / "compositor/libpuffin_wayland.so").resolve(strict=True)
    helper = (island / "bin/puffin-outputs").resolve(strict=True)
    if not (island / SCRIPT.removeprefix("res://")).is_file():
        parser.error("Stage the game QA scripts before running display checks")
    options.out.mkdir(parents=True, exist_ok=False)
    report = {
        "backend": backend(compositor, False), "outputs": layout, "bridge": digest(island / "bin/libgameos_bridge.so"),
        "compositor": digest(compositor), "watcher": digest(helper), "godot": digest(godot),
    }
    with tempfile.TemporaryDirectory(prefix="landside-outputs-", dir="/tmp") as folder:
        workspace = Path(folder)
        outputs = private_outputs(workspace, options.out, drm_device=options.drm_device, layout=layout, host=host)
        with outputs as (display, socket, session):
            # This session belongs to the private compositor. A remote shell's
            # desktop variables, bus and credentials must never reach the game.
            env = environment(workspace, compositor, godot, "normal", display=display, session=session)
            state = socket.parent / ("puffin-bay-" + socket.stem)
            env.update(SWAYSOCK=str(socket), PUFFIN_OUTPUTS_STATE=str(state), PUFFIN_DEDICATED_DESKTOP="1",
                       PUFFIN_DISPLAYS_QA="1", XDG_CURRENT_DESKTOP="PuffinBay", XDG_SESSION_TYPE="wayland")
            install_viewers(workspace, island)
            with service([helper, "watch", island / "assets/art/samples/Pier.bin"], env, options.out / "watcher.log") as watcher:
                wait_for(watcher, (state / "outputs.json").is_file, "the first display snapshot")
                command = [
                    "dbus-run-session", "--", godot, "--path", island, "--display-driver", "wayland",
                    "--audio-driver", "Dummy", "--rendering-method", "forward_plus", "--rendering-driver", "vulkan",
                    "--script", SCRIPT, "--", "--gallery", "--check-seat",
                ]
                if host:
                    command.append("--nested-outputs")
                    report["hyprland"] = [{"size": m.size, "refresh": m.refresh} for m in host.monitors]
                if options.measure:
                    command.append("--measure-displays")
                if options.video:
                    transcript, report["capture"] = film(command, workspace, env, options.out, layout)
                else:
                    transcript = run_game(command, env, options.out / "game.log", timeout=180)
                report["checks"] = int(re.search(r"QA checks (\d+) issues 0", transcript)[1])
                if options.measure:
                    report["pacing"] = pacing(transcript)
                if "PASS The keyboard stays with the game across outputs" not in transcript:
                    raise RuntimeError("The game did not verify independent keyboard focus")
                if "PASS Move the app to a companion display" not in transcript:
                    raise RuntimeError("The game did not exercise a real companion window")
    (options.out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
