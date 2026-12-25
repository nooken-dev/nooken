#!/usr/bin/env python3
"""Generate real-pointer hover cases from native UI capture indexes."""

import argparse
from collections import Counter
from copy import deepcopy
from fnmatch import fnmatchcase
from hashlib import file_digest, sha256
import json
import math
from pathlib import Path
import re


CAPTURE_ID = re.compile(r"[a-z0-9][a-z0-9_-]*")
APPEARANCES = ("dark", "light")
DEFAULT_SETTLE_MS = 360


def load(path):
    with path.open("rb") as stream:
        return json.load(stream)


def digest(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def write(path, document):
    path.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def matches(patterns, value):
    return not patterns or any(fnmatchcase(value, pattern) for pattern in patterns)


def rect(value):
    return (isinstance(value, list) and len(value) == 4 and
            all(type(value_at) in (int, float) and math.isfinite(value_at) for value_at in value)
            and value[2] > 0 and value[3] > 0)


def button(control):
    # The native index emits these fields together for any Godot BaseButton subclass.
    return all(field in control for field in ("disabled", "hovered", "draw_mode"))


def eligibility(control, name_counts, modal_input_layer=None):
    name = control.get("name", "")
    if control.get("disabled") is not False:
        return "disabled"
    if not isinstance(name, str) or not name or name.startswith(("@", "text:")) or any(
            char in name for char in "*?"):
        return "unstable_or_nonliteral_name"
    if name_counts[name] != 1:
        return "repeated_name"
    full, clip = control.get("pixel_rect"), control.get("clipped_pixel_rect")
    if (control.get("visible") is not True or control.get("fully_visible") is False or not rect(full)
            or not rect(clip) or not all(math.isclose(x, y, rel_tol=1e-6, abs_tol=1e-3)
                                         for x, y in zip(full, clip))):
        return "clipped_or_unmeasured"
    # Only explicit native input barriers justify skipping an otherwise
    # visible target. Ordinary overlaps and older indexes still get probed.
    if control.get("mouse_disabled_by_tree") is True:
        return "mouse_disabled_by_tree"
    layer = control.get("canvas_layer")
    if type(layer) is int and type(modal_input_layer) is int and layer < modal_input_layer:
        return "behind_modal"
    return None


def mouse_held(steps):
    held = False
    for step in steps:
        if step["action"] == "press":
            held = True
        elif step["action"] == "release":
            held = False
    return held


def gate(assertion):
    step = {"action": "wait", "ms": 0, "expect": deepcopy(assertion["expect"])}
    if "target" in assertion:
        step["target"] = assertion["target"]
    return step


def make_variant(case, control, hover_ms):
    native = deepcopy(case["native"])
    name = control["name"]
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40] or "button"
    suffix = sha256(f"{case['id']}\0{name}".encode()).hexdigest()[:10]
    identifier = f"{case['id']}-hover-{slug}-{suffix}"
    steps = native.get("steps", [])
    mode = "quick_find" if native["page"] == "launcher" else native["page"]
    expected = native.get("expected_page", mode)
    native.setdefault("expected_initial_page", mode if steps else expected)
    if steps:
        steps.append({"action": "wait", "ms": native.get("settle_ms", DEFAULT_SETTLE_MS)})
    steps.extend(gate(assertion) for assertion in native.get("assertions", []))
    available = {"target": name, "expect": {"visible": True, "fully_visible": True, "disabled": False}}
    steps.append(gate(available))
    steps.append({"action": "hover", "target": name, "ms": hover_ms})
    native["steps"] = steps
    native["assertions"] = [{**available, "expect": {**available["expect"], "hovered": True}}]
    native["measure"] = list(dict.fromkeys([*native.get("measure", []), name]))
    label = control.get("semantic_text") or control.get("text") or name
    return {"id": identifier, "category": case.get("category", "Hover"),
            "title": f"{case.get('title', case['id'])} · Hover {label}",
            "native": native, "web": {"route": native["page"], "fixture": "godot-web"}}


