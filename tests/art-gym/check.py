"""Smoke tests for the standalone Three.js viewer. Run from the checkout root."""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from scripts.ui_pixels_browser import Page, chromium, find_browser


def size(page, viewport):
    w, h = viewport
    page.call("Emulation.setDeviceMetricsOverride", width=w, height=h,
              screenWidth=w, screenHeight=h, deviceScaleFactor=1, mobile=False)


def open_gym(cdp, viewport, url):
    target = cdp.call("Target.createTarget", url="about:blank")["targetId"]
    session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
    page = Page(cdp, session)
    page.call("Page.enable")
    page.call("Page.bringToFront")
    size(page, viewport)
    page.call("Network.enable")
    page.call("Network.emulateNetworkConditions", offline=True, latency=0,
              downloadThroughput=0, uploadThroughput=0)
    page.call("Page.addScriptToEvaluateOnNewDocument", source="""
        window.issues = [];
        addEventListener('error', e => issues.push(e.message || e.target.src));
        addEventListener('unhandledrejection', e => issues.push(String(e.reason)));
        const saveError = console.error;
        console.error = (...args) => {
            issues.push(args.map(String).join(' ').slice(0, 460));
            saveError(...args);
        };
    """)
    result = page.call("Page.navigate", url=url)
    if result.get("errorText"):
        raise RuntimeError(result["errorText"])
    return page


def settle(page):
    return page.evaluate("""new Promise((resolve, reject) => {
        let deadline = performance.now() + 20000, frames = 0;
        function tick() {
            if (window.issues?.length) return reject(Error(issues.slice(0,4).join('\\n')));
            const ready = document.body?.dataset.ready === 'yes' && document.readyState === 'complete'
                && !document.querySelector('.cards img:not([src])')
                && [...document.querySelectorAll('.cards img')].every(i => i.complete);
            frames = ready ? frames + 1 : 0;
            if (frames >= 3) resolve(document.title);
            else if (performance.now() > deadline) reject(Error(document.querySelector('#status')?.innerText || 'Load timeout'));
            else requestAnimationFrame(tick);
        }
        tick();
    })""")


def require(page, condition):
    if not page.evaluate('Boolean(' + condition + ')'):
        raise AssertionError(condition)


def pick(page, selector, value, event="change"):
    page.evaluate(f"""(() => {{
        const node = document.querySelector({json.dumps(selector)});
        node.value = {json.dumps(value)};
        if (node.value !== {json.dumps(str(value))}) throw Error('Unknown option ' + node.value);
        node.dispatchEvent(new Event({json.dumps(event)}, {{ bubbles: true }}));
    }})()""")


