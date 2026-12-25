#!/usr/bin/env python3
"""Build the interactive UI guide or check it and Paint call sites (Python 3.11+)."""
import argparse
import ast
import json
import re
import sys
import tomllib
from pathlib import Path

if __package__:
    from . import ui_preview
else:
    import ui_preview

ROOT = Path(__file__).resolve().parents[1]
ISLAND = ROOT / "game"
FRAGMENTS = ISLAND / "config.d"


def flatten(table, prefix=""):
    for key, value in table.items():
        if isinstance(value, dict):
            yield from flatten(value, prefix + key + ".")
        else:
            yield prefix + key, value


def stock():
    """Export stock values only. Never open a player's local overrides or saves."""
    game = tomllib.loads((ISLAND / "game.toml").read_text(encoding="utf8"))
    data = game["ui"]
    data["dock"] = game["desktop"]["dock"]
    palette = {"shared": {}, "light": {}, "dark": {}}
    for path in sorted(FRAGMENTS.glob("*.toml"), key=lambda p: p.name):
        if "." in path.stem:
            continue
        ui = tomllib.loads(path.read_text(encoding="utf8")).get("ui", {})
        data.update({key: value for key, value in ui.items() if key != "palette"})
        for mode, table in ui.get("palette", {}).items():
            palette[mode].update(flatten(table))
    data["palette"] = palette

    # The fallback table is also used by the loading screen before a profile exists.
    gd = (ISLAND / "ui/metrics.gd").read_text(encoding="utf8")
    scales = re.findall(r'Config\.number\("ui.sizing", "(\w+)", [\d.]+, ([\d.]+), ([\d.]+)\)', gd)
    data["scaleBounds"] = {key: [float(lo), float(hi)] for key, lo, hi in scales}
    if data["scaleBounds"].keys() != data["sizing"].keys():
        raise ValueError("Document each global scale and its supported range")
    names = dict(re.findall(r'const (\w+) := &"(\w+)"', gd))
    source = (FRAGMENTS / "ui-metrics.toml").read_text(encoding="utf8")
    defaults = tomllib.loads(source)["ui"]["metrics"]
    notes = {key: (note, int(lo), int(hi)) for note, lo, hi, key in re.findall(
        r"^# (.+) \((-?\d+) to (-?\d+)\)\.\n(\w+) =", source, re.M)}
    metrics = {}
    for name, rule in re.findall(r"^    (\w+): (\[.+\]),$", gd, re.M):
        value, low, high, scale = json.loads(rule)
        key = names[name]
        note, minimum, maximum = notes[key]
        if (value, low, high) != (defaults[key], minimum, maximum) or not low <= value <= high:
            raise ValueError(f"Defaults or bounds disagree for {name} ({key})")
        if scale and scale + "_scale" not in data["sizing"]:
            raise ValueError(f"Missing ui.sizing scale for {name}")
        metrics[name] = [key, value, low, high, scale, note]
    if set(names.values()) != set(defaults) or metrics.keys() != names.keys():
        raise ValueError("Keep Paint tokens, RULES and ui-metrics.toml in sync")
    data["metrics"] = metrics
    paint = (ISLAND / "ui/paint.gd").read_text(encoding="utf8").split("const BUTTONS := {")[1].split("}")[0]
    data["buttons"] = {name: parts.split(", ") for name, parts in re.findall(r"(\w+): \[(.+)\]", paint)}
    if set(data["buttons"]) != {name for name, m in metrics.items() if m[0].startswith("button_")}:
        raise ValueError("Each button size needs one standard Paint recipe")
    for name, parts in data["buttons"].items():
        if [metrics[k][4] for k in parts] != ["spacing", "corner", "font", "icon"]:
            raise ValueError(f"Invalid padding, radius, label or icon recipe for {name}")

    ink = (ISLAND / "ui/ink.gd").read_text(encoding="utf8")
    data["icons"] = ast.literal_eval(ink.split("const STROKES := ")[1].split("const STROKE_WIDTHS")[0])
    data["widths"] = ast.literal_eval(ink.split("const STROKE_WIDTHS := ")[1].split("const DEFAULT_STROKE")[0])
    data["stroke"] = float(re.search(r"DEFAULT_STROKE := ([\d.]+)", ink)[1])
    return data


