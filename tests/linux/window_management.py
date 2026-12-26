#!/usr/bin/env python3
"""Run the same real Wayland window gestures against any staged Landside build.

Run once without --video for timings and again with --video to record the
viewport. The runner uses the current test script even on a pre-change build.
"""

import argparse
import ctypes
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile


SCENARIO = Path(__file__).resolve().parents[1] / "game/window_management_qa.gd"
VIEWER = Path(__file__).resolve().with_suffix("") / "gallery.py"


def install_viewers(workspace, island):
    """Install four isolated GTK applications, using only bundled sample art."""
    applications = workspace / "data/applications"
    applications.mkdir(parents=True)
    shutil.copyfile(VIEWER, workspace / "gallery.py")
    samples = island / "assets/art/samples"
    shutil.copyfile(samples / "Pier.bin", workspace / "Harbor.jpg")
    shutil.copyfile(samples / "Spring.bin", workspace / "Lighthouse.jpg")
    for title, second in (("Village", 10), ("Twilight", 14)):
        subprocess.run([
            "ffmpeg", "-nostdin", "-v", "error", "-ss", str(second), "-i", samples / "Tour.bin",
            "-frames:v", "1", "-q:v", "2", workspace / f"{title}.jpg",
        ], check=True)
    for name in ("Harbor", "Lighthouse", "Village", "Twilight"):
        (applications / f"landside-{name}.desktop").write_text(
            f"[Desktop Entry]\nType=Application\nName={name}\nIcon=image-x-generic\n"
            f'Exec=/usr/bin/python3 "{workspace}/gallery.py" {name}\n'
        )


def environment(workspace, compositor, godot, motion, *, display=None, session=None):
    """Keep saves, settings, the application catalog and the session bus disposable."""
    source = os.environ if session is None else session
    environment = {key: value for key, value in source.items() if not key.startswith("PUFFIN_")}
    # Clipboard gestures must stay on the private Wayland seats, even when
    # exercising older bridges that enable Windows clipboard sync on WSL.
    for name in (
        "WSL_DISTRO_NAME", "WSL_INTEROP", "WSLENV", "SSH_AUTH_SOCK", "DBUS_SESSION_BUS_ADDRESS",
        "WAYLAND_SOCKET", "XDG_ACTIVATION_TOKEN", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE", "DISPLAY", "XAUTHORITY",
    ):
        environment.pop(name, None)
    if display is None:
        display = Path(environment["XDG_RUNTIME_DIR"]) / environment["WAYLAND_DISPLAY"]
    if not display.is_socket():
        raise RuntimeError(f"Wayland display unavailable at {display}")
    environment.update(
        WAYLAND_DISPLAY=str(display),
        PUFFIN_WORKSPACE_QA=str(workspace),
        PUFFIN_COMPOSITOR_LIBRARY=str(compositor),
        PUFFIN_APP_HZ="60",
        PUFFIN_GAME_CONFIG=str(workspace / "game.local.toml"),
        PUFFIN_DIRECT_WAYLAND="0",
        LANG="C.UTF-8",
        LC_ALL="C.UTF-8",
    )
    for key, folder in (
        ("HOME", "home"), ("XDG_CONFIG_HOME", "config"), ("XDG_DATA_HOME", "data"),
        ("XDG_CACHE_HOME", "cache"), ("XDG_STATE_HOME", "state"), ("XDG_RUNTIME_DIR", "run"),
        ("PUFFIN_QA_PROFILES", "profiles"), ("PUFFIN_PROJECT", "project"), ("PUFFIN_FIREFOX_PROFILE", "firefox"),
    ):
        directory = workspace / folder
        directory.mkdir(mode=0o700, exist_ok=True)
        environment[key] = str(directory)
    (workspace / "firefox/user.js").write_text('user_pref("browser.startup.page", 0);\n')
    overrides = {
        "normal": "",
        "reduced": "[preferences.display]\nreduced_motion = true\n",
        "instant": '[preferences.hud_animation]\nstyle = "instant"\n',
        "zero": "[ui.motion]\nduration_scale = 0.0\n",
    }
    (workspace / "game.local.toml").write_text("[game.session]\nagent_tools_enabled = false\n" + overrides[motion])
    def supports(feature):
        executable = godot.resolve()
        marker = Path(f"{executable}.{feature}")
        return marker.is_file() and marker.stat().st_mtime_ns >= executable.stat().st_mtime_ns

    if supports("wayland-displays"):
        environment["PUFFIN_WAYLAND_DISPLAYS"] = "1"
        if supports("wayland-retarget"):
            environment["PUFFIN_WAYLAND_RETARGET"] = "1"
    if supports("cursor-fd-fixed"):
        environment["PUFFIN_CURSOR_FD_FIXED"] = "1"
    if Path("/dev/dxg").exists() and Path("/mnt/wslg").is_dir():
        environment["PUFFIN_WSLG"] = "1"
        driver = Path.home() / ".cache/puffin/dzn/local/share/vulkan/icd.d/dzn_icd.x86_64.json"
        if driver.is_file() and "VK_DRIVER_FILES" not in environment:
            environment.update(VK_DRIVER_FILES=str(driver), PUFFIN_DOZEN="1", PUFFIN_DZN_FAST_PRESENT="1")
    return environment


