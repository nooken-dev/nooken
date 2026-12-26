#!/usr/bin/env python3
"""Compare elapsed desktop layout time between two prepared Linux builds.

Each build runs the same Godot script from a disposable project copy. A headless
preflight compares every frame, split handle, column and offset at all ten focus
positions. A geometry mismatch aborts the comparison and leaves both snapshots.

Each measured pair starts two fresh processes, alternating which build goes
first. Each process warms up all three public GDScript adapters with 100 reflows
before timing complete batches on Godot's monotonic microsecond clock. The
retained tree and strip survive the warmup. Every reflow projects ten clients
in a 1900 by 1060 work area with a 10 px gap. Focus cycles in slot order.
Dwindle includes exporting all nine divider handles. Startup, validation,
rendering and JSON serialization are outside the timed sections.

metrics.json records raw batch durations, execution order, input fingerprints,
median microseconds per reflow and the ratio of the two medians. Scheduling
delays count towards elapsed time. Run on an idle machine with the same
Godot executable and matching build profiles.
"""

import argparse
import json
import math
import os
from pathlib import Path
import shutil
from statistics import median
import tempfile

from window_management import digest, run_game


SCENARIO = Path(__file__).resolve().parents[1] / "game/window_layout_benchmark.gd"
ADAPTERS = ("desktop/window_layout.gd", "desktop/dwindle.gd", "desktop/scrolling_tiles.gd")
MODES = ("grid", "dwindle", "scrolling")
NATIVE = ["LandsideGrid", "LandsideDwindle", "LandsideScrolling"]


def project(path):
    """Accept either a launcher's build directory or its staged island project."""
    root = Path(path).resolve()
    if not (root / "project.godot").is_file():
        root /= "island"
    for relative in ("project.godot", "bin/libgameos_bridge.so", *ADAPTERS):
        if not (root / relative).is_file():
            raise argparse.ArgumentTypeError(f"Missing {relative} in {root}. Prepare a Linux build first.")
    return root


def prepare(source, workspace):
    """Only the disposable copy and private profiles can be changed by Godot."""
    island = workspace / "island"
    shutil.copytree(source, island, ignore=shutil.ignore_patterns("game.local.toml"))
    (island / "qa").mkdir(exist_ok=True)
    shutil.copyfile(SCENARIO, island / "qa" / SCENARIO.name)
    environment = {key: value for key, value in os.environ.items() if not key.startswith("PUFFIN_")}
    for key, folder in (
        ("HOME", "home"), ("XDG_CONFIG_HOME", "config"), ("XDG_DATA_HOME", "data"),
        ("XDG_CACHE_HOME", "cache"), ("XDG_STATE_HOME", "state"), ("XDG_RUNTIME_DIR", "run"),
        ("PUFFIN_QA_PROFILES", "profiles"),
    ):
        directory = workspace / folder
        directory.mkdir(mode=0o700)
        environment[key] = str(directory)
    environment.update(LANG="C.UTF-8", LC_ALL="C.UTF-8", PUFFIN_GAME_CONFIG=str(workspace / "game.local.toml"))
    return island, environment


def run(godot, prepared, out, name, count, native):
    """A successful script must load the expected adapter implementation."""
    island, environment = prepared
    report = out / f"{name}.json"
    run_game([
        godot, "--headless", "--audio-driver", "Dummy", "--path", island,
        "--script", f"res://qa/{SCENARIO.name}", "--", str(count), report,
    ], environment, out / f"{name}.log", timeout=60, expected_summary="Layout benchmark completed")
    result = json.loads(report.read_text())
    if result["native_classes"] != (NATIVE if native else []):
        raise RuntimeError(f"Unexpected window manager in {report}. Verify the build order and game bridge.")
    if result["iterations"] != count:
        raise RuntimeError(f"Unexpected batch size in {report}")
    return result


def verify_frames(frames):
    """Reject missing clients or degenerate geometry even if both adapters return it."""
    if sorted(slot for slot, _ in frames) != list(range(10)):
        raise ValueError("Expected exactly ten distinct window slots")
    for slot, rectangle in frames:
        if len(rectangle) != 4 or not all(map(math.isfinite, rectangle)) or min(rectangle[2:]) <= 0:
            raise ValueError(f"Invalid frame for slot {slot} in layout output")


def verify_geometry(result):
    """Check structural invariants separately from the cross-build comparison."""
    geometry = result["geometry"]
    verify_frames(geometry["grid"])
    for mode in ("dwindle", "scrolling"):
        if [step["focus"] for step in geometry[mode]] != list(range(10)):
            raise ValueError(f"Incomplete focus cycle for {mode}")
        for step in geometry[mode]:
            verify_frames(step["frames"])
            if mode == "dwindle" and len(step["dividers"]) != 9:
                raise ValueError("Missing Dwindle divider")
            if mode == "scrolling" and (len(step["columns"]) != 10 or not math.isfinite(step["offset"])):
                raise ValueError("Invalid scrolling projection")


