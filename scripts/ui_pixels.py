#!/usr/bin/env python3
"""Capture and compare Landside's UI in an isolated Wayland session."""

import argparse
import contextlib
import fnmatch
from hashlib import file_digest
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

if __package__:
    from .ui_pixels_report import APPEARANCES, capture_appearances, read_capture_index, read_manifest
else:
    from ui_pixels_report import APPEARANCES, capture_appearances, read_capture_index, read_manifest


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CASES = ROOT / "scripts/ui_pixels_cases.json"
DEFAULT_VIEWPORTS = ("1920x1080", "1000x654")


def read_cases(path, filters):
    # Catch missing boundaries before starting the browser or rendering a
    # whole native run that the report cannot read.
    manifest = read_manifest(path)
    sample_fps = manifest.get("sample_fps", 0)
    if type(sample_fps) is not int or not 0 <= sample_fps <= 240:
        raise ValueError("The sampled frame rate must be an integer from 0 to 240")
    ids = [case["id"] for case in manifest["cases"]]
    if len(set(ids)) != len(ids) or any(not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", case) for case in ids):
        raise ValueError("Capture IDs must be unique and safe to use as filenames")
    if filters:
        for pattern in filters:
            if not any(fnmatch.fnmatchcase(case, pattern) for case in ids):
                raise ValueError(f"No cases match {pattern!r}")
        manifest["cases"] = [case for case in manifest["cases"]
                             if any(fnmatch.fnmatchcase(case["id"], pattern) for pattern in filters)]
    if not manifest["cases"]:
        raise ValueError("The manifest has no capture cases")
    return manifest


def capture_environment(work, args):
    folders = ("runtime", "config", "data", "cache", "state", "profiles")
    for folder in folders:
        (work / folder).mkdir(mode=0o700)
    # Super+W must close the empty test shell, even while Kitty is starting.
    # A client confirmation would leave an app on the dock for later cases.
    kitty = work / "config" / "kitty"
    kitty.mkdir(mode=0o700)
    (kitty / "kitty.conf").write_text("confirm_os_window_close 0\n", encoding="utf-8")
    patch = work / "audit.toml"
    patch.write_text("[game.session]\nagent_tools_enabled = false\ntutorial_enabled = false\n", encoding="utf-8")
    env = {key: val for key, val in os.environ.items() if not key.startswith("PUFFIN_")}
    for key in ("WAYLAND_DISPLAY", "SWAYSOCK", "DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
        env.pop(key, None)
    env.update(
        KITTY_CONFIG_DIRECTORY=str(kitty),
        XDG_RUNTIME_DIR=str(work / "runtime"), XDG_CONFIG_HOME=str(work / "config"),
        XDG_DATA_HOME=str(work / "data"), XDG_CACHE_HOME=str(work / "cache"), XDG_STATE_HOME=str(work / "state"),
        XDG_SESSION_TYPE="wayland", XDG_CURRENT_DESKTOP="sway", XDG_SESSION_DESKTOP="sway",
        WLR_BACKENDS="headless", WLR_RENDERER="gles2", WLR_LIBINPUT_NO_DEVICES="1",
        PUFFIN_QA_PROFILES=str(work / "profiles"), PUFFIN_GAME_CONFIG_SOURCE=str(args.project / "game.toml"),
        PUFFIN_GAME_CONFIG=str(patch), PUFFIN_T3_EVENTS="0", PUFFIN_CODEX_EVENTS="0",
        PUFFIN_OPENCODE_EVENTS="0", PUFFIN_VERIFY_AGENTS="0",
        PIPEWIRE_RUNTIME_DIR=f"/run/user/{os.getuid()}",
        PULSE_SERVER=f"unix:/run/user/{os.getuid()}/pulse/native",
    )
    if args.compositor_library:
        env["PUFFIN_COMPOSITOR_LIBRARY"] = str(args.compositor_library)
    if args.vulkan_icd:
        env["VK_DRIVER_FILES"] = str(args.vulkan_icd)
    if args.drm_device:
        env["WLR_RENDER_DRM_DEVICE"] = str(args.drm_device)
    return env


def stop(process):
    if process.poll() is not None:
        return
    with contextlib.suppress(ProcessLookupError):
        os.killpg(process.pid, signal.SIGTERM)
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        with contextlib.suppress(ProcessLookupError):
            os.killpg(process.pid, signal.SIGKILL)
        process.wait()


@contextlib.contextmanager
def wayland(viewport, output, args):
    """Use a scale-one output with no desktop decorations or physical input."""
    with tempfile.TemporaryDirectory(prefix="puffin-ui-") as directory:
        work = Path(directory)
        env = capture_environment(work, args)
        config = work / "sway.conf"
        config.write_text(
            f'output HEADLESS-1 mode --custom {viewport} scale 1\n'
            'default_border none\ndefault_floating_border none\nxwayland disable\n',
            encoding="utf-8",
        )
        log = output / "sway.log"
        with log.open("wb") as stream:
            sway = subprocess.Popen(["sway", "--unsupported-gpu", "-c", str(config)], env=env,
                                    stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
            try:
                runtime = work / "runtime"
                for _ in range(80):
                    wayland_sockets = [p for p in runtime.glob("wayland-*") if p.is_socket()]
                    ipc = next(runtime.glob("sway-ipc.*.sock"), None)
                    if wayland_sockets and ipc:
                        break
                    if sway.poll() is not None:
                        break
                    time.sleep(0.15)
                if not wayland_sockets or not ipc:
                    raise RuntimeError(f"The audit compositor did not start. See {log}")
                env.update(WAYLAND_DISPLAY=wayland_sockets[0].name, SWAYSOCK=str(ipc))
                result = subprocess.run(["swaymsg", "-t", "get_outputs"], env=env, check=True,
                                        capture_output=True, timeout=8)
                (output / "wayland.json").write_bytes(result.stdout)
                outputs = json.loads(result.stdout)
                width, height = map(int, viewport.split("x"))
                if not any(screen["name"] == "HEADLESS-1" and screen["scale"] == 1
                           and screen["current_mode"]["width"] == width
                           and screen["current_mode"]["height"] == height for screen in outputs):
                    raise RuntimeError(f"The compositor did not supply a scale-one {viewport} output")
                yield env
            finally:
                stop(sway)


def run_capture(cmd, env, folder, label, timeout):
    folder.mkdir(parents=True, exist_ok=True)
    log = folder / "run.log"
    print(f"{label} → {folder}", flush=True)
    with log.open("wb") as stream:
        process = subprocess.Popen(cmd, env=env, stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            status = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            print(f"{label} exceeded {timeout}s. See {log}", file=sys.stderr)
            return False
        finally:
            stop(process)
    if status:
        print(f"{label} exited with status {status}. See {log}", file=sys.stderr)
    return status == 0 and (folder / "results.json").is_file()


def run_native_capture(cmd, env, folder, label, timeout, snapshot):
    manifest = json.loads(snapshot.read_text(encoding="utf-8"))
    shared = []
    separate = []
    for case in manifest["cases"]:
        if (case.get("native") or {}).get("isolate_profile") is True:
            separate.append((f"case-{case['id']}", [case]))
        else:
            shared.append(case)
    if not separate or (not shared and len(separate) == 1):
        return run_capture(cmd, env, folder, label, timeout)

    batches = [("shared", shared)] + separate if shared else separate
    size = tuple(map(int, env["PUFFIN_UI_PIXELS_RESOLUTION"].split("x")))
    appearance = env["PUFFIN_UI_PIXELS_APPEARANCE"]
    all_rows, metadata = {}, {}
    routes, covered = set(), set()
    passed = True
    for name, cases in batches:
        batch_folder = folder / "profiles" / name
        batch_folder.mkdir(parents=True)
        batch_manifest = batch_folder / "cases.json"
        batch_manifest.write_text(json.dumps(dict(manifest, cases=cases), ensure_ascii=False), encoding="utf-8")
        batch_env = dict(env, PUFFIN_UI_PIXELS_CASES=str(batch_manifest), PUFFIN_UI_PIXELS_OUT=str(batch_folder))
        passed = run_capture(cmd, batch_env, batch_folder, f"{label} ({name})", timeout) and passed
        index, issue, actual = read_capture_index(batch_folder, size, appearance, manifest["matte"])
        if not issue:
            inventory = actual.pop("inventory", {})
            if metadata and metadata != actual:
                issue = ("error", "Native capture profiles reported different render settings.")
            else:
                metadata = actual
                routes.update(inventory.get("routes", []))
                covered.update(set(inventory.get("routes", [])) - set(inventory.get("unpaired_routes", [])))
        for case in cases:
            identifier = case["id"]
            row = index.get(identifier) if not issue else None
            if row and row.get("status") == "captured" and isinstance(row.get("path"), str):
                row["path"] = (batch_folder.relative_to(folder) / row["path"]).as_posix()
            all_rows[identifier] = row or {"id": identifier, "status": "error",
                                           "reason": issue[1] if issue else "The profile did not report this case."}
            passed = bool(row) and passed
    if not metadata:
        metadata = {"viewport": size, "appearance": appearance, "matte": manifest["matte"]}
    metadata["inventory"] = {"routes": sorted(routes), "unpaired_routes": sorted(routes - covered)}
    metadata["cases"] = [all_rows[case["id"]] for case in manifest["cases"]]
    (folder / "results.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return passed


def capture_viewport(args, viewport, destination, manifest):
    with wayland(viewport, destination, args) as env:
        for appearance in args.appearances:
            native = destination / appearance / "native"
            guide = destination / appearance / "guide"
            native_env = dict(env, PUFFIN_UI_PIXELS_CASES=str(manifest), PUFFIN_UI_PIXELS_OUT=str(native),
                              PUFFIN_UI_PIXELS_APPEARANCE=appearance, PUFFIN_UI_PIXELS_RESOLUTION=viewport)
            if args.live_web or args.sample_host:
                # The isolated fixture represents a native Linux desktop. On
                # WSL the host normally owns system controls and key bindings.
                for key in ("PUFFIN_WSLG", "WSL_DISTRO_NAME", "WSL_INTEROP"):
                    native_env.pop(key, None)
                native_env["PUFFIN_UI_PIXELS_SYSTEM_SAMPLE"] = "1"
                if args.live_web and args.web_platform == "omarchy":
                    native_env["PUFFIN_UI_PIXELS_APP_CATALOG"] = "1"
                elif not args.live_web:
                    # An index used to generate Web hover cases needs stable
                    # app IDs, even on machines with different .desktop files.
                    native_env["PUFFIN_UI_PIXELS_APP_CATALOG"] = "catalog"
            native_cmd = [
                "dbus-run-session", "--", str(args.godot), "--path", str(args.project),
                "--display-driver", "wayland", "--rendering-method", "forward_plus", "--rendering-driver", "vulkan",
                "--resolution", viewport, "--max-fps", "60", "--audio-driver", "Dummy",
                "--script", "res://qa/ui_pixel_capture.gd", "--", "--desktop-lab",
            ]
            native_ok = run_native_capture(native_cmd, native_env, native, f"Game {viewport} {appearance}",
                                           args.timeout, manifest)
            if args.live_web:
                dimensions = tuple(map(int, viewport.split("x")))
                guide_ok = args.capture_web(args.preview, args.browser, dimensions, appearance, guide,
                                           args.expected_cases, args.preview_digest, args.web_platform, args.timeout, env=env)
            else:
                guide_cmd = [sys.executable, str(ROOT / "scripts/ui_pixels_browser.py"), "--cases", str(manifest),
                             "--out", str(guide), "--viewport", viewport, "--appearance", appearance,
                             "--preview", str(args.preview)]
                if args.browser:
                    guide_cmd.extend(("--browser", args.browser))
                guide_ok = run_capture(guide_cmd, env, guide, f"Guide {viewport} {appearance}", args.timeout)
            yield native_ok and guide_ok


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True, help="Game's Godot 4.8 executable")
    parser.add_argument("--project", type=Path, default=ROOT / "island", help="Prepared, isolated game project")
    parser.add_argument("--preview", type=Path, default=ROOT / "docs/ui-preview.html")
    parser.add_argument("--live-web", action="store_true", help="Capture the Godot Web export embedded in --preview")
    parser.add_argument("--sample-host", action="store_true",
                        help="Sample Linux devices and app listings, keeping real app windows")
    parser.add_argument("--web-platform", choices=("omarchy", "portable"), default="omarchy",
                        help="Offline desktop fixture for --live-web")
    parser.add_argument("--cases", type=Path, default=DEFAULT_CASES)
    parser.add_argument("--out", type=Path, required=True, help="New directory for captures and report")
    parser.add_argument("--viewport", action="append", help="Physical WIDTHxHEIGHT. Repeat for multiple viewports.")
    parser.add_argument("--case", action="append", help="Limit the run to case IDs matching this glob. Repeat as needed.")
    parser.add_argument("--browser", help="Chrome or Chromium executable used for the guide")
    parser.add_argument("--review", type=Path, help="Optional screen review observations for the generated report")
    parser.add_argument("--baseline", type=Path, help="Previous audit output to include as guide before-and-after evidence")
    parser.add_argument("--compositor-library", type=Path, help="Built Puffin Wayland library for hosted app routes")
    parser.add_argument("--vulkan-icd", type=Path, help="Optional Vulkan ICD JSON for choosing the game GPU")
    parser.add_argument("--drm-device", type=Path, help="Optional GPU render device for the isolated Sway output")
    parser.add_argument("--timeout", type=int, default=600, help="Capture process limit and live Web response timeout in seconds")
    parity_gate = parser.add_mutually_exclusive_group()
    parity_gate.add_argument("--report-only", action="store_true", help="Write the comparison without failing on pixel differences")
    parity_gate.add_argument("--require-counterparts", action="store_true",
                             help="Require an exact native and guide pair for every requested case")
    args = parser.parse_args()

    if sys.platform != "linux" or any(not shutil.which(tool) for tool in ("sway", "swaymsg", "dbus-run-session")):
        parser.error("The combined capture runner needs Linux with Sway, swaymsg and dbus-run-session")
    viewports = tuple(dict.fromkeys(args.viewport or DEFAULT_VIEWPORTS))
    if any(not re.fullmatch(r"[1-9]\d{2,3}x[1-9]\d{2,3}", item) for item in viewports) or args.timeout < 1:
        parser.error("Use WIDTHxHEIGHT and a positive timeout")
    for name in ("godot", "project", "preview", "cases", "out", "review", "baseline", "compositor_library", "vulkan_icd", "drm_device"):
        path = getattr(args, name)
        if path is not None:
            setattr(args, name, path.resolve())
    if not args.godot.is_file() or not os.access(args.godot, os.X_OK):
        parser.error("--godot must point to an executable file")
    if not (args.project / "qa/ui_pixel_capture.gd").is_file() or not args.preview.is_file():
        parser.error("The game project needs the audit script and --preview must exist")
    try:
        manifest = read_cases(args.cases, args.case)
        args.appearances = capture_appearances(manifest)
        if args.live_web:
            from ui_runtime_capture import capture, comparison_manifest, find_browser

            args.browser = args.browser or find_browser()
            if not args.browser:
                parser.error("The live Web capture needs a Chrome or Chromium executable")
            manifest = comparison_manifest(manifest, viewports)
            with args.preview.open("rb") as preview:
                args.preview_digest = file_digest(preview, "sha256").hexdigest()
            args.capture_web = capture
            args.expected_cases = manifest
        args.out.mkdir(parents=True)
    except (OSError, KeyError, ValueError) as error:
        parser.error(str(error))

    snapshot = args.out / "cases.json"
    snapshot.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    ok = True
    for viewport in viewports:
        destination = args.out / viewport
        destination.mkdir()
        try:
            for success in capture_viewport(args, viewport, destination, snapshot):
                ok = success and ok
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            print(f"{viewport} capture failed. {error}", file=sys.stderr)
            ok = False

    review = args.review
    if not review:
        scoring = subprocess.run([sys.executable, str(ROOT / "scripts/ui_pixels_review.py"), "--out", str(args.out)])
        if scoring.returncode == 0:
            review = args.out / "usability.json"
        else:
            ok = False
    report = [sys.executable, str(ROOT / "scripts/ui_pixels_report.py"), "--cases", str(snapshot), "--out", str(args.out)]
    for viewport in viewports:
        report.extend(("--viewport", viewport))
    if review:
        report.extend(("--review", str(review)))
    if args.baseline:
        report.extend(("--baseline", str(args.baseline)))
    if args.require_counterparts:
        report.append("--require-counterparts")
    elif not args.report_only:
        report.append("--strict")
    result = subprocess.run(report)
    return result.returncode or int(not ok)


if __name__ == "__main__":
    sys.exit(main())