def run_game(command, environment, log, *, timeout=150, expected_summary=" issues 0"):
    """Retain logs, fail on engine errors and terminate a timed-out private session."""
    with log.open("w") as stream, subprocess.Popen(
        command, env=environment, stdout=stream, stderr=subprocess.STDOUT,
        stdin=subprocess.DEVNULL, start_new_session=True,
    ) as process:
        try:
            status = process.wait(timeout=timeout)
        except BaseException:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            raise
    transcript = log.read_text(errors="replace")
    failed = any(
        line.startswith("FAIL ") or ("ObjectDB instance" in line and "leaked" in line)
        for line in transcript.splitlines()
    )
    if status or failed or "ERROR:" in transcript or expected_summary not in transcript:
        raise RuntimeError(f"Window checks failed (exit {status}). See {log}\n{transcript[-2500:]}")
    return transcript


def backend(compositor, reference):
    native = ctypes.CDLL(str(compositor))
    if hasattr(native, "pb_compositor_backend"):
        native.pb_compositor_backend.restype = ctypes.c_char_p
        actual = native.pb_compositor_backend().decode()
    elif hasattr(native, "pb_wlroots_version") and native.pb_wlroots_version():
        actual = "wlroots"
    else:
        raise RuntimeError(f"Unknown compositor at {compositor}")
    expected = "wlroots" if reference else "Smithay"
    if actual != expected:
        raise RuntimeError(f"Expected {expected} but found {actual} at {compositor}")
    return actual


def timing(draws):
    """Summarize only intervals delimited by two completed viewport draws."""
    intervals = sorted(later - earlier for earlier, later in zip(draws, draws[1:]))
    if not intervals or intervals[0] <= 0:
        raise ValueError("Missing or unordered completed-frame timings")
    duration = draws[-1] - draws[0]
    return {
        "intervals": len(intervals),
        "elapsed_ms": duration / 1000,
        "fps": round(1_000_000 * len(intervals) / duration, 2),
        "frame_ms_p50": intervals[math.ceil(.5 * len(intervals)) - 1] / 1000,
        "frame_ms_p95": intervals[math.ceil(.95 * len(intervals)) - 1] / 1000,
    }


