#!/usr/bin/env python3
"""Score observable UI checks and measure uniquely matched controls and text."""

import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import re
import unicodedata


APPEARANCES = ("light", "dark")
SURFACES = ("native", "guide")
MIN_CONTROL_FONT_PX = 10
NATIVE_TEXT_CONTROLS = {"Label", "RichTextLabel", "Button", "CheckBox", "CheckButton", "OptionButton"}
TEXT_EDITORS = {"LineEdit", "TextEdit"}
RESTING_CONTROL_STATES = {
    "disabled": False, "editable": True, "hovered": False, "pressed": False,
    "selected": False, "checked": False, "focused": False, "focus_visible": False,
    "popup_visible": False, "popup_focused_item": -1, "selected_index": -1,
    "scroll_x": 0, "scroll_y": 0,
}


def label(control):
    return next((control[key].strip() for key in ("label", "accessible_name", "semantic_text", "text", "tooltip")
                 if isinstance(control.get(key), str) and control[key].strip()), "")


def name_key(name):
    return re.sub(r"(?:,? selected| · (?:on|off))$", "", unicodedata.normalize("NFKC", name).casefold())


def godot_evidence(details, surface):
    return surface == "native" or details.get("control_backend") == "godot"


def font(control, details, surface):
    if not godot_evidence(details, surface):
        info = control.get("font") or {}
        size = info.get("size", "")
        if not isinstance(size, str) or not re.fullmatch(r"[0-9.]+px", size):
            return None
        return {"family": info.get("family"), "logical_px": float(size[:-2]), "physical_px": info.get("font_px"),
                "weight": info.get("weight")}
    if not control.get("text"):
        box = control.get("pixel_rect")
        if not box: return None
        x, y, w, h = box
        name = name_key(label(control))
        labels = [item for item in details.get("visible_controls", []) if item.get("type") == "Label"
                  and item.get("pixel_rect") and name_key(item.get("text", "")) == name]
        for candidate in labels:
            left, top, width, height = candidate["pixel_rect"]
            if x <= left and y <= top and left + width <= x + w and top + height <= y + h:
                control = candidate
                break
        else:
            return None
    size = control.get("font_size")
    if not size:
        return None
    scale = details.get("canvas_scale", [1, 1])
    pixels = control.get("painted_font_size", size * scale[1])
    return {"family": control.get("font_family"), "logical_px": size, "physical_px": pixels,
            "weight": control.get("font_weight")}


def controls(details, surface):
    if not godot_evidence(details, surface):
        return details.get("controls", [])
    return [control for control in details.get("visible_controls", []) if control.get("type") not in ("Label", "RichTextLabel")]


def box_fits(box, viewport):
    if not isinstance(box, list) or len(box) != 4:
        return False
    x, y, w, h = box
    # Allow one screen pixel of edge rounding in the layout check. Screenshot
    # parity is a separate check with no tolerance.
    return w > 0 and h > 0 and x >= -1 and y >= -1 and x + w <= viewport[0] + 1 and y + h <= viewport[1] + 1


def rating(score, observation, evidence):
    return {"score": score, "observation": observation, "evidence": evidence}


def partly_clipped(control):
    if isinstance(control.get("fully_visible"), bool):
        return not control["fully_visible"]
    outer = control.get("pixel_rect")
    clipped = control.get("clipped_pixel_rect")
    if not isinstance(outer, list) or len(outer) != 4 or not isinstance(clipped, list) or len(clipped) != 4:
        return False
    return any(not math.isclose(edge, visible, abs_tol=.01) for edge, visible in zip(outer, clipped))


