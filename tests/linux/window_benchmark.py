#!/usr/bin/env python3
"""Compare two Linux builds on the same machine, alternating which build runs first."""

import argparse
import json
import math
import os
from pathlib import Path
import statistics
import subprocess
import sys

from window_management import SCENARIO, VIEWER, backend, digest

HERE = Path(__file__).resolve().parent
BENCHMARK = HERE / "compositor/benchmark.py"
COMPOSITOR = "compositor/libpuffin_wayland.so"
BRIDGE = "island/bin/libgameos_bridge.so"
VARIANTS = ("before", "after")


def identify(build, reference):
    """Pin both libraries. Recheck them after all the samples to detect rebuilds."""
    compositor = build / COMPOSITOR
    return {
        "backend": backend(compositor, reference),
        "compositor": digest(compositor),
        "bridge": digest(build / BRIDGE),
    }


def stats(samples, fields):
    """Retain the spread across runs alongside the median of each per-run statistic."""
    result = {}
    for field in fields:
        values = [sample[field] for sample in samples]
        if not all(math.isfinite(value) and value > 0 for value in values):
            raise ValueError(f"No usable readings for {field}: {values}")
        result[field] = {"median": statistics.median(values), "min": min(values), "max": max(values)}
    return result


def summarize(pairs, fields):
    """A pair is valid only if both processes used exactly the same geometry."""
    if not pairs or any(set(pair) != set(VARIANTS) for pair in pairs):
        raise ValueError("A paired sample is missing")
    geometries = {tuple(run["dimensions"]) for pair in pairs for run in pair.values()}
    if len(geometries) != 1 or any(len(size) != 2 or min(size) <= 0 for size in geometries):
        raise ValueError(f"Inconsistent or invalid resolutions: {geometries}")
    configurations = {tuple(run.get("configuration", ())) for pair in pairs for run in pair.values()}
    if len(configurations) != 1:
        raise ValueError(f"Rendering configuration changed between samples: {configurations}")
    return {variant: stats([pair[variant] for pair in pairs], fields) for variant in VARIANTS}


def compositor_runs(options, variant, hz):
    """Time fresh displays with the same GTK clients, size, warm-up and poll sleep."""
    command = [
        sys.executable, "-B", BENCHMARK, getattr(options, variant) / COMPOSITOR,
        "--seconds", str(options.seconds), "--counts", *map(str, options.counts),
    ]
    env = dict(os.environ, PUFFIN_APP_HZ=str(hz))
    env.pop("PUFFIN_RENDER_NODE", None)
    if options.render_node != "auto":
        env["PUFFIN_RENDER_NODE"] = options.render_node
    output = subprocess.check_output(command, env=env, text=True, timeout=len(options.counts) * (options.seconds + 30))
    rows = list(map(json.loads, output.splitlines()))
    if [row["clients"] for row in rows] != options.counts:
        raise ValueError("Missing client count in the compositor benchmark")
    for row in rows:
        rates = row["fps"]
        if row["dimensions"] != [960, 540] or len(rates) != row["clients"] or min(rates) <= 0:
            raise ValueError(f"An animation did not run as requested: {row}")
        row["fps_per_client"] = round(statistics.fmean(rates), 3)
    return rows


def game_run(options, variant, screen, label, hashes):
    """Read draw intervals from a non-capture pass of every real window operation."""
    folder = options.out / label
    command = [
        sys.executable, "-B", HERE / "window_management.py", "--godot", options.godot,
        "--build", getattr(options, variant), "--out", folder, "--fullscreen", "--screen", str(screen),
    ]
    if options.cycle_displays:
        command.append("--cycle-displays")
    if variant == "before":
        command.append("--reference")
    subprocess.run(command, check=True)
    report = json.loads((folder / "metrics.json").read_text())
    if report["screen"] != screen or report["capture"] or report["motion"] != "normal":
        raise ValueError("Expected an uncaptured fullscreen pass with the default motion settings")
    for key, expected in hashes.items():
        if report["sha256"][key] != expected:
            raise ValueError(f"{key} changed during the game sample")
    return {
        **report["interactive"], "dimensions": report["size"], "checks": report["checks"],
        "configuration": [report[field] for field in ("renderer", "method", "vsync", "quality", "refresh_hz")],
        "transitions": {name: trace["movement"] for name, trace in report["transitions"].items()},
        "displays": report["displays"], "close_ms": report["close_ms"],
    }


def display_times(samples):
    """Reject any change in direction, monitor size or refresh rate within the comparison."""
    routes = {
        tuple((visit["screen"], tuple(visit["size"]), visit["refresh_hz"]) for visit in run["displays"])
        for pair in samples for run in pair.values()
    }
    if len(routes) != 1:
        raise ValueError("Display route or monitor configuration changed between runs")
    route = routes.pop()
    if len(route) < 2 or len({item[0] for item in route}) != len(route):
        raise ValueError("A complete display cycle must visit each output once")
    targets = []
    for index, (screen, size, hz) in enumerate(route):
        target = {"screen": screen, "size": size, "refresh_hz": hz}
        for variant in VARIANTS:
            moves = [pair[variant]["displays"][index] for pair in samples]
            target[variant] = {
                **stats(moves, ["move_us"]),
                "windowed_draws": sum(move["windowed_draws"] for move in moves),
            }
        targets.append(target)
    return targets


