#!/usr/bin/env python3
"""Capture the live game inside its offline Web export at physical pixel size."""

import argparse
from hashlib import file_digest
from io import BytesIO
import json
import math
from pathlib import Path
import re
import sys
import time
from urllib.parse import urlencode

if __package__:
    from .ui_pixels import APPEARANCES, DEFAULT_CASES, DEFAULT_VIEWPORTS, capture_appearances, read_cases
    from .ui_pixels_browser import Input, Page, Unavailable, chromium, find_browser, milliseconds, skip_reason
else:
    from ui_pixels import APPEARANCES, DEFAULT_CASES, DEFAULT_VIEWPORTS, capture_appearances, read_cases
    from ui_pixels_browser import Input, Page, Unavailable, chromium, find_browser, milliseconds, skip_reason


WAIT_FOR_GAME = """timeoutMs => new Promise((resolve, reject) => {
    const end = performance.now() + timeoutMs;
    const check = () => {
        const panel = document.querySelector('#live-game');
        const frame = panel?.querySelector('iframe');
        const state = window.puffinRuntimeState;
        if (panel?.dataset.status === 'error') reject(new Error(panel.dataset.error));
        else if (state?.ready) resolve({
            state, frame:[frame.clientWidth, frame.clientHeight], online:navigator.onLine,
            scale:devicePixelRatio, diagnostics:window.puffinRuntimeDiagnostics,
        });
        else if (performance.now() >= end) reject(new Error('The game UI did not become ready'));
        else setTimeout(check,70);
    };
    check();
})"""
PLATFORMS = ("omarchy", "portable")
PANELS = ("OptionsPage", "BuildCatalogWindow", "PropSearchWindow", "MenuHeader", "MenuRail", "Launcher", "AppLibrary", "WindowPreview")
# The native driver expresses wheel motion in units of 120 per notch. Godot
# Web turns DOM pixel wheel deltas into the same wheel factor at 0.03 per px.
NATIVE_WHEEL_NOTCH = 120
WEB_WHEEL_FACTOR_PER_PIXEL = 0.03


