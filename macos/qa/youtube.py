#!/usr/bin/env python3
"""Exercise the YouTube watch page in a fresh, local copy of Google Chrome."""
import json
import os
from pathlib import Path
import select
import secrets
import subprocess
import sys
import tempfile
import time

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
VIDEO = "aqz-KE-bpKQ"


class Browser:
    def __init__(self, root):
        # Private pipes allow observation of this one temporary profile, with
        # no listening port, extension, or connection to an existing browser.
        send, self.tx = os.pipe()
        self.rx, receive = os.pipe()
        try:
            self.proc = subprocess.Popen([
                sys.executable, "-c",
                "import os,sys;os.dup2(int(sys.argv[1]),3,inheritable=True);"
                "os.dup2(int(sys.argv[2]),4,inheritable=True);os.execv(sys.argv[3],sys.argv[3:])",
                str(send), str(receive), CHROME, "--remote-debugging-pipe",
                "--user-data-dir=" + str(root / "profile"), "--no-first-run",
                "--no-default-browser-check", "--disable-sync", "--mute-audio",
                "--window-size=990,690", "--window-position=112,74", "--new-window",
                "https://www.youtube.com/watch?v=" + VIDEO,
            ], pass_fds=(send, receive), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        finally:
            os.close(send)
            os.close(receive)
        self.serial = 0
        self.buffer = b""
        self.session = None

    def rpc(self, method, **params):
        self.serial += 1
        request = {"method": method, "id": self.serial, "params": params}
        if self.session:
            request["sessionId"] = self.session
        os.write(self.tx, json.dumps(request).encode() + b"\0")
        end = time.monotonic() + 12
        while time.monotonic() < end:
            if b"\0" not in self.buffer:
                if not select.select([self.rx], [], [], 1)[0]:
                    continue
                part = os.read(self.rx, 65536)
                if not part:
                    raise RuntimeError("Chrome closed its test pipe")
                self.buffer += part
                continue
            record, self.buffer = self.buffer.split(b"\0", 1)
            msg = json.loads(record)
            if msg.get("id") == self.serial:
                if "error" in msg:
                    raise RuntimeError(msg["error"]["message"])
                return msg["result"]
        raise TimeoutError(method)

    def attach(self):
        for _ in range(60):
            tabs = self.rpc("Target.getTargets")["targetInfos"]
            tab = next((t for t in tabs if t["type"] == "page" and
                        t["url"].startswith("https://www.youtube.com/watch?v=" + VIDEO)), None)
            if tab:
                self.session = self.rpc("Target.attachToTarget", targetId=tab["targetId"],
                                        flatten=True)["sessionId"]
                return
            time.sleep(.25)
        raise RuntimeError("The isolated YouTube tab was unavailable")

    def evaluate(self, expression):
        data = self.rpc("Runtime.evaluate", expression=expression, returnByValue=True)
        if data.get("exceptionDetails"):
            raise RuntimeError(data["exceptionDetails"]["text"])
        return data["result"].get("value")

    def state(self):
        return self.evaluate("""(() => {
            const player = document.querySelector('#movie_player')
            const v = player?.querySelector('video')
            const rect = player?.querySelector('.ytp-settings-button')?.getBoundingClientRect()
            const bounds = player?.getBoundingClientRect()
            const panel = player?.querySelector('.ytp-settings-menu')
            return {
              host: location.hostname,
              video: player?.getVideoData?.()?.video_id, ad: !!player?.classList.contains('ad-showing'),
              state: player?.getPlayerState?.(), height: v?.videoHeight,
              time: v?.currentTime, frames: v?.getVideoPlaybackQuality().totalVideoFrames,
              paused: v?.paused, scroll: window.scrollY, visibility: document.visibilityState,
              width: innerWidth, inner: innerHeight, outer: outerHeight,
              center: bounds && [bounds.x + bounds.width/2, bounds.y + bounds.height/2],
              gear: rect && [rect.x + rect.width/2, rect.y + rect.height/2],
              settings: !!panel && panel.checkVisibility() && panel.getBoundingClientRect().height > 0,
              error: document.querySelector('.ytp-error-content-wrap, .ytp-error')?.innerText.slice(0, 115)
            }
        })()""")

    def close(self):
        try:
            if self.proc.poll() is None:
                self.session = None
                self.rpc("Browser.close")
        except (OSError, RuntimeError):
            pass
        finally:
            os.close(self.rx)
            os.close(self.tx)
        try:
            self.proc.wait(timeout=6)
        except subprocess.TimeoutExpired:
            self.proc.terminate()
            self.proc.wait(timeout=5)


def check(browser, root, app):
    browser.attach()
    deadline = time.monotonic() + 45
    start = None
    while time.monotonic() < deadline:
        state = browser.state()
        if (state.get("video") == VIDEO and state.get("height") and state.get("gear")
                and not state["ad"] and not state.get("error") and state["scroll"] == 0):
            # Give YouTube time to settle the initial responsive layout.
            if start and time.monotonic() - start > 8:
                break
            start = start or time.monotonic()
        else:
            start = None
        time.sleep(.25)
    else:
        raise RuntimeError("YouTube player unavailable: " + str(state))

    def point(name):
        x, y = state[name]
        return [str(x / state["width"]), str(1 - (state["inner"] - y) / state["outer"])]

    print("Ready", state, flush=True)
    # Match only our page, including when personal Chrome windows are open.
    # Changing the tab title for discovery is the only page write. All player
    # and scroll actions must arrive from the game.
    token = "".join(secrets.choice("il1tjf") for _ in range(36))
    label = "Puffin Bay Window Check " + token
    title = browser.evaluate("document.title")
    browser.evaluate("document.title = " + json.dumps(label))
    log = root / "check.log"
    run = subprocess.Popen(["open", "-n", "-W", str(app), "--args", "--windowed",
                            "--resolution", "1600x960", "--log-file", str(log), "--",
                            "--verify-mac-window", "--youtube-fixture", str(browser.proc.pid), token,
                            *point("center"), *point("gear"), "paused" if state["paused"] else "playing"])
    samples = []
    begin = time.monotonic()
    prev = None
    while run.poll() is None:
        elapsed = time.monotonic() - begin
        if elapsed > 65:
            raise TimeoutError("Game window test stalled")
        if title and elapsed > 8:
            browser.evaluate("if(document.title === " + json.dumps(label) +
                             ") document.title = " + json.dumps(title))
            title = None
        state = browser.state()
        if state.get("host") != "www.youtube.com":
            raise RuntimeError("Left the test site")
        samples.append(state)
        summary = (state.get("state"), state.get("settings"), state.get("scroll"), int(elapsed))
        if summary != prev:
            print("%5.2fs" % elapsed, "video", state.get("video"), "time", round(state.get("time", 0), 2),
                  "frames", state.get("frames"), "menu", state["settings"], "scroll", state["scroll"],
                  "ad", state["ad"], flush=True)
            prev = summary
        time.sleep(.1)

    text = log.read_text() if log.is_file() else ""
    print(text)
    if run.returncode or "Mac check 11  []" not in text:
        raise RuntimeError("Game diagnostic failed")
    playing = [s for s in samples if s.get("video") == VIDEO and not s["ad"] and s.get("state") == 1]
    if (len(playing) < 2 or playing[-1]["time"] - playing[0]["time"] < 4
            or playing[-1]["frames"] - playing[0]["frames"] < 60):
        raise RuntimeError("The selected YouTube video did not advance")
    transitions = []
    for item in playing:
        current = item["settings"]
        if not transitions or current != transitions[-1]:
            transitions.append(current)
    if transitions != [False, True, False]:
        raise RuntimeError("The YouTube settings menu did not open and close")
    offsets = []
    for item in samples:
        pos = item["scroll"]
        if not offsets:
            if pos <= 2:
                offsets.append(pos)
        elif len(offsets) % 2 == 1:
            if pos >= 80:
                offsets.append(pos)
        elif pos <= 2:
            offsets.append(pos)
        else:
            offsets[-1] = max(offsets[-1], pos)
    if len(offsets) != 5 or offsets[1] < 250 or offsets[3] < 120:
        raise RuntimeError("Both scroll directions were not observed for each input: " + str(offsets))
    print("PASS YouTube playback, Settings open/close, trackpad and wheel offsets", offsets)


if __name__ == "__main__":
    app = Path.home() / "Applications/Puffin Bay Preview.app"
    subprocess.run(["codesign", "--verify", "--strict", "--deep", str(app)], check=True)
    if subprocess.run(["pgrep", "-x", "Puffin Bay Preview"], stdout=subprocess.DEVNULL).returncode != 1:
        raise SystemExit("Quit the preview before testing.")
    with tempfile.TemporaryDirectory(prefix="puffin-youtube-") as directory:
        stage = Path(directory).resolve()
        browser = Browser(stage)
        try:
            check(browser, stage, app)
        finally:
            browser.close()