def compare(reference, sample, name, out):
    """Compare the exact physical geometry again after every measured batch."""
    for key in ("engine", "room", "minimum", "gap", "warmup"):
        if sample[key] != reference[key]:
            raise ValueError(f"Different {key} in {name}. Compare {out}/before-verify.json and {out}/{name}.json")
    for mode in MODES:
        if sample["geometry"][mode] != reference["geometry"][mode]:
            raise ValueError(f"Different {mode} geometry in {name}. Compare {out}/before-verify.json and {out}/{name}.json")


def summarize(samples, iterations):
    """Use all complete pairs, with no discarded timed runs."""
    summary = {}
    for mode in MODES:
        before, after = (
            median(sample["elapsed_us"][mode] for sample in samples if sample["build"] == side) / iterations
            for side in ("before", "after")
        )
        summary[mode] = {
            "before_median_us": before, "after_median_us": after,
            "speedup": before / after, "reduction_percent": 100 * (1 - after / before),
        }
    return summary


def benchmark(options, workspace):
    """Keep validation separate from the alternating measured pairs."""
    projects = {side: prepare(getattr(options, side), workspace / side) for side in ("before", "after")}
    fingerprints = {"godot": digest(options.godot), "scenario": digest(SCENARIO)}
    for side, (island, _) in projects.items():
        fingerprints[side] = {path: digest(island / path) for path in ("bin/libgameos_bridge.so", *ADAPTERS)}
    baseline = run(options.godot, projects["before"], options.out, "before-verify", 0, False)
    candidate = run(options.godot, projects["after"], options.out, "after-verify", 0, True)
    verify_geometry(baseline)
    compare(baseline, candidate, "after-verify", options.out)
    initial_load = os.getloadavg()
    samples = []
    for pair in range(options.pairs):
        order = ("before", "after") if pair % 2 == 0 else ("after", "before")
        for side in order:
            name = f"{side}-{pair + 1:02}"
            result = run(options.godot, projects[side], options.out, name, options.iterations, side == "after")
            compare(baseline, result, name, options.out)
            elapsed = result["elapsed_us"]
            if set(elapsed) != set(MODES) or any(type(value) is not int or value <= 0 for value in elapsed.values()):
                raise ValueError(f"Incomplete timing sample in {options.out}/{name}.json")
            samples.append({"pair": pair + 1, "build": side, "elapsed_us": elapsed})
    return {
        "engine": baseline["engine"], "sha256": fingerprints, "work_area": baseline["room"],
        "host": {"architecture": os.uname().machine, "logical_cpus": len(os.sched_getaffinity(0)),
                 "load_before": initial_load, "load_after": os.getloadavg()},
        "minimum": baseline["minimum"], "gap": baseline["gap"], "windows": 10,
        "warmup": baseline["warmup"], "iterations": options.iterations, "pairs": options.pairs,
        "samples": samples, "summary": summarize(samples, options.iterations),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", type=Path, required=True, help="Path to the Godot 4.8 executable")
    parser.add_argument("--before", type=project, required=True, help="Prepared pre-migration Linux build")
    parser.add_argument("--after", type=project, required=True, help="Prepared Linux build with the Rust window manager")
    parser.add_argument("--out", type=Path, required=True, help="New directory for snapshots, logs and metrics.json")
    parser.add_argument("--pairs", type=int, default=7, help="Alternating pairs of measured processes (default 7)")
    parser.add_argument("--iterations", type=int, default=600, help="Reflows per sample, a multiple of ten (default 600)")
    options = parser.parse_args()
    options.godot = options.godot.resolve(strict=True)
    options.out = options.out.resolve()
    if options.pairs < 2 or options.iterations < 10 or options.iterations % 10:
        parser.error("Use at least two pairs and a positive multiple of ten iterations.")
    if options.before == options.after:
        parser.error("Use distinct reference and candidate projects.")
    if any(options.out.is_relative_to(source) for source in (options.before, options.after)):
        parser.error("Choose an output directory outside both input projects.")
    if options.out.exists():
        parser.error("Choose a new output directory to keep previous samples intact.")
    options.out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix="layout-benchmark.", dir="/tmp") as directory:
        result = benchmark(options, Path(directory))
    (options.out / "metrics.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result["summary"], indent=2))


if __name__ == "__main__":
    main()
