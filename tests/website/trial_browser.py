"""Boot the built Web trial in Chromium and exercise its real F8 shortcut."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.request import Request, urlopen

from scripts.ui_pixels_browser import Page, chromium, find_browser


class StaticSite(SimpleHTTPRequestHandler):
    def log_message(self, _format, *_args):
        pass


def verify(site, executable, screenshot):
    viewport = (1280, 800)
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticSite, directory=site)) as server:
        base = f"http://127.0.0.1:{server.server_port}"
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            for asset in ("windows/PuffinBay-Trial.exe", "mac/PuffinBay-Trial.zip", "web/island.pck", "web/island.wasm"):
                with urlopen(Request(f"{base}/trial/{asset}", method="HEAD"), timeout=10) as reply:
                    if int(reply.headers["Content-Length"]) < 1_000_000:
                        raise RuntimeError(f"The packaged trial file is incomplete: {asset}")
            with chromium(executable, viewport, response_timeout=150,
                          browser_args=("--no-proxy-server", "--enable-unsafe-swiftshader")) as (cdp, _):
                target = cdp.call("Target.createTarget", url="about:blank")["targetId"]
                session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
                page = Page(cdp, session)
                page.call("Page.enable")
                page.call("Emulation.setDeviceMetricsOverride", width=viewport[0], height=viewport[1],
                          deviceScaleFactor=1, mobile=False)
                page.call("Page.navigate", url=f"{base}/trial/web/island.html")
                page.evaluate("""new Promise((resolve, reject) => {
                  const deadline = performance.now() + 135000;
                  function check() {
                    if (window.puffinGameState?.ready) return resolve();
                    const status = document.querySelector('#status-notice');
                    if (status?.checkVisibility() && status.innerText.trim()) return reject(Error(status.innerText));
                    if (performance.now() > deadline) return reject(Error('The Godot island did not start'));
                    setTimeout(check, 125);
                  }
                  check();
                })""")
                state = page.evaluate("window.puffinGameState")
                if state["scene"] != "res://world.tscn" or state["renderer"] != "gl_compatibility":
                    raise RuntimeError(f"Unexpected scene or renderer: {state}")
                page.evaluate("document.querySelector('canvas').focus()")
                for event in ("rawKeyDown", "keyUp"):
                    page.call("Input.dispatchKeyEvent", type=event, key="F8", code="F8", windowsVirtualKeyCode=119)
                notice = page.evaluate("""new Promise(resolve => {
                  const start = performance.now();
                  function check() {
                    const notice = window.puffinGameState?.trial_notice;
                    if (notice || performance.now() - start > 10000) return resolve(notice || '');
                    setTimeout(check, 50);
                  }
                  check();
                })""")
                if notice != "For the full version, run on Linux.":
                    raise RuntimeError(f"F8 did not show the Linux notice: {notice!r}")
                if screenshot:
                    screenshot.parent.mkdir(parents=True, exist_ok=True)
                    screenshot.write_bytes(page.capture(viewport))
        finally:
            server.shutdown()
            worker.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("site", type=Path, help="Static site root containing trial/ assets")
    parser.add_argument("--browser", default=find_browser())
    parser.add_argument("--screenshot", type=Path)
    args = parser.parse_args()
    if not args.browser:
        parser.error("Install Chrome, Chromium or Edge or pass --browser.")
    verify(args.site.resolve(), args.browser, args.screenshot)
    print("Web trial booted the island and showed the Linux notice after F8.")


if __name__ == "__main__":
    main()