def build(manifest, index, args):
    rows = {row["id"]: row for row in index["cases"]}
    if len(rows) != len(index["cases"]):
        raise ValueError("The capture index contains repeated case IDs.")
    variants, scheduled, excluded_cases = [], [], {}
    excluded_buttons = Counter()
    sources = manifest["cases"]
    sampled = set()
    if args.one_per_target:
        # Prefer a direct route. Keep manifest order when journeys are equally short.
        sources = sorted(sources, key=lambda case: len((case.get("native") or {}).get("steps", [])))
    for case in sources:
        identifier = case["id"]
        if not matches(args.case, identifier):
            continue
        native, row = case.get("native") or {}, rows.get(identifier, {})
        details = row.get("details", {})
        controls = details.get("visible_controls", [])
        mode = "quick_find" if native.get("page") == "launcher" else native.get("page")
        if mode is None or native.get("skip_reason") or native.get("skip"):
            excluded_cases[identifier] = "no_native_case"
        elif row.get("status") != "captured" or "visible_controls" not in details:
            excluded_cases[identifier] = "no_successful_visibility_index"
        elif details.get("mode") != native.get("expected_page", mode):
            excluded_cases[identifier] = "indexed_route_differs"
        elif mouse_held(native.get("steps", [])):
            excluded_cases[identifier] = "held_pointer"
        elif native.get("settled_layout") or native.get("hud_width_phase", "settled") != "settled":
            excluded_cases[identifier] = "separate_layout_gate"
        elif any(control.get("popup_visible") is True for control in controls):
            excluded_cases[identifier] = "open_popup"
        else:
            counts = Counter(control.get("name") for control in controls)
            candidates = sorted((control for control in controls if button(control)),
                                key=lambda control: str(control.get("name", "")))
            for control in candidates:
                if reason := eligibility(control, counts, details.get("modal_input_layer")):
                    excluded_buttons[reason] += 1
                elif not matches(args.target, control["name"]):
                    excluded_buttons["filtered_target"] += 1
                elif args.one_per_target and control["name"] in sampled:
                    excluded_buttons["already_sampled"] += 1
                elif args.limit is not None and len(variants) >= args.limit:
                    excluded_buttons["limit"] += 1
                else:
                    variant = make_variant(case, control, args.hover_ms)
                    sampled.add(control["name"])
                    variants.append(variant)
                    scheduled.append({"id": variant["id"], "source": identifier, "target": control["name"]})
    ids = [case["id"] for case in variants]
    if len(set(ids)) != len(ids) or any(not CAPTURE_ID.fullmatch(value) for value in ids):
        raise ValueError("The generated hover case IDs are invalid.")
    result = {**manifest, "cases": variants}
    coverage = {"generated": len(variants), "cases": scheduled, "excluded_cases": excluded_cases,
                "excluded_buttons": dict(sorted(excluded_buttons.items()))}
    return result, coverage


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--index", type=Path, action="append", required=True,
                        help="A native results.json. Repeat for each viewport and appearance.")
    parser.add_argument("--case", action="append", help="Source case ID or glob, repeat to expand.")
    parser.add_argument("--target", action="append", help="Godot node name or glob, repeat to expand.")
    parser.add_argument("--one-per-target", action="store_true",
                        help="Probe each eligible node name once per size and appearance, favoring fewer setup steps.")
    parser.add_argument("--limit", type=int, help="Maximum generated cases per viewport and appearance.")
    parser.add_argument("--hover-ms", type=int, default=0)
    parser.add_argument("--out", type=Path, required=True, help="A new destination directory.")
    args = parser.parse_args()
    if (args.limit is not None and args.limit < 1) or not 0 <= args.hover_ms <= 5000:
        parser.error("Use a positive case limit and a hover duration of 0 to 5000 milliseconds.")

    manifest = load(args.manifest)
    for pattern in args.case or []:
        if not any(fnmatchcase(case["id"], pattern) for case in manifest["cases"]):
            parser.error(f"No original case matches {pattern!r}.")
    pending = {}
    for path in args.index:
        index = load(path)
        viewport, appearance = index.get("viewport", []), index.get("appearance")
        if (len(viewport) != 2 or not all(type(value) is int and value > 0 for value in viewport)
                or appearance not in APPEARANCES or index.get("matte") != manifest["matte"]):
            parser.error(f"Invalid viewport, appearance or matte in {path}.")
        size = f"{viewport[0]}x{viewport[1]}"
        key = (size, appearance)
        if key in pending:
            parser.error(f"More than one index selected for {size} {appearance}.")
        variants, coverage = build(manifest, index, args)
        variants.update(viewports=[size], appearances=[appearance], guide_capture="godot-web")
        coverage.update(index=str(path.resolve()), index_sha256=digest(path),
                        native_revision=index.get("native_reference_revision"))
        pending[key] = variants, coverage

    args.out.mkdir(parents=True, exist_ok=False)
    overview = {"manifest": str(args.manifest.resolve()), "manifest_sha256": digest(args.manifest),
                "case_filters": args.case, "target_filters": args.target,
                "limit_per_configuration": args.limit, "hover_ms": args.hover_ms,
                "one_per_target": args.one_per_target, "configurations": {}}
    for (size, appearance), (variants, coverage) in sorted(pending.items()):
        out = args.out / size / appearance
        out.mkdir(parents=True)
        if variants["cases"]:
            write(out / "cases.json", variants)
        write(out / "coverage.json", coverage)
        overview["configurations"][f"{size}/{appearance}"] = coverage["generated"]
        print(f"{size} {appearance} · {coverage['generated']} hover cases")
    write(args.out / "coverage.json", overview)


if __name__ == "__main__":
    main()
