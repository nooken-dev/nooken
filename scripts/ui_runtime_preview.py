#!/usr/bin/env python3
"""Embed a Puffin Bay Godot Web export in one offline copy of the UI guide."""

import argparse
import base64
import gzip
from html import escape
import json
from pathlib import Path
import re
import shutil
from tempfile import NamedTemporaryFile

if __package__:
    from . import ui_guide, ui_preview
else:
    import ui_guide
    import ui_preview


RUNTIME_SOURCE = ui_preview.SOURCE
ENTRY_CASES = ui_preview.ROOT / "scripts/ui_pixels_cases.json"
ENTRY_ID = re.compile(r"[a-z][a-z0-9_-]*")
ENGINE_NOTICES = ("Godot-LICENSE.txt", "Godot-COPYRIGHT.txt")
FONT_NOTICES = ("Nunito-OFL.txt", "LilitaOne-OFL.txt", "PuffinArrows-OFL.txt", "PuffinReturn-OFL.txt")
MEDIA_TYPES = {
    ".wasm": "application/wasm",
    ".pck": "application/octet-stream",
    ".js": "text/javascript",
}


def asset_path(folder, name):
    if not isinstance(name, str) or name in ("", ".", "..") or "/" in name or "\\" in name:
        raise ValueError(f"Invalid Web export asset name {name!r}")
    return folder / name


def export_files(shell):
    """Get the pinned export's own settings and verify its published byte sizes."""
    source = shell.read_text(encoding="utf-8")
    match = re.search(r"^const GODOT_CONFIG = (.*);$", source, re.MULTILINE)
    if not match or not re.search(r"^const GODOT_THREADS_ENABLED = false;$", source, re.MULTILINE):
        raise ValueError("Use a single-threaded Godot Web export with its original HTML shell.")
    settings = json.loads(match[1])
    if settings.get("serviceWorker"):
        raise ValueError("Turn off the export's service worker for the offline file.")
    executable = settings["executable"]
    script = asset_path(shell.parent, executable + ".js")
    pack = settings.get("mainPack") or executable + ".pck"
    names = {executable + ".wasm", pack, *settings.get("gdextensionLibs", [])}
    for suffix in (".side.wasm", ".audio.worklet.js", ".audio.position.worklet.js"):
        name = executable + suffix
        if asset_path(shell.parent, name).is_file():
            names.add(name)
    assets = {}
    for name in sorted(names):
        path = asset_path(shell.parent, name)
        if path.suffix not in MEDIA_TYPES or not path.is_file():
            raise ValueError(f"Missing or unsupported Web export asset {name!r}")
        size = path.stat().st_size
        if size == 0 or settings["fileSizes"].get(name, size) != size:
            raise ValueError(f"Web export byte count disagrees for {name!r}")
        assets[name] = {"size": size, "type": MEDIA_TYPES[path.suffix]}
    return settings, script, assets


def entry_samples(cases):
    """Serialize the deliberate initial routes and their bundled sample identifiers."""
    entries = {}
    for case in json.loads(cases.read_text(encoding="utf-8"))["cases"]:
        web = case.get("web", {})
        if "entry_args" not in web:
            continue
        native = case.get("native", {})
        route, page = web.get("route", ""), native.get("page", "")
        params, keys = native.get("args", {}), web["entry_args"]
        if (not ENTRY_ID.fullmatch(route) or not ENTRY_ID.fullmatch(page)
                or route in entries or case.get("boundary") or web.get("steps")
                or any(native.get(key) for key in ("steps", "host_wait", "tutorial", "update_state", "skip_reason"))
                or native.get("expected_page", page) != page):
            raise ValueError(f"Web entry {case['id']!r} must describe a unique initial route")
        if (not isinstance(params, dict) or not isinstance(keys, list)
                or not all(isinstance(key, str) and ENTRY_ID.fullmatch(key) for key in keys)
                or len(set(keys)) != len(keys) or set(keys) != set(params)
                or not all(isinstance(value, str) and ENTRY_ID.fullmatch(value) for value in params.values())):
            raise ValueError(f"Web entry {case['id']!r} requires explicit sample identifiers")
        entries[route] = {"route": page, "args": params}
    return entries


def runtime_document(engine):
    script = re.sub(r"</script", lambda _: r"<\/script", engine, flags=re.IGNORECASE)
    frame = (RUNTIME_SOURCE / "runtime-frame.js").read_text(encoding="utf-8")
    return f"""<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; connect-src 'none';
  script-src 'unsafe-inline' 'unsafe-eval' blob:; style-src 'unsafe-inline'; img-src data: blob:;
  media-src blob:; worker-src blob:">
<title>Puffin Bay game UI</title>
<style>
html,body{{height:100%;margin:0;overflow:hidden;background:#35424a;color:#fff}}
canvas{{display:block;width:100%;height:100%;outline:none}}
#status{{position:absolute;inset:0;display:grid;place-content:center;text-align:center;padding:1rem;font:1rem system-ui,sans-serif}}
#status[hidden]{{display:none}}
</style>
<canvas id="canvas" aria-label="Puffin Bay game UI" tabindex="0"></canvas>
<p id="status" role="status">Loading Puffin Bay</p>
<script>{script}</script><script>{frame}</script></html>"""