class GameInput(Input):
    """Resolve live game controls, then send Chromium's normal input events."""

    def _target(self, target, action):
        control = self.control(self.state(), target)
        if control is None:
            raise ValueError(f"Game control {target!r} is unavailable")
        if action in ("focus", "type"):
            self.prepare("focus", target)
            return
        # Keep the same on-screen target as the native pointer driver.
        if action not in ("scroll", "assert_visible") and not (action == "hover" and control.get("fully_visible")):
            control = self.control(self.prepare("reveal", target), target)
        rect = (control or {}).get("clipped_pixel_rect", [])
        if len(rect) != 4 or rect[2] <= 0 or rect[3] <= 0:
            raise ValueError(f"Game control {target!r} is outside the viewport")
        x, y, width, height = rect
        return x + width / 2, y + height / 2

    def command(self, *args):
        return self.page.run("(...parameters) => window.puffinRuntimeCommand(...parameters)", *args)

    def state(self):
        state = self.command("read")
        if not isinstance(state, dict) or not state.get("ready"):
            raise RuntimeError("The game did not expose its live capture state")
        return state

    def settle(self):
        self.page.evaluate("new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))")

    def wait_for_host(self, keys):
        pending = set(keys)
        if not pending:
            return
        missing = pending
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            missing = pending.difference(self.state().get("host_reads", []))
            if not missing:
                return
            time.sleep(0.05)
        raise ValueError(f"The desktop sample did not answer {', '.join(sorted(missing))}")

    def wait_for_window(self, *, closed):
        """Synchronize a single shortcut with both the sample client and the island HUD."""
        expected = ["launch", "frame", "close"] if closed else ["launch", "frame"]
        # A cold WebGL startup can block the first read across several seconds of paints.
        deadline = time.monotonic() + 45
        while True:
            state = self.state()
            events = state.get("window_events")
            if not isinstance(events, list) or events != expected[:len(events)]:
                raise ValueError(f"Unexpected window events {events!r}, expected {expected!r}")
            hud = self.control(state, "HudPockets")
            visible = bool(hud and hud.get("visible", True))
            if events == expected and visible == closed:
                return state
            if time.monotonic() >= deadline:
                raise ValueError(f"Timed out waiting for {expected!r}, saw {events!r} with HUD visible {visible}")
            self.settle()

    def activate_canvas(self, viewport):
        if self.command("focus_canvas") is not False:
            return
        center = (viewport[0] / 2, viewport[1] / 2)
        self._mouse("mouseMoved", center)
        self._mouse("mousePressed", center, "left", 1, clickCount=1)
        self._mouse("mouseReleased", center, "left", clickCount=1)
        self.settle()
        if self.command("focus_canvas") is False:
            raise RuntimeError("The browser did not activate the game canvas")

    def settled_layout(self, layout):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            state = self.state()
            frame = state.get("frame", {})
            if frame.get("layout") == layout and frame.get("stable"):
                return state
            time.sleep(0.08)
        raise ValueError(f"The {layout!r} window preview did not settle")

    def wait_for_open(self):
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            action = self.state().get("last_action", {})
            if action.get("action") == "open":
                if action.get("status") == "complete":
                    return
                if action.get("status") == "error":
                    raise ValueError(action["reason"])
            time.sleep(0.05)
        raise ValueError("The Pip sample did not open")

    def hud_width_phase(self, phase):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            state = self.state()
            frame = state.get("frame", {})
            if frame.get("mode") == "error":
                raise ValueError(frame["reason"])
            if frame.get("animation") == "menu_book_width":
                if phase == "settled" and frame.get("mode") == "settled":
                    return state
                if frame.get("mode") == "sampled" and frame.get("elapsed_ms") == phase:
                    return state
            time.sleep(0.02)
        raise ValueError("The Edit HUD width sample did not reach its declared phase")

    def prepare(self, action, name):
        self.command(action, name)
        # Like opening a route, this can require multiple browser frames.
        # A software-rendered capture can stall during a large gallery update.
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            self.settle()
            state = self.state()
            result = state.get("last_action", {})
            if result.get("action") != action or result.get("target") != name:
                continue
            if result.get("status") == "complete":
                return state
            if result.get("status") == "error":
                raise ValueError(result["reason"])
        raise ValueError(f"The game did not {action} {name!r}")

    def step(self, step):
        action = step["action"]
        if action in ("key", "type") and self.command("focus_canvas") is False:
            raise ValueError("The browser did not focus the game canvas")
        if action == "key":
            # Native key steps act on the current focus, including an open popup.
            step = {**step, "target": None, "value": step.get("key", step.get("value"))}
        elif action == "scroll":
            amount = step.get("amount", step.get("value", NATIVE_WHEEL_NOTCH))
            if type(amount) not in (int, float) or not math.isfinite(amount) or amount == 0:
                raise ValueError("Scroll requires a finite nonzero wheel delta.")
            step = {**step, "value": amount / (NATIVE_WHEEL_NOTCH * WEB_WHEEL_FACTOR_PER_PIXEL)}
        elif action == "type":
            value = step.get("value", step.get("text"))
            if not isinstance(value, str):
                raise ValueError("Type requires insertion text")
            if target := step.get("target"):
                self._target(target, "type")
            for character in value:
                self.page.call("Input.dispatchKeyEvent", type="keyDown", key=character, text=character)
                self.page.call("Input.dispatchKeyEvent", type="keyUp", key=character)
            time.sleep(milliseconds(step.get("ms", 0)))
            return
        super().step(step)

    @staticmethod
    def control(state, target):
        if target.startswith("text:"):
            text = target.removeprefix("text:")
            matches = [control for control in state["controls"]
                       if text in (control.get("text"), control.get("accessible_name"), control.get("semantic_text"))]
        else:
            matches = [control for control in state["controls"] if control["name"] == target]
        if len(matches) > 1:
            actionable = [control for control in matches if control.get("focusable", True)
                          and control.get("type", control.get("kind")) not in ("Label", "RichTextLabel")]
            if actionable:
                matches = actionable
        if len(matches) > 1:
            raise ValueError(f"Game control {target!r} is ambiguous")
        return matches[0] if matches else None

    def assert_state(self, state, assertion):
        target = assertion.get("target")
        control = self.control(state, target) if target else None
        for key, expected in assertion["expect"].items():
            if key == "args":
                actual = {name: state.get("args", {}).get(name) for name in expected}
            elif key == "visible":
                actual = bool(control and control.get("visible", True))
            else:
                actual = (control or {}).get(key, state.get(key))
            if actual != expected:
                raise ValueError(f"{target or 'Game'} {key} is {actual!r}, expected {expected!r}")


