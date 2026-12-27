#!/usr/bin/env python3
"""Capture the offline preview at one device pixel per CSS pixel using Chromium.

Each case starts in a fresh browser context and opens its route through the preview's
hash navigation. Steps use a CSS selector in target and support click, right_click,
hover, press, release, focus, key, scroll, type, wait and assert_visible. Use value
for a key chord, insertion text or a wheel delta (number or {x, y}), and ms for
an optional delay after the step. An empty case list inventories the live routes.
Verify final state with web.expect (view, heading, visible and hidden selectors).
Use web.settled for selectors that identify the final frame of an animated state.
Edit HUD samples use native.hud_width_phase on both sides of a comparison.
"""

import argparse
import base64
import contextlib
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import tempfile
import time

if __package__:
    from .ui_preview import PREVIEW
else:
    from ui_preview import PREVIEW


DEFAULT_CLOCK = "2026-12-20T10:30:00+00:00"
MEASURE = (
    "#book", ".sheet", ".rail", "#heading", "#trail", "#content", "#content button",
    "#content input", ".hud-home", ".hud-corner", ".widget-column", ".inventory-row",
    ".app-dock", "dialog[open]", ".flyout:popover-open", "#control-tooltip:popover-open", "#notice",
)
PANELS = ("#book", ".sheet", "#content", "#world-hud", ".app-dock", "dialog[open]", ".flyout:popover-open")