def summarize_draws(report, cycle_displays):
    """Reject incomplete runs and measure the actual intervals between animation samples."""
    operations = report["operations"]
    expected = ["splits", "swap", "fullscreen"]
    if cycle_displays:
        expected.append("cycle_displays")
    expected.extend(["floating", "scroll", "stack", "restore", "workspaces", "close"])
    if [entry["name"] for entry in operations] != expected:
        raise ValueError("Incomplete window scenario or unexpected operation order")
    timestamps = report["draws_us"]
    if not all(isinstance(stamp, int) for stamp in timestamps):
        raise ValueError("Expected integer draw timestamps in microseconds")
    report["total"] = timing(timestamps)
    # Closing applications can wait briefly for their last surface to remap.
    # Report this separately from interactive draw cadence.
    report["interactive"] = timing(timestamps[:operations[-1]["begin"] + 1])
    last = 0
    for operation in operations:
        begin, end = operation["begin"], operation["end"]
        if not last <= begin < end <= len(timestamps):
            raise ValueError(f"Invalid operation range for {operation['name']}")
        operation.update(timing(timestamps[begin:end]))
        last = end - 1
    traces = report["transitions"]
    if set(traces) != {"Flip", "Swap", "Fullscreen", "Scroll"}:
        raise ValueError("Missing or unexpected transition traces")
    for name, trace in traces.items():
        begin = trace["begin"]
        positions = trace["positions"]
        if begin < 0 or not positions or begin + len(positions) > len(timestamps):
            raise ValueError(f"Invalid trace range for {name}")
        if not all(math.isfinite(value) for value in positions):
            raise ValueError(f"Non-finite transition sample for {name}")
        # Include the interval to the first changed frame. Pointer preparation,
        # buffer acknowledgement and settling are in the parent operation.
        first = next((i for i, value in enumerate(positions)
                      if not math.isclose(value, trace["start"], rel_tol=1e-5, abs_tol=1e-5)), None)
        last = next((i for i, value in enumerate(positions)
                     if math.isclose(value, trace["target"], rel_tol=1e-5, abs_tol=1e-5)), None)
        if not first or last is None or first > last:
            raise ValueError(f"No observable move to the target for {name}")
        trace["movement"] = timing(timestamps[begin + first - 1:begin + last + 1])


