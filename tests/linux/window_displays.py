#!/usr/bin/env python3
"""Exercise dedicated displays on a private Sway seat, including a real nested client.

This never adopts the caller's Sway socket or sends a command to physical
outputs. All desktop services use a fresh runtime directory and home.
"""

import argparse
from contextlib import contextmanager
import json
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import tempfile
import time

from window_management import backend, digest, environment, install_viewers, run_game


OUTPUTS = {"HEADLESS-1": (1440, 900, 0), "HEADLESS-2": (1280, 800, 1440)}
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
def private_outputs(workspace, logs, *, drm_device=None, layout=OUTPUTS):
    """Only expose a socket created by our child under the fresh directory."""
    runtime = workspace / "run"
    runtime.mkdir(mode=0o700)
    config = workspace / "sway.conf"
    config.write_text(
        "xwayland disable\nswaybg_command -\ndefault_border none\nfocus_follows_mouse no\n"
        'for_window [app_id="GameOS" title="^Puffin Bay workspace"] floating enable, border none, sticky enable\n'
        'no_focus [app_id="GameOS" title="^Puffin Bay workspace"]\n'
        + "".join(f"output {name} mode {width}x{height} pos {left} 0 scale 1\n"
                  for name, (width, height, left) in layout.items())
    )
    env = {
        "PATH": os.environ["PATH"], "HOME": str(workspace), "XDG_RUNTIME_DIR": str(runtime),
        "LANG": "C.UTF-8", "WLR_BACKENDS": "headless", "WLR_HEADLESS_OUTPUTS": str(len(layout)),
        "WLR_RENDERER": "gles2" if drm_device else "pixman", "WLR_LIBINPUT_NO_DEVICES": "1", "XDG_SESSION_TYPE": "wayland",
    }
    if drm_device:
        env["WLR_RENDER_DRM_DEVICE"] = str(drm_device)
    with service(["sway", "--unsupported-gpu", "-c", config], env, logs / "sway.log") as sway:
        socket = wait_for(sway, lambda: next(runtime.glob(f"sway-ipc.*.{sway.pid}.sock"), None), "its IPC socket")
        display = wait_for(sway, lambda: next((p for p in runtime.glob("wayland-*") if p.is_socket()), None), "Wayland")
        if not socket.is_socket():
            raise RuntimeError("Invalid private Sway socket")
        outputs = json.loads(subprocess.check_output(
            ["swaymsg", "-s", socket, "-r", "-t", "get_outputs"], env=env, timeout=5,
        ))
        geometry = {item["name"]: tuple(item["rect"][key] for key in ("width", "height", "x")) for item in outputs}
        if geometry != layout or any(not item["active"] or item["scale"] != 1 for item in outputs):
            raise RuntimeError(f"Unexpected private outputs {geometry}")
        # Keep a keyboard on the test seat between inputs. Give wtype only
        # the freshly created display, independent of the login session.
        keyboard_env = dict(env, WAYLAND_DISPLAY=str(display))
        with service(["wtype", "-s", "480000"], keyboard_env, logs / "keyboard.log") as keyboard:
            def keyboard_ready():
                seats = json.loads(subprocess.check_output(
                    ["swaymsg", "-s", socket, "-r", "-t", "get_seats"], env=env, timeout=5,
                ))
                return any(item["name"] == "seat0" and item["capabilities"] & 2 for item in seats)

            wait_for(keyboard, keyboard_ready, "a private Wayland keyboard")
            yield display, socket, env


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", required=True, type=Path, help="Linux --prepare build with PUFFIN_STAGE_QA=1")
    parser.add_argument("--godot", required=True, type=Path, help="Godot 4.8 built with the companion and keyboard focus patches")
    parser.add_argument("--out", required=True, type=Path, help="New results directory")
    parser.add_argument("--drm-device", type=Path, help="Use this GLES2 render node for Sway instead of the default Pixman renderer")
    parser.add_argument("--measure", action="store_true", help="Report one- and two-output draw cadence")
    options = parser.parse_args()
    godot = options.godot.resolve(strict=True)
    island = (options.build / "island").resolve(strict=True)
    compositor = (options.build / "compositor/libpuffin_wayland.so").resolve(strict=True)
    helper = (island / "bin/puffin-outputs").resolve(strict=True)
    if not (island / SCRIPT.removeprefix("res://")).is_file():
        parser.error("Stage the game QA scripts before running display checks")
    options.out.mkdir(parents=True, exist_ok=False)
    report = {
        "backend": backend(compositor, False), "outputs": OUTPUTS, "bridge": digest(island / "bin/libgameos_bridge.so"),
        "compositor": digest(compositor), "watcher": digest(helper), "godot": digest(godot),
    }
    with tempfile.TemporaryDirectory(prefix="landside-outputs-", dir="/tmp") as folder:
        workspace = Path(folder)
        with private_outputs(workspace, options.out, drm_device=options.drm_device) as (display, socket, session):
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
                if options.measure:
                    command.append("--measure-displays")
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
