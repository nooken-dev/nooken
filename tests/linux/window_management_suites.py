#!/usr/bin/env python3
"""Exercise desktop input, layouts and live clients on a staged Linux build.

Each suite uses the current checkout's test script and a new offline browser
profile, application directory, session bus and island. Only logs, requested
screenshots and test results survive the session. A failed suite never
prevents the others running.
"""

import argparse
from contextlib import ExitStack
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

from window_displays import private_outputs
from window_management import backend, digest, environment, run_game


TESTS = Path(__file__).resolve().parents[1]
GEOMETRY = {
    "desktop_geometry_test": "QA",
    "window_layout_test": "Window layout",
    "dwindle_test": "Dwindle",
    "spatial_gesture_test": "QA",
}
HEADSET_SUITES = ("visor_test", "screen_layout_test")
DESKTOP_SUITES = (
    "battery_saver_test", "crew_cast_test", "sound_sources_test", "visitor_door_test",
    "worker_attention_test", "worker_jobs_test", "worker_routes_test",
)
SUITES = ("layout_window_test", "desktop_geometry_test", "window_layout_test", "dwindle_test", "desktop_shortcuts",
          "niri_layout_test", "managed_windows", *HEADSET_SUITES, "spatial_gesture_test")


# The launcher creates session bus services and per-app fixtures. Reuse it so
# these tests exercise the same entry points as a developer's single-suite run.
APPLICATIONS = {
    "keybindings": "keybindings_test",
    "focus": "work_focus_test",
    "files": "file_picker_test",
    "launcher": "launcher_instances",
    "workspace": "linux_workspace",
    "cursor": "pointer_test",
    "surfaces": "surfaces_test",
    "app-drop": "app_drop_test",
    "profiles": "computer_profiles",
    "interapp": "interapp_test",
    "apps": "installed_apps",
    "share": "screen_share_test",
    "pacing": "app_pacing",
    "typing-chrome": "typing_test",
    "typing-firefox": "typing_test",
    "desktop-load": "desktop_load",
}

# These cases require the optional native glyph probe in a QA build.
TYPING_BROWSERS = {"typing-chrome": "chrome", "typing-firefox": "firefox", "desktop-load": "chrome"}


BROWSER = ("bin/puffin-firefox", "opt/puffin-firefox")


def link_packages(home, packages):
    """Expose only installed launchers and their binaries in the scratch home."""
    for package in packages:
        relative = Path(".local") / package
        source = Path.home() / relative
        if source.exists():
            target = home / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.symlink_to(source, target_is_directory=source.is_dir())


def application_suite(suite, options, env, log):
    """Use the player launcher with a new session bus and no signed-in agents."""
    home = Path(env["HOME"])
    link_packages(home, (*BROWSER, "opt/puffin/foot"))
    if suite in ("workspace", "profiles"):
        link_packages(home, ("bin/puffin-t3",))
    driver = Path.home() / ".cache/puffin/dzn"
    if env.get("NOOKEN_DOZEN") == "1" and driver.is_dir():
        cache = Path(env["XDG_CACHE_HOME"]) / "puffin"
        cache.mkdir(exist_ok=True)
        (cache / "dzn").symlink_to(driver, target_is_directory=True)
    env.update(
        GODOT=str(options.godot), NOOKEN_PLAYER_BUILD=str(options.build), NOOKEN_PLAYER_PREPARED="1",
        NOOKEN_STAGE_QA="1", NOOKEN_SOURCE_PROJECT=env["NOOKEN_PROJECT"], NOOKEN_T3_EVENTS="0",
        NOOKEN_CODEX_EVENTS="0", NOOKEN_OPENCODE_EVENTS="0",
        PATH=f"{home}/.local/bin:/usr/local/bin:/usr/bin:/bin",
    )
    if suite in TYPING_BROWSERS:
        env["NOOKEN_TYPING_BROWSER"] = TYPING_BROWSERS[suite]
        if suite.startswith("typing-"):
            suite = "typing"
    if suite == "pacing":
        env["NOOKEN_PACING_SECONDS"] = "3"
        # Direct presentation needs the WSLg Dozen bridge. Native Linux
        # exercises the texture path with the same scrolling fixture.
        if env.get("NOOKEN_WSLG") == env.get("NOOKEN_DOZEN") == "1":
            env.update(NOOKEN_PACING_CHECK="1", NOOKEN_DIRECT_WAYLAND="1")
    with Path(env["NOOKEN_GAME_CONFIG"]).open("a") as config:
        config.write('tutorial_enabled = false\n[desktop.layout]\ndefault_browser = "firefox"\n')
    launcher = TESTS.parent / "scripts/launch/linux.sh"
    return run_game(["dbus-run-session", "--", "bash", launcher, "--test-" + suite], env, log, timeout=360)