def encode_video(frames, timestamps, destination):
    """Follow recorded presentation intervals, including any pauses during the run."""
    playlist = frames / "frames.ffconcat"
    with playlist.open("w") as stream:
        stream.write("ffconcat version 1.0\n")
        for index, timestamp in enumerate(timestamps):
            if not (frames / f"{index}.jpg").is_file():
                raise RuntimeError(f"Missing recorded frame {index}")
            stream.write(f"file {index}.jpg\noption framerate 1000000\n")
            if index + 1 < len(timestamps):
                seconds = (timestamps[index + 1] - timestamp) / 1_000_000
                stream.write(f"duration {seconds:.6f}\n")
    subprocess.run([
        "ffmpeg", "-nostdin", "-xerror", "-v", "error", "-f", "concat", "-safe", "0", "-i", playlist,
        "-vf", "fps=60,format=yuv420p", "-c:v", "libx264", "-crf", "19", "-movflags", "+faststart", destination,
    ], check=True)


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, required=True, help="Linux --prepare output with PUFFIN_STAGE_QA=1")
    parser.add_argument("--godot", type=Path, required=True, help="Path to the Godot 4.8 debug-capable engine")
    parser.add_argument("--out", type=Path, required=True, help="New output directory for metrics and evidence")
    display = parser.add_mutually_exclusive_group()
    display.add_argument("--resolution", default="1280x800", help="Requested windowed size in pixels")
    display.add_argument("--fullscreen", action="store_true", help="Use the entire output on a tiling compositor")
    display.add_argument("--host-size", action="store_true", help="Accept the size assigned by the desktop compositor")
    parser.add_argument("--screen", type=int, help="Start the fullscreen run on this zero-based physical screen")
    parser.add_argument("--cycle-displays", action="store_true", help="Move the running game and all clients to every output and back")
    parser.add_argument("--require-direct-move", action="store_true", help="Reject windowed frames during an output change")
    parser.add_argument("--video", action="store_true", help="Capture a separate, non-benchmark MP4 pass")
    parser.add_argument("--verbose", action="store_true", help="Include Godot resource and shutdown diagnostics in game.log")
    parser.add_argument("--reference", action="store_true", help="Require the previous wlroots build with instant split flips")
    parser.add_argument("--motion", choices=("normal", "reduced", "instant", "zero"), default="normal",
                        help="Check animations or instant placement via one of the three motion settings")
    options = parser.parse_args()
    if (options.screen is not None or options.cycle_displays) and not options.fullscreen:
        parser.error("--screen and --cycle-displays require --fullscreen")
    if options.require_direct_move and not options.cycle_displays:
        parser.error("--require-direct-move requires --cycle-displays")
    if options.screen is not None and options.screen < 0:
        parser.error("--screen must be a nonnegative display index")
    island = options.build.resolve() / "island"
    bridge = (island / "bin/libgameos_bridge.so").resolve(strict=True)
    compositor = (options.build / "compositor/libpuffin_wayland.so").resolve(strict=True)
    godot = options.godot.resolve(strict=True)
    if not (island / "qa/desktop_shortcuts.gd").is_file():
        parser.error("Prepare the project with PUFFIN_STAGE_QA=1")
    implementation = backend(compositor, options.reference)
    options.out.mkdir(parents=True)
    command = [
        "dbus-run-session", "--", godot, "--path", island, "--display-driver", "wayland",
        "--audio-driver", "Dummy", "--rendering-method", "forward_plus", "--rendering-driver", "vulkan",
        "--script", SCENARIO,
    ]
    if options.verbose:
        command.append("--verbose")
    if options.fullscreen:
        command.append("--fullscreen")
    elif not options.host_size:
        command.extend(["--resolution", options.resolution])
    with tempfile.TemporaryDirectory(prefix="workspace.", dir="/tmp") as directory:
        workspace = Path(directory)
        install_viewers(workspace, island)
        if options.video:
            (workspace / "frames").mkdir()
            command += ["--max-fps", "60"]
        command += ["--", "--desktop-lab"]
        if options.screen is not None:
            command.append(f"--start-screen={options.screen}")
        if options.cycle_displays:
            command.append("--cycle-displays")
        if options.reference:
            command.append("--reference")
        if options.motion != "normal":
            command.append("--expect-instant")
        draws = workspace / "draws.json"
        try:
            run_game(command, environment(workspace, compositor, godot, options.motion), options.out / "game.log")
        except Exception:
            if draws.is_file():
                shutil.copyfile(draws, options.out / "failed-draws.json")
            raise
        report = json.loads(draws.read_text())
        if set(map(Path, report.pop("libraries"))) != {compositor, bridge}:
            raise RuntimeError("Unexpected compositor or bridge loaded by the running game")
        if options.screen is not None and report["screen"] != options.screen:
            raise RuntimeError(f"Expected screen {options.screen}, got {report['screen']}")
        if options.cycle_displays:
            visits = report["displays"]
            if len(visits) < 2 or {visit["screen"] for visit in visits} != set(range(report["screen_count"])):
                raise RuntimeError("The scenario did not visit all connected displays")
            if any(visit["move_us"] <= 0 for visit in visits):
                raise RuntimeError("Each monitor change must have a positive elapsed time")
            if options.require_direct_move and any(visit["windowed_draws"] for visit in visits):
                raise RuntimeError("The game drew an intermediate window while moving fullscreen")
            if visits[-1]["screen"] != report["screen"]:
                raise RuntimeError("The scenario did not return to the starting display")
        if options.fullscreen:
            if not report["fullscreen"] or report["size"] != report["monitor"]:
                raise RuntimeError(f"Expected fullscreen {report['monitor']}, received {report['size']}")
        elif not options.host_size and "x".join(map(str, report["size"])) != options.resolution:
            raise RuntimeError(f"Unexpected viewport resolution {report['size']}")
        report["backend"] = implementation
        report["capture"] = options.video
        report["motion"] = options.motion
        report["sha256"] = {
            "bridge": digest(bridge), "compositor": digest(compositor),
            "godot": digest(godot), "scenario": digest(SCENARIO), "viewer": digest(VIEWER),
        }
        timestamps = report["draws_us"]
        summarize_draws(report, options.cycle_displays)
        if options.video:
            encode_video(workspace / "frames", timestamps, options.out / "window-management.mp4")
        (options.out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")
        print(json.dumps({"capture": options.video, "checks": report["checks"], "interactive": report["interactive"]}))


if __name__ == "__main__":
    main()
