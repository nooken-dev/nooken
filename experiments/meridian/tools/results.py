"""Summarize private-display runs without copying logs or machine paths into Git."""
import argparse
import csv
import json
import statistics
from collections import defaultdict
from pathlib import Path


def first(lines, tag):
    return next(line[len(tag):] for line in lines if line.startswith(tag))


def read_run(log):
    _, repeat, style, resolution = log.stem.split("-")
    lines = log.read_text().splitlines()
    shared = {"run": int(repeat), "case": style, "resolution": resolution}
    if style == "original":
        meta = json.loads(first(lines, "BASELINE "))
        data = json.loads(first(lines, "WALK "))
        if data["walked_m"] < 8 or "QA checks 2 issues 0" not in lines:
            raise ValueError(log.name)
        yield {
            **shared,
            "scenario": "walk",
            "gpu": meta["gpu"],
            "scale": round(meta["scale"], 4),
            "fps": round(data["fps"], 2),
            "frames": data["frames"],
            "seconds": round(data["seconds"], 3),
            "p50_ms": round(data["frame_ms"]["median"], 3),
            "p95_ms": round(data["frame_ms"]["p95"], 3),
            "p99_ms": round(data["frame_ms"]["p99"], 3),
            "gpu_p50_ms": round(data["gpu_ms"]["median"], 3),
            "gpu_p95_ms": round(data["gpu_ms"]["p95"], 3),
            "cpu_cores": float(first(lines, "CPU_CORES ")),
            "vsync": data["vsync"],
        }
        return
    rows = [json.loads(line.partition(" ")[2]) for line in lines if line.startswith("MERIDIAN_BENCH ")]
    expected = ["walk"] if style == "matched" else ["walk", "chrome", "focus", "tiles"]
    if [s["scenario"] for s in rows] != expected:
        raise ValueError(f"Incomplete run in {log.name}")
    for row in rows:
        size = row.pop("size")
        if "x".join(str(round(float(n))) for n in size.strip("()").split(",")) != resolution:
            raise ValueError(f"Unexpected viewport in {log.name}")
        if row["scene_paused"] != (row["scenario"] in {"focus", "tiles"}):
            raise ValueError(f"Unexpected landscape pause in {log.name}")
        if row["scenario"] != "walk" and row["app_updates_per_s"] < 1:
            raise ValueError(f"Inactive browser fixture in {log.name}")
        yield {**shared, **row}


def report(folder):
    rows = []
    for proof in sorted(folder.glob("round-*.log.ok")):
        rows.extend(read_run(proof.with_suffix("")))
    if not rows:
        raise ValueError("No completed runs.")
    keys = ["run", "case", "resolution", "scenario", "gpu", "scale", "vsync", "scene_paused",
            "frames", "seconds", "fps", "p50_ms", "p95_ms", "p99_ms", "cpu_cores",
            "gpu_p50_ms", "gpu_p95_ms", "app_updates_per_s", "draws", "primitives"]
    with (folder / "godot.csv").open("w", newline="") as out:
        writer = csv.DictWriter(out, keys, extrasaction="ignore", lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    samples = defaultdict(list)
    for row in rows:
        samples[row["case"], row["resolution"], row["scenario"]].append(row)
    print("Case     Size       Scene     n    FPS  p95ms  GPUms   CPU  Chrome/s")
    for key, group in sorted(samples.items()):
        label, size, scenario = key
        if len({r["gpu"] for r in group}) != 1:
            raise ValueError(f"Mixed adapters in {key}")
        stats = [statistics.median(s.get(k, 0) for s in group) for k in
                 ("fps", "p95_ms", "gpu_p50_ms", "cpu_cores", "app_updates_per_s")]
        print("%-8s %-10s %-8s %2d %6.1f %6.2f %6.2f %5.2f %7.1f" %
              (label, size, scenario, len(group), *stats))
    print("Individual samples saved in", folder / "godot.csv")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    report(parser.parse_args().directory)