def browser_fixture(workspace):
    """Expose the installed player browser to the scratch HOME, without any user profile."""
    sys.path.insert(0, str(TESTS / "linux/compositor"))
    try:
        from test_browser import FOCUSED_SCROLL_PAGE, PAGE, PREFS
    finally:
        sys.path.pop(0)
    launcher = Path.home() / ".local/bin/puffin-firefox"
    if not launcher.is_file() or not os.access(launcher, os.X_OK):
        raise RuntimeError("Install the player Firefox launcher with platform/linux/install-browser.sh")
    link_packages(workspace / "home", BROWSER)
    page = workspace / "page.html"
    page.write_text(PAGE)
    (workspace / "second.html").write_text(FOCUSED_SCROLL_PAGE)
    (workspace / "firefox/user.js").write_text(
        PREFS + '\nuser_pref("browser.startup.page", 1);\n'
        f'user_pref("browser.startup.homepage", "{page.as_uri()}");\n'
    )


def exercise(suite, script, options, compositor, log):
    """Run a complete suite with private clients and its own session bus."""
    command = ["dbus-run-session", "--", options.godot, "--path", options.build / "island", "--audio-driver", "Dummy"]
    if options.verbose:
        command.append("--verbose")
    if suite in GEOMETRY:
        command.append("--headless")
        summary = " failures 0"
    else:
        command += [
            "--display-driver", "wayland", "--rendering-method", "forward_plus",
            "--rendering-driver", "vulkan", "--resolution", options.resolution,
        ]
        if options.fullscreen:
            command.append("--fullscreen")
        summary = " issues 0"
    command += ["--script", script]
    if options.reference and suite in GEOMETRY:
        command += ["--", "--reference"]
    elif suite == "layout_window_test":
        command += ["--", "--native"]
    with tempfile.TemporaryDirectory(prefix="workspace.", dir="/tmp") as directory, ExitStack() as services:
        workspace = Path(directory)
        display = None
        if options.private or suite in APPLICATIONS:
            # A fresh seat isolates real keyboard focus, nested clients and screen sharing.
            seat = workspace / "seat"
            seat.mkdir(mode=0o700)
            logs = log.parent / suite
            logs.mkdir(exist_ok=True)
            # Mixed load places two browsers side by side and the editor below.
            output = (1920, 1080, 0) if suite in TYPING_BROWSERS else (1600, 960, 0)
            display, _, _ = services.enter_context(private_outputs(
                seat, logs, drm_device=options.drm_device, layout={"HEADLESS-1": output},
            ))
        session = environment(workspace, compositor, options.godot, "normal", display=display)
        session["NOOKEN_VERIFY_AGENTS"] = "0"
        if suite in APPLICATIONS:
            return application_suite(suite, options, session, log)
        if suite in ("desktop_shortcuts", "managed_windows", *HEADSET_SUITES):
            browser_fixture(workspace)
            # The offline document lives in the isolated Firefox profile, irrespective
            # of the machine's desktop browser or installed search providers.
            with (workspace / "game.local.toml").open("a") as config:
                config.write('[desktop.layout]\ndefault_browser = "firefox"\n')
        if suite == "desktop_shortcuts":
            # The first gesture targets the Launcher itself, independent of which
            # coding assistant a player chooses for their normal Wayland HUD.
            with (workspace / "game.local.toml").open("a") as config:
                config.write('[preferences.hud_shortcuts]\nbottom_wayland = ["browser", "launcher", "build"]\n')
                if not options.reference and session.get("NOOKEN_WSLG") != "1":
                    config.write(f'[desktop.screenshots]\nfolder = "{workspace}/captures"\n')
                    command.extend(["--", "--screenshot-paste"])
        elif suite == "managed_windows" or suite in HEADSET_SUITES:
            # The headset action and title drag live in the painted title bar.
            # Keep the stock radius for the corner mask checks.
            with (workspace / "game.local.toml").open("a") as config:
                config.write("[desktop.windows]\nshow_title_bar = true\n")
        try:
            return run_game(command, session, log, timeout=300, expected_summary=summary)
        finally:
            # Keep only the game viewport captures written by shot(). No app profile
            # or host desktop image is part of the report, even on failure.
            if options.screenshots:
                for image in sorted(workspace.glob("*.png")):
                    if image.is_file() and not image.is_symlink():
                        captures = log.parent / suite
                        captures.mkdir(exist_ok=True)
                        shutil.copyfile(image, captures / image.name)


