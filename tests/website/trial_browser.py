"""Boot the built Web trial in Chromium and exercise its real F8 shortcut."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from time import monotonic, sleep
from urllib.request import Request, urlopen

from scripts.ui_pixels_browser import Page, chromium, find_browser


class StaticSite(SimpleHTTPRequestHandler):
    def log_message(self, _format, *_args):
        pass


def wait_for_document(page, path):
    deadline = monotonic() + 15
    while monotonic() < deadline:
        try:
            if page.evaluate(f"location.pathname === {path!r} && document.readyState !== 'loading'"):
                return
        except RuntimeError as error:
            if "context" not in str(error).lower():
                raise
        sleep(.05)
    raise RuntimeError(f"The browser did not finish opening {path}.")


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
            with chromium(executable, viewport, response_timeout=240, loopback_http=True,
                          browser_args=("--enable-unsafe-swiftshader",)) as (cdp, _):
                target = cdp.call("Target.createTarget", url="about:blank")["targetId"]
                session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
                page = Page(cdp, session)
                page.call("Page.enable")
                page.call("Emulation.setDeviceMetricsOverride", width=viewport[0], height=viewport[1],
                          deviceScaleFactor=1, mobile=False)
                page.call("Page.addScriptToEvaluateOnNewDocument", source="""{
                  const log = window.trialConsole = [];
                  const record = message => {
                    log.push(String(message));
                    if (log.length > 60) log.shift();
                  };
                  for (const type of ['log', 'warn', 'error']) {
                    const print = console[type].bind(console);
                    console[type] = (...args) => { record(args.join(' ')); print(...args); };
                  }
                  addEventListener('error', event => record(event.message));
                  addEventListener('unhandledrejection', event => record(event.reason));
                }""")
                navigation = page.call("Page.navigate", url=base)
                if error := navigation.get("errorText"):
                    raise RuntimeError(f"Could not load the website: {error}")
                wait_for_document(page, "/")
                links = page.evaluate("""[...document.querySelectorAll('#try .pass a')].map(link => ({
                  url:link.getAttribute('href'),download:link.hasAttribute('download')
                }))""")
                expected = [
                    {"url":"/trial/mac/PuffinBay-Trial.zip","download":True},
                    {"url":"/trial/windows/PuffinBay-Trial.exe","download":True},
                    {"url":"/play/","download":False},
                ]
                if links != expected:
                    raise RuntimeError(f"Unexpected links in Try it first: {links}")
                navigation = page.call("Page.navigate", url=f"{base}/play/")
                if error := navigation.get("errorText"):
                    raise RuntimeError(f"Could not load the Web trial: {error}")
                wait_for_document(page, "/play/")
                startup = page.evaluate("""new Promise(resolve => {
                  const deadline = performance.now() + 210000;
                  let positioned = false;
                  function check() {
                    const frame = document.getElementById('trial-game');
                    if (frame && !positioned) {
                      frame.scrollIntoView({block:'center', behavior:'instant'});
                      positioned = true;
                    }
                    const game = frame?.contentWindow;
                    if (game?.puffinGameState?.ready) return resolve({ready:true});
                    const status = game?.document.querySelector('#status-notice');
                    if ((status?.checkVisibility() && status.innerText.trim()) || performance.now() > deadline) {
                      return resolve({ready:false, status:status?.innerText, url:frame?.src,
                        console:game?.trialConsole, resources:game?.performance.getEntriesByType('resource').map(
                          entry => ({file:entry.name, bytes:entry.decodedBodySize}))});
                    }
                    setTimeout(check, 125);
                  }
                  check();
                })""")
                if not startup["ready"]:
                    raise RuntimeError(f"The Godot island did not start: {startup}")
                state = page.evaluate("document.getElementById('trial-game').contentWindow.puffinGameState")
                if state["scene"] != "res://world.tscn" or state["renderer"] != "gl_compatibility":
                    raise RuntimeError(f"Unexpected scene or renderer: {state}")
                page.evaluate("""(() => {
                  const game = document.getElementById('trial-game');
                  game.contentWindow.focus();
                  game.contentDocument.querySelector('canvas').focus();
                })()""")
                for event in ("rawKeyDown", "keyUp"):
                    page.call("Input.dispatchKeyEvent", type=event, key="F8", code="F8", windowsVirtualKeyCode=119)
                notice = page.evaluate("""new Promise(resolve => {
                  const start = performance.now();
                  function check() {
                    const notice = document.getElementById('trial-game').contentWindow.puffinGameState?.trial_notice;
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