# Zero clears a property. Positions, flags, column counts and artwork dimensions have other units.
# These positions index only the arguments that define shared UI styling.
METRIC_ARGS = {
    "primary": (4,), "secondary": (4,), "cancel": (4,), "danger": (4,),
    "shortcut_tile": (2, 4), "style_shortcut": (2,),
    "txt": (2, 4), "glyph": (2,), "badge": (4,), "button": (6, 7, 8, 9),
    "round_btn": (4,), "badge_button": (4,), "sheet": (2, 3, 4), "plate": (1, 2, 3, 6),
    "panel": (2,), "pad": (1, 2), "gap": (1, 2), "row": (1,), "col": (1,), "grid": (2,),
    "input": (3,), "text_box": (2,), "focus_ring": (0, 2), "shortcut_hover": (1,),
    "style_button": (3, 4), "font": (0,), "fill": (1,), "over_world": (1,),
    "min_width": (1,), "min_height": (1,), "separation": (1,), "type_size": (1,),
    "icon_width": (1,), "inset_x": (1, 2),
}
# Tokenize strings and comments separately so commas in labels, arrays, calls and lambdas are safe.
PART = re.compile(r'''\#[^\n]*|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|[(){}\[\],]''')


def arguments(source, start):
    depth = 0
    for part in PART.finditer(source, start):
        token = part[0]
        if depth == 0 and token in (",", ")"):
            yield source[start:part.start()].strip()
            if token == ")":
                return
            start = part.end()
        elif token in ("(", "{", "["):
            depth += 1
        elif token in (")", "}", "]"):
            depth -= 1


def violations():
    for path in ui_preview.game_sources():
        source = path.read_text(encoding="utf8")
        aliases = re.findall(r'const\s+(\w+)\s*:?=\s*preload\("res://ui/paint.gd"\)', source)
        aliases += re.findall(r'const\s+(\w+)\s*:?=\s*\w+\.U\b', source)
        if not aliases:
            continue
        for lineno, line in enumerate(source.splitlines(), 1):
            if re.search(r'add_theme_(?:font_size|constant)_override\(&?"(?:\w*font_size|\w*separation|'
                         r'icon_max_width|margin_\w+)",\s*-?[1-9]', line):
                yield f"{path.relative_to(ROOT)}:{lineno} bind this theme metric through Paint"
        for call in re.finditer(r"\b(?:" + "|".join(aliases) + r")\.(\w+)\(", source):
            positions = METRIC_ARGS.get(call[1])
            if not positions:
                continue
            for i, arg in enumerate(arguments(source, call.end())):
                if re.match(r'Color\(\s*["\']#?[a-fA-F0-9]{6,8}["\']', arg):
                    line = source.count("\n", 0, call.start()) + 1
                    yield f"{path.relative_to(ROOT)}:{line} use a palette role in {call[1]}"
                if i in positions and re.fullmatch(r"-?\d+\.?\d*", arg) and float(arg):
                    line = source.count("\n", 0, call.start()) + 1
                    yield f"{path.relative_to(ROOT)}:{line} use a Paint token for {call[1]} argument {i+1} ({arg})"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="fail on drift without editing the guide")
    mode.add_argument("--standalone", type=Path, metavar="HTML", help="export one self-contained HTML file")
    args = parser.parse_args()
    if args.standalone and args.standalone.resolve() == ui_preview.PREVIEW:
        parser.error("Export to a different path from the checkout's preview entry point.")
    data = stock()
    errors = list(violations())
    if args.standalone:
        preview = ui_preview.render(data, standalone=True)[ui_preview.PREVIEW]
        outputs = {args.standalone: preview}
    else:
        outputs = ui_preview.render(data)
    for path, content in outputs.items():
        if not path.exists() or path.read_text(encoding="utf8") != content:
            if args.check:
                errors.append(f"Outdated {path.relative_to(ROOT)}. Run python3 scripts/ui_guide.py")
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content, encoding="utf8", newline="\n")
    for error in errors:
        print(error, file=sys.stderr)
    print(f"UI guide · {len(data['metrics'])} metrics · {len(data['buttons'])} button sizes · "
          f"{len(data['icons'])} symbols · {len(errors)} issues")
    return bool(errors)


if __name__ == "__main__":
    sys.exit(main())