def check_window_feeds(png, feeds):
    """Inspect the composited screenshot. A populated viewport can still draw a blank tile."""
    try:
        from PIL import Image
    except ImportError as error:
        raise ValueError("Install Pillow to check the live window preview") from error

    with Image.open(BytesIO(png)) as image:
        for name in ("map", "camera"):
            rect = feeds.get(name, [])
            if len(rect) != 4:
                raise ValueError(f"Missing {name} tile bounds")
            x, y, width, height = rect
            # Omit borders, rounded corners and the resize handles around each client.
            left, top = round(x + width / 4), round(y + height / 4)
            right, bottom = round(x + width * 3 / 4), round(y + height * 3 / 4)
            if not (0 <= left < right <= image.width and 0 <= top < bottom <= image.height):
                raise ValueError(f"Invalid {name} tile bounds {rect}")
            if image.crop((left, top, right, bottom)).getcolors(1):
                raise ValueError(f"The island {name} tile is blank")


def capture_case(driver, case, viewport, appearance, output, routes):
    spec = case.get("native")
    identifier = case["id"]
    if reason := (spec or {}).get("skip_reason") or skip_reason(spec, "page"):
        return {"id": identifier, "status": "skipped", "reason": reason}
    if spec["page"] and spec["page"] not in routes:
        return {"id": identifier, "status": "skipped", "reason": "The Web game does not register this native route"}
    try:
        if driver.down:
            driver._mouse("mouseMoved", (-1, -1), buttons=1)
            driver._mouse("mouseReleased", (-1, -1), button="left", clickCount=1)
            driver.down = False
        else:
            driver._mouse("mouseMoved", (-1, -1))
        driver.pointer = None
        driver.command("reset")
        reset = driver.state().get("last_action", {})
        if reset.get("status") == "error":
            raise ValueError(reset["reason"])
        if case.get("web_window_sample"):
            driver.command("window_sample")
            result = driver.state().get("last_action", {})
            if result.get("action") != "window_sample" or result.get("status") != "complete":
                raise ValueError(result.get("reason", "The browser did not install the window sample"))
        if "update_state" in spec:
            update_state = spec["update_state"]
            if not isinstance(update_state, str):
                raise ValueError("The managed update fixture state must be a name")
            driver.command("update", update_state)
            result = driver.state().get("last_action", {})
            if result.get("action") != "update" or result.get("status") != "complete":
                raise ValueError(result.get("reason", "The Web update fixture did not apply"))
        lesson = spec.get("tutorial")
        if lesson:
            if not isinstance(lesson, str):
                raise ValueError("The tutorial lesson must be a name")
            driver.command("tutorial", lesson)
        args = spec.get("args", {})
        if spec["page"]:
            driver.command("open", spec["page"], json.dumps(args))
            if "sample_pip" in args:
                driver.wait_for_open()
        driver.wait_for_host(spec.get("host_wait", []))
        driver.step({"action": "wait", "ms": spec.get("settle_ms", 360)})
        state = driver.state()
        arrival = state.get("last_action", {})
        if arrival.get("action") == "open" and arrival.get("status") == "error":
            raise ValueError(arrival["reason"])
        mode = "quick_find" if spec["page"] == "launcher" else spec["page"]
        initial = spec.get("expected_initial_page", spec.get("expected_page", mode) if not spec.get("steps") else mode)
        if state["mode"] != initial:
            raise ValueError(f"The route opened {state['mode']!r}, expected {initial!r}")
        if lesson and state.get("tutorial") != {"active": True, "lesson": lesson.lower()}:
            raise ValueError(f"The Web game did not start tutorial lesson {lesson!r}")
        if "hud_width_phase" in spec:
            driver.command("hud_width", spec["hud_width_phase"])
            result = driver.state().get("last_action", {})
            if result.get("action") != "hud_width" or result.get("status") != "complete":
                raise ValueError(result.get("reason", "The Edit HUD width sample did not arm"))
        for step in spec.get("steps", []):
            driver.step(step)
            driver.wait_for_host(step.get("host_wait", []))
            driver.settle()
            if "expect" in step:
                state = driver.wait_for_window(closed=False) if case.get("web_window_sample") else driver.state()
                driver.assert_state(state, step)
        if spec.get("steps"):
            driver.step({"action": "wait", "ms": spec.get("settle_ms", 360)})
            state = driver.wait_for_window(closed=True) if case.get("web_window_sample") else driver.state()
        if "hud_width_phase" in spec:
            state = driver.hud_width_phase(spec["hud_width_phase"])
        expected_mode = spec.get("expected_page", mode)
        if state["mode"] != expected_mode:
            raise ValueError(f"Final game mode is {state['mode']!r}, expected {expected_mode!r}")
        if case.get("web_window_sample") and state.get("window_events") != ["launch", "frame", "close"]:
            raise ValueError(f"The game did not open, render and close the sample window: {state.get('window_events')}")
        for assertion in spec.get("assertions", []):
            driver.assert_state(state, assertion)
        if layout := spec.get("settled_layout"):
            state = driver.settled_layout(layout)
        driver.settle()
        if tuple(state["viewport"]) != viewport:
            raise ValueError(f"Game viewport is {state['viewport']}, expected {viewport}")
        if state["appearance"] != appearance:
            raise ValueError(f"Game appearance is {state['appearance']!r}, expected {appearance!r}")
        name = identifier + ".png"
        png = driver.page.capture(viewport)
        (output / name).write_bytes(png)
        if case.get("web_window_feeds"):
            check_window_feeds(png, state.get("frame", {}).get("feeds", {}))
        return {"id": identifier, "status": "captured", "path": name, "details": evidence(state, spec)}
    except (ValueError, RuntimeError, KeyError, Unavailable) as error:
        return {"id": identifier, "status": "error", "reason": str(error)}