def write_asset(output, filename, key):
    with NamedTemporaryFile(mode="w+b") as packed, filename.open("rb") as binary:
        with gzip.GzipFile(filename="", mode="wb", fileobj=packed, mtime=0, compresslevel=5) as zipped:
            shutil.copyfileobj(binary, zipped)
        packed.seek(0)
        output.write(f'<script type="application/octet-stream" id="live-game-asset-{key}">')
        while chunk := packed.read(3 * 64 * 1024):
            output.write(base64.b64encode(chunk).decode("ascii"))
        output.write("</script>\n")


def write_preview(output, guide, shell, notices):
    settings, engine_script, assets = export_files(shell)
    license_files = [notices / name for name in ENGINE_NOTICES]
    license_files += [ui_preview.ISLAND / "assets/art/fonts" / name for name in FONT_NOTICES]
    license_text = "\n\n".join(path.read_text(encoding="utf-8-sig") for path in license_files)

    settings.update(canvasResizePolicy=2, persistentPaths=[], serviceWorker="", ensureCrossOriginIsolationHeaders=False)
    bundle = {
        "settings": settings,
        "entries": entry_samples(ENTRY_CASES),
        "document": runtime_document(engine_script.read_text(encoding="utf-8")),
        "assets": {name: {**asset, "id": key} for key, (name, asset) in enumerate(assets.items())},
    }
    if guide.resolve() == ui_preview.PREVIEW:
        original = ui_preview.render(ui_guide.stock(), standalone=True)[ui_preview.PREVIEW]
    else:
        original = guide.read_text(encoding="utf-8")
        if '<script defer src=' in original:
            raise ValueError("Export the custom guide with scripts/ui_guide.py --standalone before bundling.")
    head, marker, tail = original.rpartition("</body>")
    if not marker or 'id="live-game-open"' in original:
        raise ValueError("Select the generated HTML guide before adding a game export.")

    host = (RUNTIME_SOURCE / "runtime-host.js").read_text(encoding="utf-8")
    output.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n",
                            dir=output.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(head)
            handle.write("""<style>
#live-game-open{position:fixed;inset:auto auto var(--icon-gap) 50%;translate:-50%;z-index:40}
#live-game{inset:0;width:100%;height:100%;max-width:none;max-height:none;margin:0;padding:0;border:0;
  border-radius:0;box-shadow:none;overflow:hidden;background:var(--paper);
  display:grid;grid-template-rows:auto minmax(0,1fr)}
#live-game:not([open]){display:none}
#live-game iframe{display:block;width:100%;height:100%;min-height:0;border:none}
#live-game-toolbar{position:relative;z-index:1;display:flex;align-items:center;justify-content:space-between;
  gap:var(--icon-gap);padding:var(--icon-gap);color:var(--ink);background:var(--paper)}
#live-game-notices pre{position:absolute;inset:100% var(--icon-gap) auto auto;margin:0;
  max-width:min(80vw,var(--library-width));max-height:65vh;padding:var(--icon-gap);overflow:auto;
  white-space:pre-wrap;color:var(--ink);background:var(--paper);border-radius:var(--control-corner)}
#live-game[data-capture]{grid-template-rows:minmax(0,1fr)}
#live-game[data-capture] #live-game-toolbar{display:none}
</style>
<button type="button" id="live-game-open" class="floating" accesskey="g" disabled>Game UI</button>
<dialog id="live-game" aria-label="Puffin Bay game UI">
  <header id="live-game-toolbar" aria-label="Preview controls">
    <button type="button" id="live-game-back" class="chunk">UI guide</button>
    <details id="live-game-notices"><summary>License notices</summary><pre>""")
            handle.write(escape(license_text))
            handle.write("""</pre></details></header></dialog>
<script type="application/json" id="live-game-export">""")
            handle.write(ui_preview.script_json(bundle))
            handle.write("</script>\n")
            for name, asset in bundle["assets"].items():
                write_asset(handle, shell.parent / name, asset["id"])
            handle.write(f"<script>{host}</script>{marker}{tail}")
            handle.close()
            temporary.replace(output)
        finally:
            handle.close()
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", type=Path, required=True, help="HTML shell from the Godot Web export")
    parser.add_argument("--guide", type=Path, default=ui_preview.PREVIEW,
                        help="Optional custom standalone guide HTML (defaults to the checkout's guide)")
    parser.add_argument("--notices", type=Path, required=True, help="Directory with the Godot license and copyright notices")
    parser.add_argument("--output", type=Path, required=True, help="Standalone HTML file to write")
    args = parser.parse_args()
    if args.output.resolve() in (args.guide.resolve(), args.export.resolve()):
        parser.error("Write the combined preview to a different file from its inputs.")
    try:
        write_preview(args.output, args.guide, args.export, args.notices)
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f"Offline preview build failed: {error}\n")
    print(f"Offline preview · {args.output} · {args.output.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
