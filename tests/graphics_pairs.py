"""Compare two Windows graphics QA exports on identical, rendered routes."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
from statistics import median
import subprocess

# Each test uses its own simulation warm-up and measured frame count.
ROUTES = {
    "edits": (96, 120, "house-bloom,plain-fog,plain-shadows,plain-compare"),
    "play": (180, 480, "plain-stock,plain-all,inland-user,house-user,shore-user,crossing-mirror"),
    "busy": (210, 480, "plain-stock,plain-user,town-user,inland-user,plain-all"),
}
FILES = ("Nooken.pck", "gameos_bridge.release.dll", "nooken_desk.exe", "nooken-tutorial.zip")
PROFILE = Path(__file__).resolve().parent / "game" / "graphics_profile.json"


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def run(folder, test, arm, pair, order):
    warm, frames, routes = ROUTES[test]
    cases = routes.split(",")
    if test != "edits" and pair % 2:
        cases.reverse()
    trial = folder / f"{pair + 1:02}-{order + 1}-{arm}"
    trial.mkdir()
    (trial / "profiles").mkdir()
    result = trial / "frames.perf"
    log = trial / "godot.log"
    game = folder / "player"
    env = {k: v for k, v in os.environ.items() if not k.startswith("NOOKEN_")}
    env.update(APPDATA=str(folder / "data"), NOOKEN_GAME_CONFIG_SOURCE="res://game.toml",
               NOOKEN_GAME_CONFIG=str(folder / "bench.toml"), NOOKEN_QA_PROFILES=str(trial / "profiles"),
               NOOKEN_FX_RESULTS=str(result), NOOKEN_T3_EVENTS="0", NOOKEN_CODEX_EVENTS="0",
               NOOKEN_OPENCODE_EVENTS="0", NOOKEN_VERIFY_AGENTS="0")
    args = [game / "Nooken.exe", "--windowed", "--resolution", "1920x1080", "--audio-driver", "Dummy",
            "--rendering-method", "forward_plus", "--rendering-driver", "vulkan", "--disable-vsync",
            "--fixed-fps", "60", "--log-file", log, "--", "--quality=2", f"--warm={warm}",
            f"--frames={frames}", "--cases=" + ",".join(cases), f"--profile={folder / PROFILE.name}"]
    if test == "busy":
        args.append("--busy")
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = subprocess.SW_HIDE
    with (trial / "output.txt").open("wb") as stream:
        subprocess.run(args, cwd=game, env=env, startupinfo=startup, stdout=stream, stderr=subprocess.STDOUT,
                       check=True, timeout=240)
    lines = result.read_text(encoding="utf-8").splitlines()
    errors = [line for line in log.read_text(encoding="utf-8").splitlines() if "ERROR:" in line or line.startswith("FAIL ")]
    if errors or not lines or not lines[-1].startswith("QA checks ") or not lines[-1].endswith(" issues 0"):
        raise RuntimeError(f"Invalid trial. See {trial}")
    setup = json.loads(lines[0].removeprefix("BUILD "))
    rows = [json.loads(line[5:]) for line in lines if line.startswith("PERF ")]
    expected = {"warm": warm, "count": frames, "debug": False, "counters": False, "quality": 2,
                "scale": 1, "size": "(1920, 1080)", "controls": 59}
    if (not expected.items() <= setup.items() or [r["case"] for r in rows] != cases
            or any(r["drawn"] != frames or r["frame"]["n"] != frames for r in rows)):
        raise RuntimeError(f"Incomplete run or unexpected settings in {trial}")
    if test == "edits":
        for row in rows:
            changes = frames // 6 if row["case"] == "plain-compare" else frames
            if row["input"].get("n") != changes:
                raise RuntimeError(f"Missing control updates in {trial}")
    return {"pair": pair, "order": order, "arm": arm, "setup": setup, "results": {r["case"]: r for r in rows}}


def summarize(runs):
    summary = {}
    for name in runs[0]["results"]:
        data = [r["results"][name] for r in runs]
        for row, run_data in zip(data, runs):
            if (run_data["setup"] != runs[0]["setup"]
                    or any(row[k] != data[0][k] for k in ("camera", "objects", "drawn"))):
                raise RuntimeError(f"Different settings or scene for {name}, pair {run_data['pair'] + 1}")
        arms = [[x["results"][name] for x in runs if x["arm"] == arm] for arm in ("before", "after")]
        fps = [median(r["fps"] for r in group) for group in arms]
        stats = {q: [median(r["frame"][q] for r in group) for group in arms] for q in ("median", "p95", "p99")}
        wins = sum(new["fps"] > old["fps"] for old, new in zip(*arms))
        summary[name] = dict(fps=fps, wins=wins, **stats)
        print(f"{name:20} {fps[0]:6.1f} -> {fps[1]:6.1f} FPS  {fps[1]/fps[0]:.2f}x  "
              f"p95 {stats['p95'][0]:.2f} -> {stats['p95'][1]:.2f} ms  {wins}/{len(arms[0])} faster")
    return summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("out", type=Path, help="New directory for this run, outside the checkout")
    parser.add_argument("--test", choices=ROUTES, required=True)
    parser.add_argument("--pairs", type=int, default=6)
    args = parser.parse_args()
    if os.name != "nt":
        parser.error("Run the Windows exports on Windows.")
    if args.pairs < 2 or args.pairs % 2:
        parser.error("Use a positive even pair count for balanced launch order.")
    folder = args.out.resolve()
    sources = {"before": args.before.resolve(), "after": args.after.resolve()}
    hashes = {arm: {f: digest(src / f) for f in (*FILES, "Nooken.exe")} for arm, src in sources.items()}
    if hashes["before"] == hashes["after"]:
        parser.error("Choose two different exports.")
    if hashes["before"]["Nooken.exe"] != hashes["after"]["Nooken.exe"]:
        parser.error("Use the same Godot release engine for both exports.")
    if any(not (src / "project/qa/benchmark.gd").is_file() for src in sources.values()):
        parser.error("Use two QA outputs from graphics-export.ps1.")
    for script in ("benchmark.gd", "ui_test.gd", "performance_stress.gd"):
        if len({digest(src / "project/qa" / script) for src in sources.values()}) != 1:
            parser.error(f"Different QA scripts for {script}")
    # Share one path and shader cache. Never copy to either input or to an installed game.
    folder.mkdir(parents=True, exist_ok=False)
    game = folder / "player"
    game.mkdir()
    (folder / "data").mkdir()
    shutil.copyfile(PROFILE, folder / PROFILE.name)
    (folder / "inputs.json").write_text(json.dumps(hashes, indent=2), encoding="utf-8")
    (folder / "bench.toml").write_text("[game.session]\nagent_tools_enabled=false\ntutorial_enabled=false\n"
                                       "install_prompt_enabled=false\n", encoding="utf-8")
    shutil.copyfile(args.before / "Nooken.exe", game / "Nooken.exe")
    runs = []
    for pair in range(args.pairs):
        for order, arm in enumerate(("after", "before") if pair % 2 else ("before", "after")):
            for file in FILES:
                shutil.copyfile(sources[arm] / file, game / file)
            print(f"Pair {pair + 1}/{args.pairs} {arm}", flush=True)
            runs.append(run(folder, args.test, arm, pair, order))
            (folder / "runs.json").write_text(json.dumps(runs, indent=2), encoding="utf-8")
    (folder / "summary.json").write_text(json.dumps(summarize(runs), indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
