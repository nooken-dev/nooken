"""Boot the Moon walkthrough and the Web trial in Chromium, then exercise F8."""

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


def verify_island(page):
    """Check the four paintings, the fold and the on-demand film."""
    result = page.evaluate("""(async () => {
      if (document.readyState !== 'complete') await new Promise(resolve => addEventListener('load', resolve));
      await document.fonts.ready;
      const hero = document.querySelector('.hero');
      const picker = document.querySelector('.weather');
      const initial = picker?.querySelector('button[aria-pressed=true]');
      if (!initial || picker.hidden) return 'Missing island weather controls';
      const toggle = picker.querySelector('summary');
      if (picker.open || toggle.querySelectorAll('svg').length !== 1) return 'Expected one weather icon';
      const paintings = new Set();
      for (const [mode, theme] of Object.entries({light:'light', dark:'dark', rain:'dark', snow:'light'})) {
        toggle.click();
        if (!picker.open) return 'Weather dropdown did not open';
        const option = picker.querySelector('button[value=' + mode + ']');
        option.click();
        const {weather, theme:palette} = document.documentElement.dataset;
        if (picker.open || option.getAttribute('aria-pressed') !== 'true' ||
            weather !== mode || palette !== theme) return 'Wrong island appearance for ' + mode;
        paintings.add(getComputedStyle(hero).backgroundImage);
      }
      // This runner already needs WebGL2 for the Moon. Catch a broken shader
      // even if the static painting still looks correct.
      const effects = hero.querySelector('.island-effects');
      if (matchMedia('(prefers-reduced-motion: no-preference)').matches) {
        const deadline = performance.now() + 6000;
        while (effects.hidden && performance.now() < deadline)
          await new Promise(resolve => requestAnimationFrame(resolve));
        const gl = effects.getContext('webgl2');
        if (effects.hidden || !gl?.getParameter(gl.CURRENT_PROGRAM) || gl.getError() !== gl.NO_ERROR)
          return 'Island shader did not start';
      }
      toggle.click();
      initial.click();
      if (paintings.size !== 4 || paintings.has('none')) return 'Missing weather painting';
      const box = hero.getBoundingClientRect();
      const moon = document.querySelector('.lunar').getBoundingClientRect();
      if (Math.abs(box.height - innerHeight) > 1 || Math.abs(moon.top - box.bottom) > 1)
        return 'The hero must fill the window and lead directly into the Moon';
      const painting = hero.querySelector('.island-painting').getBoundingClientRect();
      const portrait = matchMedia('(max-aspect-ratio: 9/10)').matches;
      const cap = painting.bottom - painting.height * (portrait ? .285 : .38);
      const actions = hero.querySelector('.hero-actions').getBoundingClientRect();
      if (actions.bottom > cap) return 'Hero controls cover the desk at ' + innerWidth + 'px';
      const film = hero.querySelector('[data-film]');
      const trigger = hero.querySelector('[data-watch]');
      const viewer = document.querySelector('[data-viewer]');
      if (film.getClientRects().length || !trigger?.getClientRects().length)
        return 'Expected a visible film link and a hidden player';
      trigger.click();
      if (!viewer.open || !viewer.contains(film)) return 'Film did not open in the viewer';
      const closed = new Promise(resolve => viewer.addEventListener('close', resolve, {once:true}));
      viewer.close();
      await closed;
      if (!film.paused || !hero.contains(film) || document.activeElement !== trigger)
        return 'Closing the film should pause playback and return focus';
      return 'ready';
    })()""")
    if result != "ready":
        raise RuntimeError(result)


def verify_landing(page):
    """Keep the film and Moon together and check both sets of platform links."""
    verify_island(page)
    if not page.evaluate("""!!document.querySelector('.hero video[data-film]') &&
                             !!document.querySelector('.hero + .lunar > #tour:first-child')"""):
        raise RuntimeError("The hero film must lead directly into the Moon walkthrough.")
    links = page.evaluate("""(() => {
      const menu = document.querySelector('.hero .downloads');
      menu.querySelector('summary').click();
      const read = selector => [...document.querySelectorAll(selector)].map(link => ({
        url:link.getAttribute('href'), download:link.hasAttribute('download')
      }));
      const hero = menu.open ? read('.hero .downloads a') : [];
      menu.open = false;
      return {hero, section:read('#try a')};
    })()""")
    expected = [
        {"url": "/guides/linux/", "download": False},
        {"url": "/trial/mac/Landside-Trial.zip", "download": True},
        {"url": "/trial/windows/Landside-Trial.exe", "download": True},
        {"url": "/play/", "download": False},
    ]
    for source, destinations in links.items():
        if destinations != expected:
            raise RuntimeError(f"Unexpected links in download {source}: {destinations}")