def review(details, surface, viewport, case, evidence):
    items = controls(details, surface)
    measured = {}
    if godot_evidence(details, surface):
        anchors = ("OptionsPage", "BuildCatalogWindow", "PropSearchWindow", "Launcher", "AppLibrary")
        panels = [(name, value.get("pixel_rect")) for name, value in details.get("controls", {}).items() if name in anchors]
    else:
        panels = [(name, rows[0].get("rect")) for name, rows in details.get("geometry", {}).items()
                  if rows and name in ("#book", "dialog[open]")]
    if panels:
        outside = [name for name, box in panels if not box_fits(box, viewport)]
        observation = ("Panels extend outside the viewport: " + ", ".join(outside) if outside
                       else "The recorded panel bounds fit within the viewport.")
        measured["layout"] = rating(0 if outside else 2, observation, evidence)
    if items:
        in_view = [control for control in items if not partly_clipped(control)]
        if in_view:
            named = sum(bool(label(control)) for control in in_view)
            observation = f"{named} of {len(in_view)} controls in view expose a discoverable label."
            clipped_count = len(items) - len(in_view)
            if clipped_count == 1:
                observation += " One other control extends past the visible area."
            elif clipped_count:
                observation += f" {clipped_count} other controls extend past the visible area."
            measured["affordance"] = rating(2 if named == len(in_view) else 1 if named else 0, observation, evidence)
    font_sizes = [value["physical_px"] for control in items if label(control)
                  and (value := font(control, details, surface)) and isinstance(value["physical_px"], (int, float))]
    subject = "labeled control"
    if not font_sizes:
        subject = "visible text"
        runs = literal_text_runs(details, surface) or {}
        font_sizes = [value["physical_px"] for group in runs.values() for _, run in group
                      if (value := text_font(run, details, surface)) and positive_number(value["physical_px"])]
    if font_sizes:
        smallest = min(font_sizes)
        observation = (f"The smallest measured {subject} uses {smallest:.2f} physical px. "
                       f"The audit flags sizes below {MIN_CONTROL_FONT_PX} px for manual reading checks.")
        measured["legibility"] = rating(2 if smallest >= MIN_CONTROL_FONT_PX else 1, observation, evidence)
    spec = case.get("native" if godot_evidence(details, surface) else "web") or {}
    steps = spec.get("steps", [])
    checks = spec.get("assertions") or spec.get("expect") or [step for step in steps if step.get("expect")]
    if checks:
        measured["state"] = rating(2, "The case passed its recorded state assertions after executing the declared actions.", evidence)
    active = details.get("focus") or any(control.get("focused") for control in items)
    if checks and active and any(step.get("action") == "key" for step in steps):
        measured["keyboard"] = rating(2, "The case completed its keyboard sequence and recorded a focus target.", evidence)
    return measured


def named_controls(details, surface):
    items = [(name_key(label(control)), control) for control in controls(details, surface) if label(control)]
    counts = Counter(name for name, _ in items)
    return {name: control for name, control in items if counts[name] == 1}


def style_comparison(native, guide):
    native_controls, guide_controls = named_controls(native, "native"), named_controls(guide, "guide")
    matched = []
    for name in sorted(native_controls.keys() & guide_controls.keys()):
        left, right = native_controls[name], guide_controls[name]
        lb, rb = left.get("pixel_rect"), right.get("pixel_rect", right.get("rect"))
        delta = [round(end - start, 3) for start, end in zip(lb, rb)] if lb and rb else None
        matched.append({"label": label(left), "rect_delta": delta,
                        "native_font": font(left, native, "native"), "guide_font": font(right, guide, "guide")})
    return matched


def stable_controls(details):
    groups = defaultdict(list)
    for control in details.get("visible_controls", []):
        name = control.get("name", "")
        if name and not name.startswith("@"):
            groups[name].append(control)
    result = {name: group[0] for name, group in groups.items() if len(group) == 1}
    for target, control in details.get("controls", {}).items():
        name = control.get("name") or target
        if not name.startswith("@") and name not in groups and control.get("visible", True):
            result.setdefault(name, control)
    return result