def find_browser():
    candidates = ["google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "chrome", "msedge"]
    if os.name == "nt":
        for env in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA"):
            if env in os.environ:
                candidates.extend(str(Path(os.environ[env]) / exe) for exe in
                                  ("Google/Chrome/Application/chrome.exe", "Microsoft/Edge/Application/msedge.exe"))
    candidates.append("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    return next((shutil.which(exe) for exe in candidates if shutil.which(exe)), None)


class Unavailable(RuntimeError):
    """A requested preview route or state is absent in this fixture."""


class DevTools:
    """Serialized CDP commands over Chromium's disposable loopback WebSocket."""

    def __init__(self, stream, reader, path):
        self.stream, self.reader, self.message_id = stream, reader, 0
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        stream.sendall((
            f"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{stream.getpeername()[1]}\r\n"
            "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
            f"Sec-WebSocket-Key: {key}\r\n\r\n"
        ).encode("ascii"))
        status = reader.readline().split()
        headers = {}
        while line := reader.readline().strip():
            name, _, value = line.partition(b":")
            headers[name.lower()] = value.strip()
        accept = hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        if status[1:2] != [b"101"] or headers.get(b"sec-websocket-accept") != base64.b64encode(accept):
            raise RuntimeError("Chromium refused the DevTools WebSocket handshake")

    def _send(self, opcode, payload):
        length = len(payload)
        if length < 126:
            header = bytes((0x80 | opcode, 0x80 | length))
        elif length <= 65535:
            header = struct.pack("!BBH", 0x80 | opcode, 0xFE, length)
        else:
            header = struct.pack("!BBQ", 0x80 | opcode, 0xFF, length)
        mask = os.urandom(4)
        self.stream.sendall(header + mask + bytes(value ^ mask[i % 4] for i, value in enumerate(payload)))

    def _read(self, length):
        data = self.reader.read(length)
        if len(data) != length:
            raise EOFError("Chromium closed the DevTools connection")
        return data

    def _receive(self):
        chunks = []
        while True:
            first, second = self._read(2)
            opcode, length = first & 0x0F, second & 0x7F
            if second & 0x80:
                raise RuntimeError("Unexpected masked frame from Chromium")
            if length in (126, 127):
                length = int.from_bytes(self._read(2 if length == 126 else 8), "big")
            payload = self._read(length)
            if opcode == 8:
                raise EOFError("Chromium closed the DevTools connection")
            if opcode == 9:
                self._send(10, payload)
                continue
            if opcode == 10:
                continue
            if opcode not in (0, 1):
                raise RuntimeError(f"Unexpected DevTools WebSocket opcode {opcode}")
            chunks.append(payload)
            if first & 0x80:
                return json.loads(b"".join(chunks))

    def call(self, method, session=None, **params):
        self.message_id += 1
        command = {"id": self.message_id, "method": method, "params": params}
        if session:
            command["sessionId"] = session
        self._send(1, json.dumps(command).encode("utf8"))
        while (reply := self._receive()).get("id") != self.message_id:
            pass  # A serialized request can only be preceded by unsolicited events.
        if "error" in reply:
            raise RuntimeError(f"{method}: {reply['error']['message']}")
        return reply.get("result", {})


@contextlib.contextmanager
def chromium(executable, viewport, response_timeout=30, env=None, browser_args=(), loopback_http=False):
    resolver = "MAP * ~NOTFOUND, EXCLUDE 127.0.0.1" if loopback_http else "MAP * ~NOTFOUND"
    bypass = "127.0.0.1" if loopback_http else "<-loopback>"
    with tempfile.TemporaryDirectory(prefix="nooken-ui-pixels-") as directory:
        profile = Path(directory) / "profile"
        port_file = profile / "DevToolsActivePort"
        with tempfile.TemporaryFile() as log:
            process = subprocess.Popen([
                executable, "--headless=new", "--no-first-run", "--no-default-browser-check",
                "--disable-background-networking", "--disable-component-update", "--disable-extensions",
                "--disable-sync", f"--host-resolver-rules={resolver}", "--force-color-profile=srgb",
                "--proxy-server=http://127.0.0.1:9", f"--proxy-bypass-list={bypass}",
                "--mute-audio", "--remote-debugging-address=127.0.0.1", "--remote-debugging-port=0", *browser_args,
                f"--user-data-dir={profile}", f"--window-size={viewport[0]},{viewport[1]}", "about:blank",
            ], stdout=log, stderr=log, env=env, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            try:
                deadline = time.monotonic() + 20
                while process.poll() is None and time.monotonic() < deadline:
                    if port_file.is_file():
                        endpoint = port_file.read_text(encoding="ascii").splitlines()
                        if len(endpoint) == 2:
                            break
                    time.sleep(.05)
                else:
                    log.seek(0)
                    raise RuntimeError("Chromium did not start DevTools. " + log.read()[-1400:].decode("utf8", "replace"))
                with socket.create_connection(("127.0.0.1", int(endpoint[0])), timeout=30) as stream:
                    stream.settimeout(response_timeout)
                    with stream.makefile("rb") as reader:
                        cdp = DevTools(stream, reader, endpoint[1])
                        try:
                            yield cdp, Path(directory)
                        finally:
                            with contextlib.suppress(EOFError, OSError, RuntimeError):
                                cdp.call("Browser.close")
            finally:
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


# Keep the reference row's geometry because the HUD measures it when fitting widgets.
# Paint applies to the scenery and preview controls only. Route content and overlays
# continue to use the generated preview's own styling and transitions.
INIT = r"""(matte, time) => {
    const NativeDate = Date, interval = window.setInterval;
    window.Date = new Proxy(NativeDate, {
        apply: () => new NativeDate(time).toString(),
        construct: (base, args, type) => Reflect.construct(base, args.length ? args : [time], type),
        get: (base, key) => key === 'now' ? () => time : Reflect.get(base, key),
    });
    window.setInterval = (callback, ...args) => callback.name === 'advanceWatchSample'
        ? 0 : interval(callback, ...args);
    window.pixelAuditErrors = [];
    addEventListener('error', event => window.pixelAuditErrors.push(event.message));
    addEventListener('unhandledrejection', event => window.pixelAuditErrors.push(String(event.reason)));
    addEventListener('DOMContentLoaded', () => {
        document.documentElement.dataset.pixelAudit = '';
        const style = document.createElement('style');
        style.textContent = `html[data-pixel-audit] body { background: ${matte} !important; }
          html[data-pixel-audit] :is(#scene, #sky, #fx, #brand, #dock, #hints, .reference-row) {
              visibility: hidden !important;
          }`;
        document.head.append(style);
    }, {once: true});
}"""

REGISTRY = r"""(() => {
    const chapters = [...chapterIds, 'kitchen', 'motion-states'];
    return {registered: bay.ids, guide_routes: chapters, aliases: routeAliases,
            routes: [...new Set([...bay.ids, ...chapters, ...Object.keys(routeAliases)])].sort()};
})()"""

READY = r"""(async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].filter(image => image.checkVisibility())
        .map(image => image.decode().catch(() => {})));
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    return window.pixelAuditErrors;
})()"""

ENTRY = r"""async () => {
    const start = performance.now();
    const elements = [...document.querySelectorAll('#book:not([hidden]), #content, dialog[open], ' +
        '#world-hud:not([hidden]) :is(.hud-home,.hud-corner,.inventory-row,.widget-column,.app-dock)')];
    const playing = elements.flatMap(el => el.getAnimations()).filter(animation =>
        animation.playState === 'running' && Number.isFinite(animation.effect.getComputedTiming().endTime));
    await Promise.race([Promise.allSettled(playing.map(animation => animation.finished)),
                        new Promise(resolve => setTimeout(resolve,800))]);
    return {view:document.body.dataset.view, elapsed_ms:Math.round(performance.now()-start),
        animations_waited:playing.length, animations_running:playing.filter(animation =>
            animation.playState === 'running').length, surfaces:elements.filter(el =>
            el.checkVisibility({visibilityProperty:true,opacityProperty:true})).map(el => ({
            element:el.id || el.className, rect:el.getBoundingClientRect().toJSON(),
            opacity:Number(getComputedStyle(el).opacity)}))};
}"""

SAMPLE_HUD_WIDTH = r"""async phase => {
    // Seek the real guide animation, leaving the independent page entrance alone.
    const motion = hudWidthMotion;
    if (!motion || motion.effect.target !== document.querySelector('#book') || motion.playState === 'idle')
        throw new Error("Edit HUD did not start its width animation");
    const duration = motion.effect.getComputedTiming().duration;
    if (!Number.isInteger(phase) || phase < 0 || phase >= duration)
        throw new Error("Invalid Edit HUD width sample time");
    motion.pause();
    motion.currentTime = phase;
    await motion.ready;
    if (motion.playState !== 'paused' || motion.currentTime !== phase)
        throw new Error("Edit HUD did not hold the requested width phase");
    return {animation:'menu_book_width', elapsed_ms:motion.currentTime, duration_ms:duration};
}"""

SETTLED_FRAME = r"""async (selectors, timeoutMs) => {
    const deadline = performance.now() + timeoutMs;
    let previous;
    while (true) {
        const animations = new Set();
        const markers = Object.fromEntries(selectors.map(selector => [selector,
            [...document.querySelectorAll(selector)].filter(el =>
                el.checkVisibility({visibilityProperty:true, opacityProperty:true})).map(el => {
                for (const animation of el.getAnimations({subtree:true})) animations.add(animation);
                const {x,y,width,height} = el.getBoundingClientRect();
                return [x,y,width,height];
            })]));
        const active = [...animations].filter(animation => animation.pending || animation.playState === 'running').length;
        const ready = !active && Object.values(markers).every(matches => matches.length);
        const snapshot = JSON.stringify(markers);
        if (!timeoutMs || ready && previous === snapshot || performance.now() >= deadline) {
            return {markers, active_animations:active, stable:ready && (!timeoutMs || previous === snapshot)};
        }
        previous = ready ? snapshot : undefined;
        await new Promise(resolve => requestAnimationFrame(resolve));
    }
}"""

TARGET = r"""async (selector, action) => {
    const deadline = performance.now() + 750;
    while (true) {
        const result = find();
        if (!result.unavailable || performance.now() >= deadline) return result;
        await new Promise(resolve => requestAnimationFrame(resolve));
    }
    function find() {
        const visible = [...document.querySelectorAll(selector)].filter(el =>
            el.checkVisibility({visibilityProperty:true, opacityProperty:true}));
        if (!visible.length) return {unavailable: `No visible element matches ${selector}`};
        if (action === 'assert_visible') return {};
        if (visible.length !== 1) return {error: `${selector} matches ${visible.length} visible elements`};
        const el = visible[0];
        if (action === 'focus' || action === 'type') {
            if (action === 'type' && !(el.isContentEditable ||
                (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) && !el.readOnly)) {
                return {unavailable: `${selector} is not editable`};
            }
            el.focus();
            return el === document.activeElement ? {} : {unavailable: `${selector} cannot take focus`};
        }
        el.scrollIntoView({block:'nearest', inline:'nearest', behavior:'instant'});
        const rect = el.getBoundingClientRect();
        const left = Math.max(0, rect.left), right = Math.min(innerWidth, rect.right);
        const top = Math.max(0, rect.top), bottom = Math.min(innerHeight, rect.bottom);
        if (right <= left || bottom <= top) return {unavailable: `${selector} is outside the viewport`};
        for (const [fx, fy] of [[.5,.5], [.25,.5], [.75,.5], [.5,.25], [.5,.75]]) {
            const x = left + (right-left)*fx, y = top + (bottom-top)*fy;
            const hit = document.elementFromPoint(x,y);
            if (hit && el.contains(hit)) return {point:[x,y]};
        }
        return {unavailable: `${selector} is covered or cannot receive pointer events`};
    }
}"""

OBSERVE = r"""(selectors, panelSelectors, timed) => {
    const controlSelector = 'button, input:not([type=hidden]), select, textarea, a[href], summary, ' +
        '[contenteditable=true], [role=button], [role=checkbox], [role=combobox], [role=menuitem], ' +
        '[role=grid][tabindex], [role=option], [role=radio], [role=slider], [role=switch], [role=tab]';
    const visible = el => el?.checkVisibility({visibilityProperty:true, opacityProperty:true});
    const compact = text => text?.replace(/\s+/g,' ').trim().slice(0,120) || '';
    const rectOf = el => {
        const {x,y,width,height} = el.getBoundingClientRect();
        return [x,y,width,height];
    };
    const styleFont = (el, style) => ({family:style.fontFamily, size:style.fontSize,
        weight:style.fontWeight, line_height:style.lineHeight,
        font_px:Number.parseFloat(style.fontSize) * (el.currentCSSZoom || 1)});
    function box(el) {
        if (!visible(el)) return null;
        const style = getComputedStyle(el);
        return {rect:rectOf(el), label:el.getAttribute('aria-label') || compact(el.textContent),
            scroll:[el.scrollLeft,el.scrollTop,el.scrollWidth,el.scrollHeight],
            font:styleFont(el,style),
            colors:{text:style.color, background:style.backgroundColor, border:style.borderTopColor},
            state:{focus:el.matches(':focus-visible'), hover:el.matches(':hover'), active:el.matches(':active'),
                disabled:el.matches(':disabled'), checked:el.getAttribute('aria-checked'),
                pressed:el.getAttribute('aria-pressed'), expanded:el.getAttribute('aria-expanded')}};
    }
    function label(el) {
        const references = el.getAttribute('aria-labelledby')?.split(/\s+/) || [];
        const ownLabels = Array.from(el.labels || []).map(item => item.innerText);
        const art = [...el.querySelectorAll('img[alt]')].filter(img => !img.closest('[aria-hidden=true]'))
            .map(img => img.alt).join(' ');
        return compact(references.map(id => document.getElementById(id)?.textContent).join(' ')) ||
            compact(el.getAttribute('aria-label')) || compact(ownLabels.join(' ')) ||
            compact(el.getAttribute('alt')) || compact(el.innerText) || compact(art) ||
            compact(el.getAttribute('title')) || compact(el.getAttribute('placeholder'));
    }
    function role(el) {
        const explicit = el.getAttribute('role');
        if (explicit) return explicit;
        if (el.localName === 'input') return ({text:'textbox', search:'searchbox', range:'slider',
            submit:'button', reset:'button', image:'button', number:'spinbutton'})[el.type] || el.type;
        return ({a:'link', select:'combobox', textarea:'textbox', summary:'button'})[el.localName] || el.localName;
    }
    function clip(el, [x,y,width,height], ancestor=el.parentElement) {
        let left=x, top=y, right=x+width, bottom=y+height, scrollClipped=false;
        const topLayer = el.closest('dialog:modal, :popover-open');
        const clips = value => ['auto','scroll','hidden','clip','overlay'].includes(value);
        const scrolls = value => ['auto','scroll','overlay'].includes(value);
        for (let parent=ancestor; parent && parent!==topLayer?.parentElement; parent=parent.parentElement) {
            const style=getComputedStyle(parent), bounds=parent.getBoundingClientRect();
            const zoom=parent.currentCSSZoom || 1;
            const edgeX=bounds.left + parent.clientLeft*zoom, edgeY=bounds.top + parent.clientTop*zoom;
            if (clips(style.overflowX)) {
                const end=edgeX + parent.clientWidth*zoom;
                scrollClipped ||= scrolls(style.overflowX) && parent.scrollWidth>parent.clientWidth &&
                    (left<edgeX || right>end);
                left=Math.max(left,edgeX); right=Math.min(right,end);
            }
            if (clips(style.overflowY)) {
                const end=edgeY + parent.clientHeight*zoom;
                scrollClipped ||= scrolls(style.overflowY) && parent.scrollHeight>parent.clientHeight &&
                    (top<edgeY || bottom>end);
                top=Math.max(top,edgeY); bottom=Math.min(bottom,end);
            }
        }
        left=Math.max(0,left); top=Math.max(0,top); right=Math.min(innerWidth,right); bottom=Math.min(innerHeight,bottom);
        return {visible_rect:right>left && bottom>top ? [left,top,right-left,bottom-top] : null,
            off_viewport:x+width<=0 || y+height<=0 || x>=innerWidth || y>=innerHeight,
            scroll_clipped:scrollClipped};
    }
    const controls = [...document.querySelectorAll(controlSelector)].filter(el => visible(el) &&
        !el.closest('[inert], [aria-hidden=true]') &&
        (!el.matches('.bay-hit') || visible(el.querySelector('.world-action')))).map(el => {
        const rect=rectOf(el), style=getComputedStyle(el);
        const labelElement=el.querySelector(':scope>.choice-label, :scope>span>b, :scope>b') || el;
        const textStyle=labelElement===el ? style : getComputedStyle(labelElement);
        const hasText=!el.matches('[role=grid]') && (!!compact(labelElement.innerText) || el.matches('input:not([type=range]),textarea,select'));
        return {id:el.id || null, role:role(el),
            label:label(el), rect, ...clip(el,rect), font:hasText ? styleFont(labelElement,textStyle) : null,
            text_color:style.color, background_color:style.backgroundColor,
            value:el.matches('input:not([type=file],[type=password]), select, textarea') ? el.value : undefined,
            disabled:el.matches(':disabled, [aria-disabled=true]'), focused:el===document.activeElement,
            focus_visible:el.matches(':focus-visible')};
    });
    const text_runs = [];
    const textNodes = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    for (let node=textNodes.nextNode(); node; node=textNodes.nextNode()) {
        const el = node.parentElement;
        const text = node.data.replace(/\s+/g,' ').trim();
        if (!text || !visible(el) || el.closest('script, style, title, desc')) continue;
        range.selectNodeContents(node);
        const {x,y,width,height} = range.getBoundingClientRect();
        const rect = [x,y,width,height];
        const {visible_rect} = clip(el,rect,el);
        if (!visible_rect) continue;
        const style = getComputedStyle(el);
        text_runs.push({text, rect, visible_rect, font:styleFont(el,style),
            text_color:el.closest('svg') ? style.fill : style.color});
    }
    const panels = Object.fromEntries(panelSelectors.map(selector => [selector,
        [...document.querySelectorAll(selector)].filter(visible).map(el => {
            const [x,y,width,height]=rectOf(el);
            return {rect:[x,y,width,height], viewport_overflow:[Math.max(0,-x), Math.max(0,-y),
                Math.max(0,x+width-innerWidth), Math.max(0,y+height-innerHeight)],
                content_overflow:[Math.max(0,el.scrollWidth-el.clientWidth), Math.max(0,el.scrollHeight-el.clientHeight)]};
        })]));
    const heading = document.querySelector('#heading');
    const frame = timed ? {mode:'timed', animations:document.getAnimations().filter(animation =>
        animation.playState === 'running' && animation.effect?.target?.checkVisibility?.({visibilityProperty:true})
    ).map(animation => ({element:animation.effect.target.localName,
        time_ms:animation.currentTime, progress:animation.effect.getComputedTiming().progress}))} : undefined;
    return {view:document.body.dataset.view, hash:location.hash, title:document.title,
        heading:heading?.textContent.trim(), appearance:document.body.classList.contains('dark') ? 'dark' : 'light',
        viewport:[innerWidth, innerHeight], device_pixel_ratio:devicePixelRatio,
        active_element:box(document.activeElement), controls, panels, frame, text_runs,
        fonts:[...document.fonts].map(({family,weight,style,status}) => ({family,weight,style,status})),
        geometry:Object.fromEntries(selectors.map(selector => [selector,
            [...document.querySelectorAll(selector)].map(box).filter(Boolean).slice(0,12)]))};
}"""

EXPECT = r"""(expect) => {
    const errors = [];
    const actual = {view:document.body.dataset.view, heading:document.querySelector('#heading').textContent.trim()};
    for (const key of ['view', 'heading']) {
        if (key in expect && actual[key] !== expect[key]) errors.push(`${key} is ${JSON.stringify(actual[key])}, expected ${JSON.stringify(expect[key])}`);
    }
    for (const [selector, expected] of Object.entries(expect.text || {})) {
        const text = document.querySelector(selector)?.textContent.trim();
        if (text !== expected) errors.push(`${selector} reads ${JSON.stringify(text)}, expected ${JSON.stringify(expected)}`);
    }
    for (const state of ['visible', 'hidden']) {
        for (const selector of expect[state] || []) {
            const visible = [...document.querySelectorAll(selector)].some(el =>
                el.checkVisibility({visibilityProperty:true, opacityProperty:true}));
            if (visible !== (state === 'visible')) errors.push(`${selector} should be ${state}`);
        }
    }
    return errors;
}"""


class Page:
    def __init__(self, cdp, session):
        self.cdp, self.session = cdp, session

    def call(self, method, **params):
        return self.cdp.call(method, self.session, **params)

    def evaluate(self, expression):
        result = self.call("Runtime.evaluate", expression=expression, awaitPromise=True, returnByValue=True)
        if "exceptionDetails" in result:
            error = result["exceptionDetails"]
            raise RuntimeError(error.get("exception", {}).get("description", error["text"]))
        return result["result"].get("value")

    def run(self, function, *arguments):
        return self.evaluate(f"({function})(...{json.dumps(arguments)})")

    def ready(self):
        if errors := self.evaluate(READY):
            raise RuntimeError(f"Preview script error: {errors[0]}")

    def capture(self, viewport):
        result = self.call("Page.captureScreenshot", format="png", fromSurface=True, captureBeyondViewport=False)
        png = base64.b64decode(result["data"])
        size = struct.unpack_from("!II", png, 16)
        if size != viewport:
            raise RuntimeError(f"PNG dimensions {size} differ from viewport {viewport}")
        return png


@contextlib.contextmanager
def open_preview(cdp, uri, viewport, appearance, matte, clock):
    context = cdp.call("Target.createBrowserContext")["browserContextId"]
    try:
        target = cdp.call("Target.createTarget", url="about:blank", browserContextId=context)["targetId"]
        session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
        page = Page(cdp, session)
        page.call("Page.enable")
        page.call("Page.bringToFront")
        page.call("Network.enable")
        page.call("Network.emulateNetworkConditions", offline=True, latency=0,
                  downloadThroughput=0, uploadThroughput=0)
        page.call("Emulation.setDeviceMetricsOverride", width=viewport[0], height=viewport[1],
                  screenWidth=viewport[0], screenHeight=viewport[1], deviceScaleFactor=1, mobile=False)
        page.call("Emulation.setEmulatedMedia", features=[{"name": "prefers-color-scheme", "value": appearance},
                                                         {"name": "prefers-reduced-motion", "value": "no-preference"}])
        page.call("Emulation.setTimezoneOverride", timezoneId="UTC")
        page.call("Emulation.setLocaleOverride", locale="en_US")
        page.call("Page.addScriptToEvaluateOnNewDocument", source=f"({INIT})(...{json.dumps([matte, clock])})")
        navigation = page.call("Page.navigate", url=uri + "#hud")
        if error := navigation.get("errorText"):
            raise RuntimeError(f"Unable to open the offline preview: {error}")
        page.evaluate(r"""new Promise((resolve, reject) => {
            const deadline = performance.now() + 15000;
            function ready() {
                if (document.readyState === 'complete' && document.body?.dataset.view) resolve();
                else if (window.pixelAuditErrors?.length || performance.now() >= deadline)
                    reject(new Error(window.pixelAuditErrors?.join('\n') || 'Preview did not initialize'));
                else setTimeout(ready, 25);
            }
            ready();
        })""")
        actual = page.evaluate("[innerWidth, innerHeight, devicePixelRatio, navigator.onLine]")
        if actual != [*viewport, 1, False]:
            raise RuntimeError(f"Unexpected Chromium viewport, device scale or connectivity: {actual}")
        # The reference's appearance control is hidden in play. Its normal handler
        # still applies all saved appearance roles before navigating to the case.
        page.run("dark => { if (document.body.classList.contains('dark') !== dark) document.querySelector('#theme').click(); }",
                 appearance == "dark")
        yield page
    finally:
        cdp.call("Target.disposeBrowserContext", browserContextId=context)


KEYS = {
    "Tab": 9, "Enter": 13, "Escape": 27, "Backspace": 8, "Delete": 46,
    "ArrowLeft": 37, "ArrowUp": 38, "ArrowRight": 39, "ArrowDown": 40,
    "PageUp": 33, "PageDown": 34, "End": 35, "Home": 36, "Insert": 45,
    **{f"F{i}": 111 + i for i in range(1, 25)},
}
MODIFIERS = {"Alt": (1, 18), "Control": (2, 17), "Meta": (4, 91), "Shift": (8, 16)}
KEY_ALIASES = {"Ctrl": "Control", "Super": "Meta", "Cmd": "Meta", "Esc": "Escape",
               "Return": "Enter", "Space": " ", "Spacebar": " "}
PUNCTUATION = dict(zip("`-=[]\\;',./", ("Backquote", "Minus", "Equal", "BracketLeft", "BracketRight",
                                        "Backslash", "Semicolon", "Quote", "Comma", "Period", "Slash"), strict=True))
PUNCTUATION_KEYS = dict(zip(PUNCTUATION, (192, 189, 187, 219, 221, 220, 186, 222, 188, 190, 191), strict=True))
SHIFT_KEYS = dict(zip('~_+{}|:"<>?!@#$%^&*()', "`-=[]\\;',./1234567890", strict=True))


class Input:
    def __init__(self, page):
        self.page = page
        self.pointer = None
        self.down = False

    def _target(self, selector, action):
        if not isinstance(selector, str) or not selector:
            raise ValueError(f"{action} requires a CSS target selector")
        result = self.page.run(TARGET, selector, action)
        if "error" in result:
            raise ValueError(result["error"])
        if "unavailable" in result:
            raise Unavailable(result["unavailable"])
        return result.get("point")

    def _mouse(self, event, point, button="none", buttons=0, **params):
        self.page.call("Input.dispatchMouseEvent", type=event, x=point[0], y=point[1],
                       button=button, buttons=buttons, **params)

    def _key_event(self, kind, key, code, number, modifiers, text=""):
        self.page.call("Input.dispatchKeyEvent", type=kind, key=key, code=code,
                       windowsVirtualKeyCode=number, modifiers=modifiers, text=text)

    def _key(self, chord):
        if not isinstance(chord, str) or not chord:
            raise ValueError("key requires a key name or chord")
        parts = chord.replace("++", "+Plus").split("+") if chord != "+" else ["Plus"]
        *mods, key = (KEY_ALIASES.get(part, part) for part in parts)
        key = "+" if key == "Plus" else key
        if len(set(mods)) != len(mods) or any(mod not in MODIFIERS for mod in mods):
            raise ValueError(f"Invalid key chord {chord!r}")
        if key in MODIFIERS:
            code, number = key + "Left", MODIFIERS[key][1]
        elif key in KEYS:
            code, number = key, KEYS[key]
        elif key == " ":
            code, number = "Space", 32
        else:
            base = SHIFT_KEYS.get(key, key).lower()
            if len(base) == 1 and "a" <= base <= "z":
                code, number = "Key" + base.upper(), ord(base.upper())
            elif len(base) == 1 and "0" <= base <= "9":
                code, number = "Digit" + base, ord(base)
            elif base in PUNCTUATION:
                code, number = PUNCTUATION[base], PUNCTUATION_KEYS[base]
            else:
                raise ValueError(f"Unsupported key {key!r}; use type for Unicode text")
            if "Shift" in mods and "a" <= base <= "z":
                key = base.upper()
        modifiers = 0
        for mod in mods:
            flag, vk = MODIFIERS[mod]
            modifiers |= flag
            self._key_event("rawKeyDown", mod, mod + "Left", vk, modifiers)
        text = key if len(key) == 1 and not modifiers & 7 else ""
        if key == "Enter" and not modifiers & 7:
            text = "\r"
        pressed = modifiers | MODIFIERS.get(key, (0, 0))[0]
        self._key_event("keyDown" if text else "rawKeyDown", key, code, number, pressed, text)
        self._key_event("keyUp", key, code, number, modifiers)
        for mod in reversed(mods):
            flag, vk = MODIFIERS[mod]
            modifiers &= ~flag
            self._key_event("keyUp", mod, mod + "Left", vk, modifiers)

    def step(self, step):
        action = step["action"].replace("-", "_")
        target, value = step.get("target"), step.get("value")
        if action in ("click", "right_click", "hover", "press", "release", "scroll"):
            if target:
                point = self._target(target, action)
            elif action in ("release", "scroll") and self.pointer is not None:
                point = self.pointer
            else:
                raise ValueError(f"{action} requires a CSS target selector")
            self.pointer = point
            self._mouse("mouseMoved", point, buttons=int(self.down))
            if action in ("click", "right_click", "press"):
                button = "right" if action == "right_click" else "left"
                self._mouse("mousePressed", point, button, 2 if button == "right" else 1, clickCount=1)
                if action != "press":
                    self._mouse("mouseReleased", point, button, clickCount=1)
                self.down = action == "press"
            elif action == "release":
                self._mouse("mouseReleased", point, "left", clickCount=1)
                self.down = False
            elif action == "scroll":
                delta = value if isinstance(value, dict) else {"y": value}
                if any(not isinstance(amount, (int, float)) for amount in delta.values()):
                    raise ValueError("scroll requires a pixel delta or {x, y} deltas")
                self._mouse("mouseWheel", point, buttons=int(self.down), deltaX=delta.get("x", 0), deltaY=delta.get("y", 0))
        elif action in ("focus", "assert_visible"):
            self._target(target, action)
        elif action == "key":
            if target:
                self._target(target, "focus")
            self._key(value)
        elif action == "type":
            if not isinstance(value, str):
                raise ValueError("type requires insertion text")
            if target:
                self._target(target, "type")
            self.page.call("Input.insertText", text=value)
        elif action != "wait":
            raise ValueError(f"Unknown browser action {action!r}")
        time.sleep(milliseconds(step.get("ms", value if action == "wait" else 0)))


def milliseconds(value):
    if type(value) not in (int, float) or not 0 <= value < float("inf"):
        raise ValueError("A delay must be a nonnegative number of milliseconds")
    return value / 1000


def skip_reason(spec, route_key="route"):
    if not isinstance(spec, dict) or not spec:
        return "No capture configured for this side"
    reason = spec.get("skip") or spec.get("unavailable")
    if reason:
        return str(reason)
    if route_key not in spec or spec[route_key] is None:
        return spec.get("reason") or "No capture route configured"
    return None


def navigate(page, route, inventory):
    # Enabling a plugin leaves its settings open, even when this case targets the HUD.
    if route != "hud" or page.run("() => document.body.dataset.view !== 'hud'"):
        page.run(r"""route => new Promise(resolve => {
            addEventListener('hashchange', () => requestAnimationFrame(resolve), {once:true});
            location.hash = route;
        })""", route)
    displayed = page.run(r"""(route, canonical, guide) => {
        const heading = document.querySelector('#heading').textContent.trim();
        if (route === 'confirm_quit') return document.querySelector('dialog[open].game-quit') ? route : heading;
        const view = document.body.dataset.view;
        if (guide) {
            const chapter = chapters[guideChapter(route)];
            return view === 'guide' && chapter === heading ? route : heading;
        }
        if (Object.hasOwn(nativeTabs, canonical)) {
            return view === 'settings' && nativeTabs[canonical][0] === heading ? canonical : heading;
        }
        return view;
    }""", route, inventory["aliases"].get(route, route), route in inventory["guide_routes"])
    if displayed != inventory["aliases"].get(route, route):
        raise Unavailable(f"Preview route {route!r} opened {displayed!r} in this fixture")
    page.ready()


def enable_plugin(page, route, inventory):
    """Use the preview's real switch in this case's disposable browser context."""
    if not isinstance(route, str) or route not in inventory["routes"]:
        raise ValueError(f"Unknown web.enable_plugin settings route {route!r}")
    navigate(page, route, inventory)
    selector = '#content .plugin-title [role="switch"]'
    state = "selector => document.querySelector(selector)?.getAttribute('aria-checked')"
    if page.run(state, selector) == "false":
        Input(page).step({"action": "click", "target": selector})
        page.ready()
    if page.run(state, selector) != "true":
        raise RuntimeError(f"Could not enable the preview plugin at {route!r}")


def capture_case(case, cdp, preview_options, inventory, viewport, appearance, output):
    result = {"id": case["id"]}
    spec = case.get("web")
    if reason := skip_reason(spec):
        return {**result, "status": "skipped", "reason": reason}
    details = {"route": spec["route"]}
    try:
        if not isinstance(spec["route"], str) or not spec["route"]:
            raise ValueError("Preview route must be a nonempty string")
        if spec["route"] not in inventory["routes"]:
            raise Unavailable(f"Offline preview has no registered route {spec['route']!r}")
        settle = milliseconds(spec.get("settle_ms", 300))
        settled = spec.get("settled")
        if settled is not None and (not isinstance(settled, list) or not settled or
                                    any(not isinstance(selector, str) or not selector.strip() for selector in settled)):
            raise ValueError("web.settled requires a nonempty list of CSS selectors")
        with open_preview(cdp, *preview_options) as page:
            if "enable_plugin" in spec:
                enable_plugin(page, spec["enable_plugin"], inventory)
            if spec.get("sample_printer"):
                page.run("() => preparePrinterSample()")
            if spec.get("enable_plugin") != spec["route"]:
                navigate(page, spec["route"], inventory)
            actions = Input(page)
            steps = spec.get("steps", [])
            if steps:
                details["entry"] = page.run(ENTRY)
            for index, step in enumerate(steps, 1):
                try:
                    actions.step(step)
                except (Unavailable, ValueError, RuntimeError, KeyError) as error:
                    raise type(error)(f"Step {index} ({step.get('action')}): {error}") from error
            time.sleep(settle)
            page.ready()
            phase = (case.get("native") or {}).get("hud_width_phase")
            sample = {}
            if phase is not None:
                settled = settled or ["#book"]
                if phase != "settled":
                    sample = page.run(SAMPLE_HUD_WIDTH, phase)
            frame = None
            if settled:
                frame = page.run(SETTLED_FRAME, settled, 4000)
                details["frame"] = dict(frame, mode="sampled" if sample else "settled", **sample)
                if not frame["stable"]:
                    raise RuntimeError("Final guide frame did not settle while the requested markers were visible")
            selectors = [*MEASURE, *spec.get("measure", [])]
            selectors.extend(step["target"] for step in steps if step.get("target"))
            details.update(page.run(OBSERVE, list(dict.fromkeys(selectors)), PANELS, settle == 0 and not settled))
            if "expect" in spec:
                failures = page.run(EXPECT, spec["expect"])
                if failures:
                    raise RuntimeError("Expected preview state: " + "; ".join(failures))
            if details["appearance"] != appearance:
                raise RuntimeError(f"Expected {appearance} appearance, got {details['appearance']}")
            filename = f"{case['id']}.png"
            png = page.capture(viewport)
            if settled and page.run(SETTLED_FRAME, settled, 0) != frame:
                details["frame"]["stable"] = False
                raise RuntimeError("The guide frame changed while taking the screenshot")
            (output / filename).write_bytes(png)
            return {**result, "status": "captured", "path": filename, "details": details}
    except Unavailable as error:
        return {**result, "status": "skipped", "reason": str(error), "details": details}
    except (OSError, EOFError, ValueError, RuntimeError, TypeError, KeyError) as error:
        return {**result, "status": "error", "reason": str(error), "details": details}


def read_manifest(path):
    manifest = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(manifest, dict) or not isinstance(manifest.get("cases"), list):
        raise ValueError("Manifest must have a cases array")
    matte = manifest.get("matte", "#35424a")
    if not isinstance(matte, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", matte):
        raise ValueError("Manifest matte must be an opaque six-digit RGB color")
    clock = datetime.fromisoformat(manifest.get("clock", DEFAULT_CLOCK))
    if clock.tzinfo is None:
        raise ValueError("Manifest clock must specify its timezone")
    ids = set()
    for case in manifest["cases"]:
        identifier = case.get("id") if isinstance(case, dict) else None
        if not isinstance(identifier, str) or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]*", identifier):
            raise ValueError(f"Invalid case ID {identifier!r}")
        if identifier.lower() in ids:
            raise ValueError(f"Duplicate case ID {identifier!r}")
        ids.add(identifier.lower())
    return manifest["cases"], matte, clock


def viewport_size(value):
    match = re.fullmatch(r"([1-9][0-9]*)[xX]([1-9][0-9]*)", value)
    if not match:
        raise argparse.ArgumentTypeError("Use a positive viewport size such as 1920x1080")
    return tuple(map(int, match.groups()))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cases", type=Path, required=True, help="JSON case manifest")
    parser.add_argument("--out", type=Path, required=True, help="Directory for PNGs and results.json")
    parser.add_argument("--viewport", type=viewport_size, required=True, help="Viewport in CSS and device pixels (WxH)")
    parser.add_argument("--appearance", choices=("light", "dark"), required=True)
    parser.add_argument("--browser", default=find_browser(), help="Path to a Chrome, Chromium or Edge executable")
    parser.add_argument("--preview", type=Path, default=PREVIEW, help="Path to the preview HTML")
    args = parser.parse_args()
    if not args.browser:
        parser.error("Install Chromium or specify its executable with --browser")
    if not args.preview.is_file():
        parser.error(f"Preview HTML was not found at {args.preview}")
    try:
        cases, matte, clock = read_manifest(args.cases)
    except (OSError, ValueError, TypeError) as error:
        parser.error(str(error))
    args.out.mkdir(parents=True, exist_ok=True)
    try:
        preview = args.preview.read_bytes()
        with chromium(args.browser, args.viewport) as (cdp, _):
            options = (args.preview.resolve().as_uri(), args.viewport, args.appearance, matte, round(clock.timestamp() * 1000))
            with open_preview(cdp, *options) as page:
                inventory = page.evaluate(REGISTRY)
            aliases = inventory["aliases"]
            paired = {aliases.get(case["web"]["route"], case["web"]["route"]) for case in cases
                      if not skip_reason(case.get("web")) and not skip_reason(case.get("native"), "page")}
            inventory["unpaired_routes"] = [route for route in inventory["routes"]
                                            if aliases.get(route, route) not in paired]
            inventory["unpaired_guide_routes"] = [route for route in inventory["guide_routes"]
                                                  if route not in paired]
            version = cdp.call("Browser.getVersion")["product"]
            captures = [capture_case(case, cdp, options, inventory, args.viewport, args.appearance, args.out)
                        for case in cases]
    except (EOFError, OSError, RuntimeError) as error:
        parser.exit(1, f"UI preview capture failed: {error}\n")
    report = {"viewport": args.viewport, "appearance": args.appearance, "matte": matte,
              "preview_sha256": hashlib.sha256(preview).hexdigest(),
              "browser": version, "clock": clock.isoformat(), "inventory": inventory, "cases": captures}
    (args.out / "results.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    counts = {status: sum(case["status"] == status for case in captures) for status in ("captured", "skipped", "error")}
    print(f"Offline preview {args.viewport[0]}x{args.viewport[1]} {args.appearance}: "
          f"{counts['captured']} captured, {counts['skipped']} skipped, {counts['error']} errors")
    return int(bool(counts["error"]))


if __name__ == "__main__":
    raise SystemExit(main())