def counts(suite, transcript):
    """Preserve completed check counts even when the suite reports a regression."""
    title = GEOMETRY.get(suite, "QA")
    label = "failures" if suite in GEOMETRY else "issues"
    results = re.findall(rf"^{title} checks ([1-9]\d*) {label} (\d+)$", transcript, re.MULTILINE)
    # Key bindings must persist across a complete second engine invocation.
    if len(results) != (2 if suite == "keybindings" else 1):
        return {}
    return {"checks": sum(int(count) for count, _ in results), "issues": sum(int(issues) for _, issues in results)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, required=True, help="Linux --prepare output with NOOKEN_STAGE_QA=1")
    parser.add_argument("--godot", type=Path, required=True, help="Godot 4.8 debug-capable engine")
    parser.add_argument("--out", type=Path, required=True, help="New directory for logs and results.json")
    parser.add_argument("--screenshots", action="store_true", help="Retain game viewport PNGs from the disposable QA scene")
    parser.add_argument("--private", action="store_true", help="Start a fresh keyboard and headless Sway output per suite")
    parser.add_argument("--drm-device", type=Path, help="Use this render node for private Sway outputs with GLES2")
    parser.add_argument("--with-apps", action="store_true", help="Add Linux launcher and app workflows on private Sway seats")
    parser.add_argument("--suite", choices=(*SUITES, *DESKTOP_SUITES, *APPLICATIONS), action="append",
                        help="Repeat to select suites. Defaults to " + ", ".join(SUITES))
    parser.add_argument("--resolution", default="1600x960", help="Initial Wayland window size in pixels")
    parser.add_argument("--fullscreen", action="store_true", help="Request fullscreen from the host compositor")
    parser.add_argument("--verbose", action="store_true", help="Log Godot resource loading and shutdown diagnostics")
    parser.add_argument("--reference", action="store_true", help="Require the previous wlroots build")
    options = parser.parse_args()
    options.build = options.build.resolve(strict=True)
    options.godot = options.godot.resolve(strict=True)
    if not (options.build / "island/qa/desktop_shortcuts.gd").is_file():
        parser.error("Prepare the project with NOOKEN_STAGE_QA=1")
    compositor = (options.build / "compositor/libnooken_wayland.so").resolve(strict=True)
    bridge = (options.build / "island/bin/libgameos_bridge.so").resolve(strict=True)
    report = {
        "backend": backend(compositor, options.reference),
        "sha256": {"bridge": digest(bridge), "compositor": digest(compositor), "godot": digest(options.godot)},
        "suites": {},
    }
    options.out.mkdir(parents=True)
    failed = []
    requested = list(options.suite or SUITES)
    if options.with_apps:
        requested.extend(DESKTOP_SUITES)
        # The launcher explicitly requires a native Linux desktop for the key editor.
        wslg = Path("/dev/dxg").exists() and Path("/mnt/wslg").is_dir()
        requested.extend(name for name in APPLICATIONS
                         if name not in TYPING_BROWSERS and (name != "keybindings" or not wslg))
    for suite in dict.fromkeys(requested):
        started = time.monotonic()
        log = options.out / f"{suite}.log"
        script = TESTS / "game" / f"{APPLICATIONS.get(suite, suite)}.gd"
        result = {}
        try:
            result["script_sha256"] = digest(script)
            if suite in APPLICATIONS and digest(options.build / "island/qa" / script.name) != result["script_sha256"]:
                raise RuntimeError(f"Run --prepare again to stage {script.name}")
            result.update(counts(suite, exercise(suite, script, options, compositor, log)))
            if result.get("issues") != 0:
                raise RuntimeError(f"No successful QA result in {log}")
        except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
            if log.is_file():
                result.update(counts(suite, log.read_text(errors="replace")))
            result["passed"] = False
            failed.append(suite)
            print(f"{suite} failed. {error}", file=sys.stderr, flush=True)
        else:
            result["passed"] = True
            print(f"{suite} passed {result['checks']} checks", flush=True)
        result["seconds"] = round(time.monotonic() - started, 3)
        report["suites"][suite] = result
        (options.out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    if failed:
        raise SystemExit(f"Failed suites {', '.join(failed)}. See {options.out}")


if __name__ == "__main__":
    main()