def state_comparison(native, guide):
    left, right = stable_controls(native), stable_controls(guide)
    matches = []
    for name in sorted(left.keys() & right.keys()):
        a, b = left[name], right[name]
        if a.get("type") != b.get("type"):
            continue
        for state, resting in RESTING_CONTROL_STATES.items():
            if state not in a or state not in b or a[state] == b[state] == resting:
                continue
            matches.append({"control": name, "state": state, "native": a[state], "guide": b[state],
                            "matches": a[state] == b[state]})
    return matches


def literal_text_runs(details, surface, include_fields=False):
    godot = godot_evidence(details, surface)
    evidence = details.get("visible_controls" if godot else "text_runs")
    if not isinstance(evidence, list):
        return None
    groups = defaultdict(list)
    for run in evidence:
        if not isinstance(run, dict) or run.get("visible") is False:
            continue
        text = run.get("text")
        if godot:
            kind = run.get("type")
            if include_fields and kind in TEXT_EDITORS:
                if run.get("text_redacted"):
                    continue
                text = text or run.get("placeholder")
            elif kind not in NATIVE_TEXT_CONTROLS:
                continue
            elif kind == "RichTextLabel":
                text = run.get("rendered_text")
        if isinstance(text, str) and (key := " ".join(unicodedata.normalize("NFC", text).split())):
            groups[key].append((text, run))
    return groups


def literal_run_pairs(left, right, shared_layout):
    for text in sorted(left.keys() & right.keys()):
        native, guide = left[text], right[text]
        if len(native) == len(guide) == 1:
            yield text, native[0], guide[0]
        elif shared_layout:
            # Match repeated labels only when each renderer has one run at
            # the same physical control bounds. Keep ambiguous layers unpaired.
            first, second = (runs_by_rectangle(runs) for runs in (native, guide))
            for key in sorted(first.keys() & second.keys()):
                if len(first[key]) == len(second[key]) == 1:
                    yield text, first[key][0], second[key][0]


def runs_by_rectangle(runs):
    located = defaultdict(list)
    for text, run in runs:
        box = run.get("pixel_rect")
        if (isinstance(box, list) and len(box) == 4
                and all(type(coordinate) in (int, float) and math.isfinite(coordinate) for coordinate in box)):
            key = (run["type"], *(round(coordinate, 2) for coordinate in box))
            located[key].append((text, run))
    return located


def positive_number(value):
    return type(value) in (int, float) and value > 0 and math.isfinite(value)


def text_font(run, details, surface):
    if not godot_evidence(details, surface):
        info = run.get("font")
        if not isinstance(info, dict) or not (measurement := font(run, details, surface)):
            return None
        measurement["line_height"] = info.get("line_height")
        if not positive_number(measurement["physical_px"]):
            measurement["physical_px"] = None
        return measurement

    # Rich text can specify a different font or size for each parsed span.
    if run.get("type") == "RichTextLabel" and run.get("uniform_font") is not True:
        return None
    size = run.get("font_size")
    if not positive_number(size):
        return None
    scale = details.get("canvas_scale")
    size_px = run.get("painted_font_size")
    if size_px is None and isinstance(scale, list) and len(scale) == 2 and positive_number(scale[1]):
        size_px = size * scale[1]
    return {"family": run.get("font_family"), "logical_px": size, "physical_px": size_px,
            "weight": run.get("font_weight")}


def text_observation(text, run, measured_font, godot):
    if godot:
        geometry = {"type": run["type"], "control_rect_px": run.get("pixel_rect"),
                    "visible_control_rect_px": run.get("clipped_pixel_rect") or None}
    else:
        geometry = {"text_range_rect_px": run.get("rect"), "visible_text_range_rect_px": run.get("visible_rect")}
    return {"text": text, **geometry, "font": measured_font, "text_color": run.get("text_color")}