def evidence(state, spec):
    controls = [{**control, "type": control["kind"]} if "type" not in control else control
                for control in state["controls"]]
    state = {**state, "controls": controls}
    targets = dict.fromkeys(list(PANELS) + spec.get("measure", []) + [step["target"] for step in
                           spec.get("steps", []) + spec.get("assertions", []) if step.get("target")])
    measurements = {}
    for target in targets:
        control = GameInput.control(state, target)
        if control:
            measurements[target] = control
    visible_controls = [control for control in controls if control["visible"] and
                        (control.get("focusable", True) or control.get("text") or control.get("accessible_name"))]
    focus = next((control["name"] for control in visible_controls if control.get("focused")), None)
    return {**state, "control_backend": "godot", "controls": measurements, "visible_controls": visible_controls, "focus": focus}


def capture(preview, browser, viewport, appearance, output, manifest, digest, platform="omarchy",
            response_timeout=120, env=None):
    output.mkdir(parents=True)
    with chromium(browser, viewport, response_timeout=response_timeout, env=env) as (cdp, _):
        target = cdp.call("Target.createTarget", url="about:blank")["targetId"]
        session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
        page = Page(cdp, session)
        page.call("Page.enable")
        page.call("Page.bringToFront")
        page.call("Network.enable")
        page.call("Network.emulateNetworkConditions", offline=True, latency=0, downloadThroughput=0, uploadThroughput=0)
        page.call("Emulation.setDeviceMetricsOverride", width=viewport[0], height=viewport[1],
                  deviceScaleFactor=1, mobile=False)
        sample_fps = manifest.get("sample_fps", 0)
        query = urlencode({"game": "1", "capture": "1", "appearance": appearance, "platform": platform,
                           "sample_fps": sample_fps})
        page.call("Page.navigate", url=preview.as_uri() + "?" + query)
        boot = page.run(WAIT_FOR_GAME, response_timeout * 1000)
        state = boot["state"]
        if state.get("platform", "portable") != platform:
            raise RuntimeError(f"The browser game did not start the {platform!r} fixture")
        if state.get("sample_fps", 0) != sample_fps:
            raise RuntimeError(f"The browser did not load the audit frame rate of {sample_fps} FPS")
        if any((tuple(state["viewport"]) != viewport, tuple(boot["frame"]) != viewport, boot["online"],
                boot["scale"] != 1, state["appearance"] != appearance,
                "#" + state["matte"][:6] != manifest["matte"].lower())):
            raise RuntimeError("The browser fixture size, appearance, matte or offline state disagrees")
        driver = GameInput(page)
        driver.activate_canvas(viewport)
        routes = set(state["registered_routes"])
        graphics = cdp.call("SystemInfo.getInfo").get("gpu", {}).get("auxAttributes", {})
        evidence = {
            "viewport": viewport, "appearance": appearance, "matte": manifest["matte"],
            "game_scene": state["scene"], "renderer": state["renderer"], "platform": platform,
            "sample_fps": sample_fps,
            "browser": cdp.call("Browser.getVersion")["product"], "preview_sha256": digest,
            "browser_graphics": graphics.get("glRenderer"),
            "inventory": {"routes": sorted(routes), "unpaired_routes": sorted(routes - {
                spec["page"] for case in manifest["cases"] if (spec := case.get("native")) and "page" in spec
            })},
            "cases": [capture_case(driver, case, viewport, appearance, output, routes) for case in manifest["cases"]],
        }
        evidence["diagnostics"] = page.evaluate("window.puffinRuntimeDiagnostics")
    (output / "results.json").write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    counts = {name: sum(row["status"] == name for row in evidence["cases"])
              for name in ("captured", "skipped", "error")}
    print(f"Game Web {viewport[0]}x{viewport[1]} {appearance} · {counts}", flush=True)
    for case in evidence["cases"]:
        if case["status"] == "error":
            print(f"  {case['id']} · {case['reason']}", flush=True)
    boundaries = {case["id"] for case in manifest["cases"] if case.get("boundary")}
    return not counts["error"] and all(row["status"] != "skipped" or row["id"] in boundaries for row in evidence["cases"])