def verify_moon(page):
    """Require a live first frame in the full build, where the trial supplies the engine."""
    page.call("Emulation.setEmulatedMedia", features=[
        {"name": "prefers-reduced-motion", "value": "no-preference"},
    ])
    result = page.evaluate("""new Promise(resolve => {
      const tour = document.getElementById('tour');
      const canvas = tour?.querySelector('canvas[data-player]');
      if (!canvas) return resolve('Missing Moon export');
      tour.scrollIntoView({behavior:'instant', block:'start'});
      const deadline = performance.now() + 90000;
      function check() {
        if (canvas.hasAttribute('data-ready') && !canvas.hidden &&
            !tour.querySelector('[data-orbit]').hidden) return resolve('ready');
        if (performance.now() > deadline) return resolve('Moon did not start: ' + window.trialConsole.join(' '));
        setTimeout(check, 100);
      }
      check();
    })""")
    if result != "ready":
        raise RuntimeError(result)
    transition = page.evaluate("""new Promise(resolve => {
      const selectors = ['.launcher', '.app-layer', '.build-tray', '.agent-result'];
      const visible = [];
      const observers = selectors.map(selector => {
        const panel = document.querySelector(selector);
        const changes = new MutationObserver(() => { if (!panel.hidden) visible.push(selector); });
        changes.observe(panel, {attributes:true, attributeFilter:['hidden']});
        return changes;
      });
      const play = document.querySelector('[data-play]');
      const chapter = document.querySelector('[data-chapter="2"]');
      const start = performance.now();
      chapter.click();
      // Wait for the bounded camera move and the fox's spell to finish.
      // Software WebGL on CI can take longer than a hardware browser.
      function check() {
        const elapsed = performance.now() - start;
        const running = play.dataset.state === 'pause';
        if (running && elapsed < 60000) return requestAnimationFrame(check);
        observers.forEach(observer => observer.disconnect());
        resolve({visible, elapsed, finished: !running && chapter.getAttribute('aria-pressed') === 'true'});
      }
      requestAnimationFrame(check);
    })""")
    if not transition["finished"] or transition["elapsed"] < 1120 or transition["visible"] != [".agent-result"]:
        raise RuntimeError(f"Expected a smooth move to Return without intermediate panels: {transition}")


def verify_touch_scroll(page, desktop_viewport):
    width, height = 390, 844
    page.call("Emulation.setDeviceMetricsOverride", width=width, height=height,
              deviceScaleFactor=1, mobile=True)
    page.call("Emulation.setTouchEmulationEnabled", enabled=True, maxTouchPoints=1)
    try:
        verify_island(page)
        initial = page.evaluate("""new Promise(resolve => {
          const tour = document.getElementById('tour');
          const deadline = performance.now() + 6000;
          function check() {
            if (tour?.classList.contains('is-rest')) {
              tour.scrollIntoView({block:'start', behavior:'instant'});
              return requestAnimationFrame(() => resolve(scrollY));
            }
            if (performance.now() > deadline) return resolve(null);
            requestAnimationFrame(check);
          }
          check();
        })""")
        if initial is None:
            raise RuntimeError("The Moon walkthrough did not enter the page flow for touch input.")
        point = {"x": 112, "y": 426}
        page.call("Input.dispatchTouchEvent", type="touchStart", touchPoints=[point])
        for step in range(1, 11):
            point = {"x": 112 - step, "y": 426 - step * 24}
            page.call("Input.dispatchTouchEvent", type="touchMove", touchPoints=[point])
        # End the drag without starting a fling that carries over to the desktop tour.
        page.call("Input.dispatchTouchEvent", type="touchCancel", touchPoints=[])
        scroll = page.evaluate(f"""new Promise(resolve => {{
          const deadline = performance.now() + 1600;
          function check() {{
            if (scrollY > {initial} + 110 || performance.now() > deadline) return resolve(scrollY);
            requestAnimationFrame(check);
          }}
          check();
        }})""")
        if scroll < initial + 110:
            raise RuntimeError(f"A vertical swipe over the Moon moved the page only {scroll - initial:.0f}px.")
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
                verify_landing(page)
                verify_touch_scroll(page, viewport)
                verify_moon(page)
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
    print("Touch scrolling and live Moon rendering passed. The Web trial showed the Linux notice after F8.")


if __name__ == "__main__":
    main()