def activate(page, text, scope='#tools'):
    page.evaluate(f"""[...document.querySelectorAll({json.dumps(scope + ' button')})]
        .find(b => b.textContent.trim() === {json.dumps(text)}).click()""")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=Path("target/art-gym/index.html"))
    parser.add_argument("--output", type=Path, default=Path("target/art-gym/checks"))
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    viewport = (1600, 960)
    with chromium(find_browser(), viewport, response_timeout=45) as (cdp, _):
        page = open_gym(cdp, viewport, args.input.resolve().as_uri() + "#actor=player")

        def capture(name, script="", dimensions=None):
            nonlocal viewport
            if dimensions:
                viewport = dimensions
                size(page, viewport)
            if script:
                page.evaluate(script)
            settle(page)
            require(page, "document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1")
            require(page, "[...document.querySelectorAll('.controls button, nav button, #camera button')].every(b => b.getBoundingClientRect().right <= innerWidth + 1)")
            require(page, "!document.querySelector('#model').getContext('webgl2').isContextLost()")
            path = args.output / (name + ".png")
            path.write_bytes(page.capture(viewport))
            print(name, path.name, flush=True)

        capture("body")
        require(page, "location.protocol === 'file:' && subject.options.length === 9")
        require(page, "clip.value === 'idle' && scrub.value === '23'")
        page.evaluate("window.bodyView = model.toDataURL()")
        pick(page, "#scrub", 10, "input")
        require(page, "model.toDataURL() !== bodyView")
        pick(page, "#scrub", 23, "input")
        require(page, "model.toDataURL() === bodyView")
        page.evaluate("document.body.dispatchEvent(new KeyboardEvent('keydown', {bubbles:true, key:'ArrowRight'}))")
        require(page, "scrub.value === '24'")
        activate(page, "Inspect", "#tabs")
        activate(page, "Cage edges")
        capture("cage")
        for mesh in ("KittFace", "KittEyeL", "KittEyeR", "KittCap", "KittVisor", "KittCurls", "KittScalp", "KittShoeL", "KittSoleL", "KittLacesL"):
            pick(page, '[aria-label="Isolate mesh"]', mesh)
            require(page, "document.querySelector('dl dd').textContent === '1'")
        pick(page, '[aria-label="Isolate mesh"]', '')
        activate(page, "Skin weights")
        joints = page.evaluate("""[...document.querySelector('[aria-label="Bone influence"]').options].map(o => o.value)""")
        assert len(joints) >= 12
        pick(page, '[aria-label="Bone influence"]', joints[1])
        capture("weights")
        activate(page, "Paint")
        capture("face", """document.querySelector('[data-view="face"]').click()""")
        require(page, "clip.value === 'idle'")
        page.evaluate("window.hatOn = model.toDataURL()")
        activate(page, "Hair")
        capture("hair-without-cap")
        require(page, "model.toDataURL() !== hatOn")
        activate(page, "Hide both")
        capture("head")
        page.evaluate("window.headOnly = model.toDataURL()")
        activate(page, "Cap")
        settle(page)
        require(page, "model.toDataURL() !== headOnly")
        require(page, "[...document.querySelectorAll('#tools button[aria-pressed=true]')].some(button => button.textContent.trim() === 'Cap')")
        pick(page, "#clip", "smile")
        capture("smile")
        pick(page, "#clip", "idle")
        activate(page, "Rig", "#tabs")
        pick(page, '[aria-label="Left lid"]', 1, "input")
        pick(page, '[aria-label="Jaw"]', 0.5, "input")
        capture("rig")
        activate(page, "Follow clip")
        for actor in page.evaluate("[...subject.options].map(o => o.value)"):
            pick(page, "#subject", actor)
            settle(page)
            pick(page, "#clip", "wink")
            pick(page, "#scrub", 30, "input")
            require(page, """document.querySelector('[aria-label="Right lid"]') !== null""")
        capture("hermes")
        pick(page, "#subject", "rabbit")
        settle(page)
        pick(page, "#clip", "blink")
        activate(page, "Rig", "#tabs")
        pick(page, '[aria-label="Pose bone"]', "ArmR")
        page.evaluate("window.beforeRotation = model.toDataURL()")
        pick(page, '[aria-label="Roll"]', 45, "input")
        require(page, "model.toDataURL() !== beforeRotation")
        capture("agent-bone-pose")
        pick(page, '[aria-label="Left lid"]', 0, "input")
        page.evaluate("window.beforeMorph = model.toDataURL()")
        pick(page, '[aria-label="Left lid"]', 1, "input")
        require(page, "model.toDataURL() !== beforeMorph")
        activate(page, "Inspect", "#tabs")
        activate(page, "Skin weights")
        names = page.evaluate("""[...document.querySelector('[aria-label="Bone influence"]').options].map(o => o.text)""")
        assert any(name.startswith("EarL") for name in names)
        capture("agent-weights")
        activate(page, "Base color")
        page.evaluate("document.querySelector('.atlas').open = true")
        require(page, "document.querySelector('.atlas canvas').width >= 512")
        capture("agent-texture")
        require(page, "[...document.querySelectorAll('.atlas canvas')].map(c => c.width).join() === '1024,1024,512,512'")
        pick(page, '[aria-label="Isolate mesh"]', "Sweater")
        capture("rabbit-sweater")
        activate(page, "Edges")
        capture("rabbit-sweater-topology")
        activate(page, "Base color")
        pick(page, '[aria-label="Isolate mesh"]', "Rabbit body")
        capture("rabbit-body")
        pick(page, '[aria-label="Isolate mesh"]', "")
        pick(page, "#subject", "player")
        settle(page)
        pick(page, "#clip", "inspect_wrist")
        activate(page, "Inspect", "#tabs")
        pick(page, '[aria-label="Isolate mesh"]', "NookenWatch")
        capture("watch")
        pick(page, '[aria-label="Isolate mesh"]', '')
        capture("animation", """document.querySelector('[data-view="animation"]').click()""")
        activate(page, "Next key")
        require(page, "clip.value === 'walk' && scrub.value === '22'")
        page.evaluate("document.querySelectorAll('#tools input[type=checkbox]').forEach(c => { if (!c.checked) c.click() })")
        capture("guides")
        page.evaluate("document.getElementById('reset').click()")
        settle(page)
        capture("objects", """document.querySelector('[data-view="objects"]').click()""")
        require(page, "subject.options.length === 259")
        pick(page, "input[type=search]", "zzzzzzz", "input")
        require(page, "!document.querySelector('.library img')")
        pick(page, "input[type=search]", "computer", "input")
        settle(page)
        require(page, "document.querySelector('.library .selected') !== null")
        page.evaluate("document.querySelectorAll('.cards.small button')[1].click()")
        settle(page)
        require(page, "location.hash.includes('style=1')")
        pick(page, '#clip', 'turn')
        pick(page, '#scrub', 65, 'input')
        activate(page, "Inspect", "#tabs")
        capture("clay", "document.getElementById('clay').click()")
        for mode in ("Edges", "Normals", "UV grid", "Silhouette", "Paint"):
            activate(page, mode)
            settle(page)
            require(page, "document.querySelector('#tools dd').innerText !== '0'")
            if mode == "UV grid":
                capture("uv")
        part = page.evaluate("document.querySelector('#tools select').options[1].value")
        pick(page, '#tools select', part)
        require(page, "document.querySelector('#tools select').selectedIndex === 1")
        pick(page, '#tools select', '')
        activate(page, "Pin view")
        page.evaluate("""new Promise((resolve, reject) => {
            let count = 0;
            const tick = () => {
                if (document.querySelector('#scene').dataset.compare === 'pair') return resolve(true);
                if (count++ > 150) return reject(Error('Failed to pin view'));
                requestAnimationFrame(tick);
            };
            tick();
        })""")
        pick(page, '#scrub', 10, 'input')
        capture("pair")
        activate(page, "Wipe")
        capture("wipe")
        activate(page, "Single")
        capture("lighting", "document.getElementById('light').click()")
        activate(page, "Sunset")
        capture("sunset")
        page.evaluate("document.querySelector('#reset').click()")
        settle(page)
        activate(page, "Library", "#tabs")
        pick(page, "input[type=search]", "", "input")
        capture("small", dimensions=(1000, 654))
        capture("phone", dimensions=(390, 844))
        require(page, "performance.getEntriesByType('resource').every(e => !/^https?:/.test(e.name))")
        print("Offline browser checks passed")


if __name__ == "__main__":
    main()