def comparison_manifest(manifest, dimensions):
    cases = []
    for case in manifest["cases"]:
        entry = dict(case)
        native = entry.get("native")
        reason = (native or {}).get("skip_reason") or skip_reason(native, "page")
        if reason:
            entry["web"] = {"skip_reason": reason}
            entry.setdefault("boundary", reason)
        else:
            entry["web"] = {"route": native["page"], "fixture": "godot-web"}
            entry.pop("boundary", None)
        cases.append(entry)
    return {**manifest, "viewports": list(dimensions), "cases": cases, "guide_capture": "godot-web"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", type=Path, required=True, help="Offline guide with the Godot export embedded")
    parser.add_argument("--cases", type=Path, default=DEFAULT_CASES)
    parser.add_argument("--case", action="append", help="Limit to a case ID or glob")
    parser.add_argument("--viewport", action="append", default=[])
    parser.add_argument("--appearance", action="append", choices=APPEARANCES, default=[])
    parser.add_argument("--platform", choices=PLATFORMS, default="omarchy", help="Offline desktop fixture")
    parser.add_argument("--browser", default=find_browser())
    parser.add_argument("--timeout", type=int, default=120, help="Seconds allowed per browser response")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    dimensions = args.viewport or DEFAULT_VIEWPORTS
    if not args.browser or args.timeout < 1 or any(not re.fullmatch(r"[1-9]\d{2,3}x[1-9]\d{2,3}", item) for item in dimensions):
        parser.error("Select Chromium, use WIDTHxHEIGHT viewports, and set a positive timeout.")
    try:
        manifest = comparison_manifest(read_cases(args.cases, args.case), dimensions)
        appearances = tuple(dict.fromkeys(args.appearance)) if args.appearance else capture_appearances(manifest)
    except (OSError, KeyError, ValueError) as error:
        parser.error(str(error))
    manifest["appearances"] = list(appearances)
    preview = args.preview.resolve(strict=True)
    with preview.open("rb") as file:
        digest = file_digest(file, "sha256").hexdigest()
    args.out.mkdir(parents=True)
    (args.out / "cases.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    complete = True
    for size in dimensions:
        viewport = tuple(map(int, size.split("x")))
        for appearance in appearances:
            try:
                complete = capture(preview, args.browser, viewport, appearance,
                                   args.out / size / appearance / "guide", manifest, digest,
                                   args.platform, args.timeout) and complete
            except (OSError, RuntimeError, ValueError) as error:
                print(f"Game Web {size} {appearance} · {error}", file=sys.stderr)
                complete = False
    return not complete


if __name__ == "__main__":
    sys.exit(main())
