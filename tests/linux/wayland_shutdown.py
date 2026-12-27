#!/usr/bin/env python3
"""Stress Godot shutdown during fullscreen transfers on two isolated Wayland outputs."""

import argparse
from pathlib import Path
import tempfile

from window_displays import output_pair, private_outputs
from window_management import digest, run_game


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path, help="Linux Godot executable")
    parser.add_argument("--out", required=True, type=Path, help="New log directory")
    parser.add_argument("--runs", type=int, default=20, help="Number of independent processes")
    parser.add_argument("--drm-device", type=Path, help="Use GLES2 on this render node for private Sway")
    options = parser.parse_args()
    if options.runs < 1:
        parser.error("--runs must be positive")
    godot = options.godot.resolve(strict=True)
    options.out.mkdir(parents=True, exist_ok=False)
    probe = Path(__file__).with_name("window_management") / "exit_probe.gd"
    with tempfile.TemporaryDirectory(prefix="nooken-exit-", dir="/tmp") as directory:
        workspace = Path(directory)
        (workspace / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Shutdown test"\n[threading]\nworker_pool/max_threads=6\n'
        )
        (workspace / "exit_probe.gd").write_bytes(probe.read_bytes())
        # The release template reads the editor's class list at startup.
        # This standalone probe has no global script classes or import step.
        (workspace / ".godot").mkdir()
        (workspace / ".godot/global_script_class_cache.cfg").write_text("list=[]\n")
        layout = output_pair((800, 600), (960, 640))
        with private_outputs(workspace, options.out, drm_device=options.drm_device, layout=layout) as (display, _, session):
            env = dict(session, WAYLAND_DISPLAY=str(display))
            command = [
                godot, "--path", workspace, "--display-driver", "wayland", "--audio-driver", "Dummy",
                "--resolution", "640x480", "--script", "res://exit_probe.gd", "--",
            ]
            for index in range(options.runs):
                frames = index % 5
                log = options.out / f"exit-{index:04d}.log"
                message = f"Wayland shutdown requested after {frames} extra frames"
                run_game([*command, str(frames)], env, log, timeout=20, expected_summary=message)
    print(f"{options.runs} rendered sessions shut down cleanly with Godot {digest(godot)}")


if __name__ == "__main__":
    main()