def pairs(runs):
    """Alternate order to reduce warm-cache and thermal bias."""
    for index in range(runs):
        yield index + 1, VARIANTS if index % 2 == 0 else VARIANTS[::-1]


def compare(options, builds):
    """Use separate processes for each version so graphics and event state cannot leak between them."""
    report = {"builds": builds, "runs": options.runs, "cases": []}
    if options.screens:
        shared = {"godot": digest(options.godot), "viewer": digest(VIEWER), "scenario": digest(SCENARIO)}
        report.update(mode="game", sha256=shared)
        for screen in options.screens:
            samples = []
            for iteration, order in pairs(options.runs):
                pair = {}
                for variant in order:
                    label = f"screen-{screen}-{iteration}-{variant}"
                    expected = {key: builds[variant][key] for key in ("compositor", "bridge")}
                    pair[variant] = game_run(options, variant, screen, label, shared | expected)
                samples.append(pair)
            result = summarize(samples, ["fps", "frame_ms_p50", "frame_ms_p95"])
            movements = {
                name: {variant: stats([pair[variant]["transitions"][name] for pair in samples],
                                      ["intervals", "elapsed_ms", "frame_ms_p95"]) for variant in VARIANTS}
                for name in samples[0]["after"]["transitions"]
            }
            case = {"screen": screen, "samples": samples, "transitions": movements}
            if options.cycle_displays:
                # Different refresh rates make a single FPS across outputs misleading.
                case["transfers"] = display_times(samples)
            else:
                case["summary"] = result
            report["cases"].append(case)
    else:
        report.update(mode="compositor", seconds=options.seconds, render_node=options.render_node, runner=digest(BENCHMARK))
        for hz in options.hz:
            samples = []
            for iteration, order in pairs(options.runs):
                pair = {}
                for variant in order:
                    print(f"{hz} Hz, pair {iteration}/{options.runs}, {variant}", flush=True)
                    pair[variant] = compositor_runs(options, variant, hz)
                samples.append(pair)
            for index, count in enumerate(options.counts):
                values = [{variant: readings[index] for variant, readings in pair.items()} for pair in samples]
                result = summarize(values, [
                    "fps_per_client", "host_cpu_percent_of_one_core", "changed_poll_ms_p50", "changed_poll_ms_p95",
                ])
                report["cases"].append({"hz": hz, "clients": count, "samples": values, "summary": result})
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for variant in VARIANTS:
        parser.add_argument("--" + variant, type=Path, required=True, help="Staged --prepare build directory")
    parser.add_argument("--out", type=Path, required=True, help="New results directory")
    parser.add_argument("--runs", type=int, default=6, help="Alternating pairs per refresh rate or display")
    parser.add_argument("--seconds", type=float, default=8, help="Seconds per client count after 20 warm-up frames")
    parser.add_argument("--counts", type=int, nargs="+", default=[1, 3])
    parser.add_argument("--hz", type=int, nargs="+", default=[60, 144])
    parser.add_argument("--render-node", default="auto", help="auto, none, or an explicit render node")
    parser.add_argument("--screens", type=int, nargs="+", help="Benchmark the rendered game on these displays instead")
    parser.add_argument("--godot", type=Path, help="Patched Wayland engine when using --screens")
    parser.add_argument("--cycle-displays", action="store_true", help="Compare transfer times from each selected starting display")
    options = parser.parse_args()
    for group in (options.counts, options.hz, options.screens or []):
        if len(group) != len(set(group)):
            parser.error("Use each client count, refresh rate and output index once")
    if options.runs < 1 or not math.isfinite(options.seconds) or options.seconds < 1:
        parser.error("Use a positive number of runs and at least one second per sample")
    if not all(1 <= count <= 10 for count in options.counts) or not all(30 <= hz <= 240 for hz in options.hz):
        parser.error("Use 1–10 clients and 30–240 Hz")
    if options.cycle_displays and not options.screens:
        parser.error("--cycle-displays requires --screens")
    if bool(options.godot) != bool(options.screens) or any(index < 0 for index in options.screens or []):
        parser.error("Supply --godot with one or more nonnegative --screens")
    builds = {variant: identify(getattr(options, variant), variant == "before") for variant in VARIANTS}
    options.out.mkdir(parents=True)
    report = compare(options, builds)
    for variant in VARIANTS:
        if builds[variant] != identify(getattr(options, variant), variant == "before"):
            raise RuntimeError("A staged build changed during the comparisons")
    (options.out / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")
    for case in report["cases"]:
        print(json.dumps({key: value for key, value in case.items() if key != "samples"}))


if __name__ == "__main__":
    main()
