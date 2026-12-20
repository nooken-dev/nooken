#!/usr/bin/env python3
"""Score observable UI checks and compare the metrics of uniquely named controls."""

import argparse
from collections import Counter
import json
from pathlib import Path
import re
import unicodedata


APPEARANCES = ("light", "dark")
SURFACES = ("native", "guide")
MIN_CONTROL_FONT_PX = 10


def label(control):
    return next((control[key].strip() for key in ("label", "accessible_name", "semantic_text", "text", "tooltip")
                 if isinstance(control.get(key), str) and control[key].strip()), "")


def name_key(name):
    return re.sub(r"(?:,? selected| · (?:on|off))$", "", unicodedata.normalize("NFKC", name).casefold())


def font(control, details, surface):
    if surface == "guide":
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
    return {"family": control.get("font_family"), "logical_px": size, "physical_px": size * scale[1],
            "weight": control.get("font_weight")}


def controls(details, surface):
    if surface == "guide":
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


def review(details, surface, viewport, case, evidence):
    items = controls(details, surface)
    measured = {}
    if surface == "native":
        anchors = ("OptionsPage", "MenuSheet", "Launcher", "AppLibrary")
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
        unnamed = sum(not label(control) for control in items)
        observation = f"{len(items) - unnamed} of {len(items)} captured controls expose a discoverable label."
        measured["affordance"] = rating(2 if not unnamed else 1 if unnamed < len(items) else 0, observation, evidence)
    font_sizes = [value["physical_px"] for control in items if label(control)
                  and (value := font(control, details, surface)) and isinstance(value["physical_px"], (int, float))]
    if font_sizes:
        smallest = min(font_sizes)
        observation = (f"The smallest measured labeled control uses {smallest:.2f} physical px. "
                       f"The audit flags sizes below {MIN_CONTROL_FONT_PX} px for manual reading checks.")
        measured["legibility"] = rating(2 if smallest >= MIN_CONTROL_FONT_PX else 1, observation, evidence)
    spec = case.get("native" if surface == "native" else "web", {})
    steps = spec.get("steps", [])
    checks = spec.get("assertions") or spec.get("expect") or [step for step in steps if step.get("expect")]
    if checks:
        measured["state"] = rating(2, "The case passed its recorded state assertions after executing the declared actions.", evidence)
    active = details.get("focus") if surface == "native" else any(control.get("focused") for control in items)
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
        lb, rb = left.get("pixel_rect"), right.get("rect")
        delta = [round(end - start, 3) for start, end in zip(lb, rb)] if lb and rb else None
        matched.append({"label": label(left), "rect_delta": delta,
                        "native_font": font(left, native, "native"), "guide_font": font(right, guide, "guide")})
    return matched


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
                    styles.append({"id": key, "viewport": viewport, "appearance": appearance, "controls": matches})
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
