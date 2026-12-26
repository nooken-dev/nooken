"""Exercise the coastal desktop and the Web trial in Chromium, then exercise F8."""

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


def verify_coast(page):
    """Exercise the desk handoff and require a live frame from the Web export."""
    page.call("Emulation.setEmulatedMedia", features=[
        {"name": "prefers-reduced-motion", "value": "no-preference"},
    ])
    result = page.evaluate("""(async () => {
      const root = document.getElementById('layouts');
      const canvas = root?.querySelector('canvas[data-player]');
      if (!canvas) return 'Missing coastal export';
      const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
      root.scrollIntoView({behavior:'instant', block:'center'});
      root.querySelector('[data-mode=floating]').click();
      const pane = root.querySelector('.pane');
      pane.querySelector('button').dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight', bubbles:true}));
      await wait(600);
      const atDesk = pane.style.left;
      const run = root.querySelector('[data-task]');
      const pause = root.querySelector('[data-pause]');
      const notice = root.querySelector('[data-result]');
      run.click();
      pause.click();
      if (!pause.hasAttribute('data-paused') || !root.querySelector('.room').inert)
        return 'Could not pause the task outside';
      pause.click();
      const deadline = performance.now() + 90000;
      while (notice.hidden || canvas.hidden || !canvas.hasAttribute('data-ready')) {
        if (performance.now() > deadline)
          return 'The coastal desktop did not start: ' + globalThis.trialConsole.join(' ');
        await wait(100);
      }
      const orbit = root.querySelector('[data-orbit]');
      if (orbit.hidden || !canvas.width || !canvas.height) return 'Missing live coastal view';
      // Software rendering in CI may take multiple seconds to present a
      // frame. Verify the projected 3D anchor as well as the DOM control.
      const monitor = root.querySelector('.monitor');
      const anchor = () => parseFloat(monitor.style.getPropertyValue('--panda-x'));
      const firstFrame = performance.now() + 15000;
      while (!Number.isFinite(anchor())) {
        if (performance.now() > firstFrame) return 'Missing live camera anchor';
        await wait(80);
      }
      const before = anchor();
      orbit.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight', bubbles:true}));
      const moved = performance.now() + 15000;
      while (Number(orbit.getAttribute('aria-valuenow')) < 1 || !(Math.abs(anchor() - before) > .1)) {
        if (performance.now() > moved) return 'The island camera did not move';
        await wait(80);
      }
      notice.click();
      if (root.dataset.phase !== 'returned' || root.querySelector('.room').inert ||
          pane.style.left !== atDesk || root.dataset.layout !== 'floating' ||
          root.querySelector('[data-returned]').hidden) return 'The notification lost the desk';
      return 'ready';
    })()""")
    if result != "ready":
        raise RuntimeError(result)


def verify_touch_scroll(page, desktop_viewport):
    width, height = 390, 844
    page.call("Emulation.setDeviceMetricsOverride", width=width, height=height,
              deviceScaleFactor=1, mobile=True)
    page.call("Emulation.setTouchEmulationEnabled", enabled=True, maxTouchPoints=1)
    try:
        initial = page.evaluate("""new Promise(resolve => {
          const monitor = document.querySelector('#layouts .monitor');
          const deadline = performance.now() + 6000;
          function check() {
            if (monitor && !monitor.querySelector('.pane-control').disabled) {
              const menu = document.querySelector('.menu');
              menu.open = true;
              const bounds = menu.querySelector('nav').getBoundingClientRect();
              menu.open = false;
              if (Math.abs(bounds.left) > 1 || Math.abs(bounds.right - innerWidth) > 1) {
                return resolve('menu');
              }
              monitor.scrollIntoView({block:'center', behavior:'instant'});
              return requestAnimationFrame(() => resolve(scrollY));
            }
            if (performance.now() > deadline) return resolve(null);
            requestAnimationFrame(check);
          }
          check();
        })""")
        if initial == "menu":
            raise RuntimeError("The mobile menu does not span the page.")
        if initial is None:
            raise RuntimeError("The mobile desktop did not initialize.")
        point = {"x": 112, "y": 426}
        page.call("Input.dispatchTouchEvent", type="touchStart", touchPoints=[point])
        for step in range(1, 11):
            point = {"x": 112 - step, "y": 426 - step * 24}
            page.call("Input.dispatchTouchEvent", type="touchMove", touchPoints=[point])
        page.call("Input.dispatchTouchEvent", type="touchEnd", touchPoints=[])
        scroll = page.evaluate(f"""new Promise(resolve => {{
          const deadline = performance.now() + 1600;
          function check() {{
            if (scrollY > {initial} + 110 || performance.now() > deadline) return resolve(scrollY);
            requestAnimationFrame(check);
          }}
          check();
        }})""")
        if scroll < initial + 110:
            raise RuntimeError(f"A vertical swipe over the desktop moved the page only {scroll - initial:.0f}px.")
    finally:
        page.call("Emulation.setTouchEmulationEnabled", enabled=False)
        page.call("Emulation.setDeviceMetricsOverride", width=desktop_viewport[0], height=desktop_viewport[1],
                  deviceScaleFactor=1, mobile=False)


def verify(site, executable, screenshot):
    viewport = (1280, 800)
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(StaticSite, directory=site)) as server:
        base = f"http://127.0.0.1:{server.server_port}"
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            for asset in ("windows/Landside-Trial.exe", "mac/Landside-Trial.zip", "web/island.pck", "web/island.wasm"):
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
                    {"url":"/trial/mac/Landside-Trial.zip","download":True},
                    {"url":"/trial/windows/Landside-Trial.exe","download":True},
                    {"url":"/play/","download":False},
                ]
                if links != expected:
                    raise RuntimeError(f"Unexpected trial links: {links}")
                verify_touch_scroll(page, viewport)
                verify_coast(page)
                navigation = page.call("Page.navigate", url=f"{base}/play/")
                if error := navigation.get("errorText"):
                    raise RuntimeError(f"Could not load the Web trial: {error}")
                wait_for_document(page, "/play/")
                started = page.evaluate("""new Promise(resolve => {
                  const deadline = performance.now() + 6000;
                  const frame = document.getElementById('trial-game');
                  const start = document.querySelector('[data-start-trial]');
                  if (!frame?.hidden || frame.hasAttribute('src') || !start) return resolve(false);
                  function check() {
                    if (start.hasAttribute('data-ready')) {
                      start.click();
                      return resolve(!frame.hidden && frame.hasAttribute('src'));
                    }
                    if (performance.now() > deadline) return resolve(false);
                    requestAnimationFrame(check);
                  }
                  check();
                })""")
                if not started:
                    raise RuntimeError("The Web trial did not wait for the visitor to start it.")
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
    print("Touch scrolling and the live coastal desktop passed. The Web trial showed the Linux notice after F8.")


if __name__ == "__main__":
    main()