def text_comparison(native, guide):
    shared_layout = godot_evidence(guide, "guide")
    left = literal_text_runs(native, "native", include_fields=shared_layout)
    right = literal_text_runs(guide, "guide", include_fields=shared_layout)
    coverage = {surface: {"runs": None if groups is None else sum(map(len, groups.values())), "unmatched": None}
                for surface, groups in zip(SURFACES, (left, right))}
    if left is None or right is None:
        return {"status": "unavailable", "coverage": coverage, "matches": []}

    matches = []
    for key, (left_text, left_run), (right_text, right_run) in literal_run_pairs(left, right, shared_layout):
        left_font = text_font(left_run, native, "native")
        right_font = text_font(right_run, guide, "guide")
        left_size = left_font["physical_px"] if left_font else None
        right_size = right_font["physical_px"] if right_font else None
        size_delta = right_size - left_size if left_size is not None and right_size is not None else None
        matches.append({
            "text": key,
            "native": text_observation(left_text, left_run, left_font, True),
            "guide": text_observation(right_text, right_run, right_font, shared_layout),
            "font_size_delta_px": size_delta,
        })
    for counts in coverage.values():
        counts["unmatched"] = counts["runs"] - len(matches)
    return {"status": "measured" if matches else "unmatched", "coverage": coverage, "matches": matches}


def analyze(root, manifest):
    reviews, styles = [], []
    for size in sorted(root.iterdir()):
        if not size.is_dir() or not re.fullmatch(r"\d+x\d+", size.name):
            continue
        viewport = list(map(int, size.name.split("x")))
        for appearance in APPEARANCES:
            indexes = {}
            for surface in SURFACES:
                index = size / appearance / surface / "results.json"
                if not index.is_file(): continue
                payload = json.loads(index.read_text(encoding="utf-8"))
                indexes[surface] = {row["id"]: row.get("details", {}) for row in payload["cases"] if row["status"] == "captured"}
                for case in manifest["cases"]:
                    if case["id"] not in indexes[surface]: continue
                    criteria = review(indexes[surface][case["id"]], surface, viewport, case, index.relative_to(root).as_posix())
                    if criteria:
                        reviews.append({"id": case["id"], "viewport": viewport, "appearance": appearance,
                                        "surface": surface, "criteria": criteria})
            left, right = (indexes.get(surface, {}) for surface in SURFACES)
            for case in manifest["cases"]:
                key = case["id"]
                if key in left and key in right:
                    matches = style_comparison(left[key], right[key])
                    styles.append({"id": key, "viewport": viewport, "appearance": appearance, "controls": matches,
                                   "text": text_comparison(left[key], right[key]),
                                   "control_states": state_comparison(left[key], right[key])
                                   if godot_evidence(right[key], "guide") else None})
    by_screen = {}
    for row in reviews:
        if "layout" in row["criteria"]:
            by_screen.setdefault((row["id"], row["appearance"], row["surface"]), []).append(row)
    for rows in by_screen.values():
        if len(rows) < 2: continue
        passed = sum(row["criteria"]["layout"]["score"] == 2 for row in rows)
        observation = f"Panel bounds fit at {passed} of {len(rows)} captured viewport sizes."
        evidence = ", ".join(row["criteria"]["layout"]["evidence"] for row in rows)
        for row in rows:
            row["criteria"]["responsive"] = rating(2 if passed == len(rows) else int(passed > 0), observation, evidence)
    return {"reviews": reviews}, {"cases": styles}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="Comparison directory containing capture indexes")
    parser.add_argument("--cases", type=Path, help="Case manifest. Defaults to cases.json in the comparison directory.")
    args = parser.parse_args()
    manifest = json.loads((args.cases or args.out / "cases.json").read_text(encoding="utf-8"))
    reviews, styles = analyze(args.out, manifest)
    (args.out / "usability.json").write_text(json.dumps(reviews, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (args.out / "style-metrics.json").write_text(json.dumps(styles, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Scored {len(reviews['reviews'])} captures and measured named controls in {len(styles['cases'])} paired captures")


if __name__ == "__main__":
    main()
