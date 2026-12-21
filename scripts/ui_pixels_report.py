#!/usr/bin/env python3
"""Compare Puffin Bay game and offline guide screenshots. PNG decoding requires Pillow."""

import argparse
from collections import Counter
from html import escape
from io import BytesIO
import json
from pathlib import Path
import re
from urllib.parse import quote


APPEARANCES = ("light", "dark")
SOURCES = {"native": ("native", "Game"), "guide": ("web", "Offline guide")}
STATUSES = {
    "exact": "Exact RGBA match",
    "different": "Pixel differences",
    "matte-only": "Matte only",
    "expected-unpaired": "Expected unpaired state",
    "missing": "Missing evidence",
    "malformed": "Malformed evidence",
    "dimension-mismatch": "Dimension mismatch",
    "capture-error": "Capture failed",
}
CRITERIA = {
    "layout": ("Layout", "Check alignment, grouping and clipping at the recorded viewport and scroll position."),
    "hierarchy": ("Hierarchy", "Identify the screen title, current location and primary action from their placement and emphasis."),
    "legibility": ("Legibility", "Read labels and values at 100% scale. Record contrast measurements and any truncation."),
    "affordance": ("Affordance", "Find the controls for the intended task and identify icon actions by their names."),
    "state": ("Interaction state", "Check whether selection, hover, focus, errors and disabled controls are distinguishable in the states exercised."),
    "responsive": ("Responsive behavior", "Compare the wide and narrow captures. Check whether scrolling, reflow and navigation keep controls reachable."),
    "keyboard": ("Keyboard access", "Exercise Tab, activation, arrow keys and Back where applicable. Record visible focus, order and where focus returns."),
}
REVIEW_SCALE = {0: "Fails the check", 1: "Meets part of the check", 2: "Meets the check"}


def read_json(path):
    def reject_constant(value):
        raise ValueError(f"Invalid JSON value {value}")

    return json.loads(path.read_text(encoding="utf-8-sig"), parse_constant=reject_constant)


def size_name(viewport):
    return f"{viewport[0]}x{viewport[1]}"


def viewport_size(value):
    if isinstance(value, str) and re.fullmatch(r"[1-9][0-9]*x[1-9][0-9]*", value):
        value = [int(part) for part in value.split("x")]
    if not isinstance(value, list) or len(value) != 2 or any(type(n) is not int or n <= 0 for n in value):
        raise ValueError(f"Expected a positive WIDTHxHEIGHT viewport, got {value!r}")
    return tuple(value)


def matte_color(value):
    if not isinstance(value, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", value):
        raise ValueError(f"Expected an opaque #RRGGBB matte, got {value!r}")
    return value.lower()


def capture_appearances(manifest):
    selected = manifest.get("appearances", APPEARANCES)
    if (not isinstance(selected, (list, tuple)) or not selected or any(value not in APPEARANCES for value in selected)
            or len(set(selected)) != len(selected)):
        raise ValueError("Manifest appearances must select light, dark, or both")
    return tuple(selected)


def unavailable_reason(target):
    if target is None:
        return "The case manifest declares no counterpart on this surface"
    for key in ("skip", "skip_reason", "unavailable"):
        reason = target.get(key)
        if isinstance(reason, str) and reason.strip():
            return reason
    return None


def read_manifest(path):
    manifest = read_json(path)
    if not isinstance(manifest, dict) or not isinstance(manifest.get("cases"), list) or not manifest["cases"]:
        raise ValueError("Case manifest must provide a nonempty cases list")
    manifest["matte"] = matte_color(manifest.get("matte"))
    if not isinstance(manifest.get("viewports", []), list):
        raise ValueError("Manifest viewports must be a list of sizes")
    seen = set()
    for case in manifest["cases"]:
        case_id = case.get("id") if isinstance(case, dict) else None
        if not isinstance(case_id, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", case_id):
            raise ValueError(f"Invalid case ID {case_id!r}")
        if case_id.lower() in seen:
            raise ValueError(f"Duplicate case ID {case_id!r}")
        seen.add(case_id.lower())
        for field in ("title", "category", "boundary"):
            if field in case and (not isinstance(case[field], str) or not case[field].strip()):
                raise ValueError(f"Case {case_id!r} needs a nonempty string for {field}")
        for key, route in (("native", "page"), ("web", "route")):
            target = case.get(key)
            if target is not None and (not isinstance(target, dict)
                                       or not unavailable_reason(target) and not isinstance(target.get(route), str)):
                raise ValueError(f"Case {case_id!r} has an invalid {key}.{route}")
        if not case.get("boundary") and any(unavailable_reason(case.get(key)) for key in ("native", "web")):
            raise ValueError(f"Case {case_id!r} needs both capture routes or a boundary reason")
    return manifest


def read_reviews(path, case_ids, viewports):
    raw = read_json(path)
    if not isinstance(raw, dict) or not isinstance(raw.get("reviews"), list):
        raise ValueError("Review file must provide a reviews list")
    result = {}
    for row in raw["reviews"]:
        if not isinstance(row, dict):
            raise ValueError("Each review must identify a case, viewport, appearance and surface")
        viewport = viewport_size(row.get("viewport"))
        entry = (row.get("id"), viewport, row.get("appearance"), row.get("surface"))
        case_id, _, appearance, surface = entry
        if (not isinstance(case_id, str) or case_id not in case_ids or viewport not in viewports
                or appearance not in APPEARANCES or surface not in tuple(SOURCES)):
            raise ValueError(f"Review does not identify a known case, viewport, appearance and surface: {entry!r}")
        if entry in result:
            raise ValueError(f"Duplicate review for {entry!r}")
        criteria = row.get("criteria")
        if not isinstance(criteria, dict) or not criteria:
            raise ValueError(f"Review for {entry!r} needs criteria")
        for name, rating in criteria.items():
            if (name not in CRITERIA or not isinstance(rating, dict)
                    or type(rating.get("score")) is not int or rating["score"] not in REVIEW_SCALE
                    or any(not isinstance(rating.get(key), str) or not rating[key].strip()
                           for key in ("observation", "evidence"))):
                raise ValueError(f"Invalid review for {entry!r} criterion {name!r}. Supply a score, observation and evidence")
        result[entry] = criteria
    return result


def read_capture_index(folder, viewport, appearance, matte):
    metadata = {}
    try:
        data = read_json(folder / "results.json")
        if not isinstance(data, dict) or not isinstance(data.get("cases"), list):
            raise ValueError("Expected an object with a cases list")
        metadata = {key: value for key, value in data.items() if key != "cases"}
        if isinstance(data.get("error"), str) and data["error"]:
            return {}, ("error", data["error"]), metadata
        actual_viewport = viewport_size(data.get("viewport"))
        if actual_viewport != viewport:
            reason = f"Capture index declares {size_name(actual_viewport)} for {size_name(viewport)}"
            return {}, ("dimension-mismatch", reason), metadata
        if data.get("appearance") != appearance:
            raise ValueError(f"Capture index declares {data.get('appearance')!r} for {appearance} appearance")
        actual_matte = matte_color(data.get("matte"))
        if matte is not None and actual_matte != matte:
            raise ValueError(f"Capture index declares {data['matte']} for matte {matte}")
        cases = {}
        for entry in data["cases"]:
            if not isinstance(entry, dict) or not isinstance(entry.get("id"), str) or not entry["id"]:
                raise ValueError("Capture index contains an entry without a case ID")
            if entry["id"] in cases:
                raise ValueError(f"Capture index repeats case {entry['id']!r}")
            cases[entry["id"]] = entry
    except FileNotFoundError:
        return {}, ("missing", "Capture index results.json is missing"), metadata
    except (OSError, ValueError) as error:
        return {}, ("malformed", f"Cannot read capture index: {error}"), metadata
    return cases, None, metadata


def inspect_capture(root, folder, viewport, case_id, target, index):
    from PIL import Image

    info = {"requested": target}

    def finish(status, reason):
        return dict(info, status=status, reason=reason), None, None

    if reason := unavailable_reason(target):
        return finish("unrequested", reason)
    entries, problem, _ = index
    if problem:
        return finish(*problem)
    entry = entries.get(case_id)
    if entry is None:
        return finish("missing", "No result for this case in the capture index")
    if "details" in entry:
        info["details"] = entry["details"]
    status = entry.get("status")
    if status in ("skipped", "error"):
        reason = entry.get("reason")
        return finish(status, reason if isinstance(reason, str) and reason else "The capture tool supplied no reason")
    if status != "captured" or not isinstance(entry.get("path"), str):
        return finish("malformed", "Capture index needs a capture status and a path for a captured image")
    path = folder / entry["path"]
    try:
        resolved = path.resolve()
        if (Path(entry["path"]).is_absolute() or path.suffix.lower() != ".png"
                or not resolved.is_relative_to(folder.resolve()) or not resolved.is_relative_to(root.resolve())):
            return finish("malformed", "Capture path must name a PNG inside its capture folder")
        raw = resolved.read_bytes()
        info["path"] = resolved.relative_to(root.resolve()).as_posix()
        with Image.open(BytesIO(raw), formats=("PNG",)) as image:
            info["size"] = list(image.size)
            info["mode"] = image.mode
            if raw[24] > 8:
                return finish("malformed", "PNG uses channels wider than 8 bits")
            image.verify()
        if tuple(info["size"]) != viewport:
            actual = size_name(info["size"])
            expected = size_name(viewport)
            return finish("dimension-mismatch", f"PNG is {actual} at a declared {expected} viewport")
        with Image.open(BytesIO(raw), formats=("PNG",)) as image:
            if image.is_animated:
                return finish("malformed", "Expected a single screenshot frame")
            return dict(info, status="captured"), image.convert("RGBA"), raw
    except FileNotFoundError:
        return finish("missing", f"Screenshot file {entry['path']!r} is missing")
    except (Image.DecompressionBombError, OSError, RuntimeError, ValueError, SyntaxError) as error:
        return finish("malformed", f"Cannot decode PNG: {error}")


def maximum_channel_error(left, right):
    from PIL import ImageChops

    red, green, blue, alpha = ImageChops.difference(left, right).split()
    rgb = ImageChops.lighter(ImageChops.lighter(red, green), blue)
    return ImageChops.lighter(rgb, alpha)


CHANGED = [0] + [255] * 255


def difference_mask(left, right):
    return maximum_channel_error(left, right).point(CHANGED)


def change_metrics(changes):
    bounds = changes.getbbox()
    return {"total_pixels": changes.width * changes.height,
            "changed_pixels": changes.histogram()[255], "bounds": list(bounds) if bounds else None}


def save_diff(image, changes, path):
    heatmap = image.convert("L").point([16 + value // 5 for value in range(256)]).convert("RGB")
    heatmap.paste("#ff2fa8", (0, 0, *image.size), changes)
    path.parent.mkdir(parents=True, exist_ok=True)
    heatmap.save(path)


def compare_images(native, guide, matte, path):
    from PIL import Image

    if native.mode != "RGBA" or guide.mode != "RGBA" or native.size != guide.size:
        raise ValueError("Pixel comparison needs equal-size RGBA images")
    error = maximum_channel_error(native, guide)
    changes = error.point(CHANGED)
    histogram = error.histogram()
    background = Image.new("RGBA", native.size, matte)
    non_matte = {
        name: difference_mask(image, background).histogram()[255]
        for name, image in (("native", native), ("guide", guide))
    }
    save_diff(native, changes, path)
    return dict(change_metrics(changes), non_matte_pixels=non_matte,
                channel_error={"one_to_three": sum(histogram[1:4]),
                               "four_or_more": sum(histogram[4:]), "maximum": error.getextrema()[1]})


def baseline_asset(root, group, source, case_id):
    file = group / "baseline" / source / f"{case_id}.png"
    if file.resolve() != root.resolve() / file.relative_to(root):
        raise ValueError("Baseline evidence must be written inside the report directory")
    return file


def baseline_fixture_limits(case, previous, indexes, baseline_indexes):
    if previous is None:
        yield "The baseline case instructions are unavailable"
    elif any(case.get(key) != previous.get(key) for key in ("native", "web", "boundary")):
        yield "The case instructions differ between runs"
    current_matte = matte_color(indexes["guide"][2]["matte"])
    if any(matte_color(index[2]["matte"]) != current_matte for index in baseline_indexes.values()):
        yield "The capture mattes differ between runs"
    for key, label in (("browser", "Browser versions"), ("clock", "Guide capture clocks")):
        if indexes["guide"][2].get(key) != baseline_indexes["guide"][2].get(key):
            yield f"{label} differ between runs"
    if indexes["guide"][2].get("sample_fps", 0) != baseline_indexes["guide"][2].get("sample_fps", 0):
        yield "The sampled frame rates differ between runs"


def baseline_frame_limit(case, previous, before, after):
    browser = ((previous or {}).get("web") or {}, case.get("web") or {})
    observed = (before, after)
    frames = tuple(details.get("frame") if isinstance(details.get("frame"), dict) else {} for details in observed)
    if any(frame.get("mode") == "timed" or spec.get("settle_ms") == 0 and not spec.get("settled")
           for frame, spec in zip(frames, browser)):
        return "The guide captures sampled live motion without a verified matching phase"
    # Older layout captures expose the replay action but have no frame evidence.
    layout_demo = any(control.get("label") == "Replay window layout"
                      for details in observed for control in details.get("controls", []) if isinstance(control, dict))
    if not layout_demo and not any(spec.get("settled") for spec in browser):
        return None
    signatures = []
    for frame, spec in zip(frames, browser):
        selectors = spec.get("settled")
        markers = frame.get("markers", {})
        if (frame.get("mode") != "settled" or frame.get("stable") is not True or frame.get("active_animations") != 0
                or not selectors or not isinstance(markers, dict) or set(markers) != set(selectors)
                or any(not isinstance(rects, list) or not rects for rects in markers.values())):
            return "The guide animation phase was not verified in both captures"
        signatures.append({selector: len(rects) for selector, rects in markers.items()})
    if signatures[0] != signatures[1]:
        return "The guide settled-frame markers differ between runs"
    return None


def native_frame_limit(case, previous, before, after):
    layouts = [(spec.get("native") or {}).get("settled_layout") for spec in (previous or {}, case)]
    if not any(layouts):
        return None
    if not layouts[0] or layouts[0] != layouts[1]:
        return "The native layout phase was not requested in both captures"
    counts = []
    for layout, details in zip(layouts, (before, after)):
        frame = details.get("frame")
        if (not isinstance(frame, dict) or frame.get("mode") != "settled" or frame.get("stable") is not True
                or frame.get("active_animations") != 0 or frame.get("layout") != layout):
            return "The native layout phase was not verified in both captures"
        counts.append(frame.get("windows_in_final_layout"))
    if not all(isinstance(count, int) and count > 0 for count in counts) or counts[0] != counts[1]:
        return "The native settled layouts have different window counts"
    return None


def compare_baseline(case, row, images, root, group, indexes, baseline):
    case_id = case["id"]
    viewport = tuple(row["viewport"])
    previous = baseline["cases"].get(case_id)
    previous_group = baseline["root"] / size_name(viewport) / row["appearance"]
    before_images = {}
    before_details = {}
    result = {}
    for source, (manifest_key, _) in SOURCES.items():
        target = (previous if previous is not None else case).get(manifest_key)
        capture, before_images[source], raw = inspect_capture(
            baseline["root"], previous_group / source, viewport, case_id, target, baseline["indexes"][source])
        capture.pop("path", None)
        before_details[source] = capture.pop("details", {}) or {}
        if "frame" in before_details[source]:
            capture["frame"] = before_details[source]["frame"]
        if raw is not None:
            file = baseline_asset(root, group, source, case_id)
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(raw)
            capture["path"] = file.relative_to(root).as_posix()
        result[source] = capture

    for source, diff_folder in (("native", "diff-native"), ("guide", "diff")):
        before, after = before_images[source], images[source]
        if before is None or after is None:
            continue
        file = baseline_asset(root, group, diff_folder, case_id)
        changes = difference_mask(before, after)
        save_diff(before, changes, file)
        result[f"{source}_change"] = dict(change_metrics(changes), diff=file.relative_to(root).as_posix())

    before_native, after_native = before_images["native"], images["native"]
    before_guide = before_images["guide"]
    comparison = row.get("comparison")
    if comparison and before_native is not None and before_guide is not None and not (previous or {}).get("boundary"):
        native_changed = result["native_change"]["changed_pixels"]
        before_count = difference_mask(before_native, before_guide).histogram()[255]
        after_count = comparison["changed_pixels"]
        limits = list(baseline_fixture_limits(case, previous, indexes, baseline["indexes"]))
        if reason := baseline_frame_limit(case, previous, before_details["guide"], row["guide"].get("details", {})):
            limits.append(reason)
        if reason := native_frame_limit(case, previous, before_details["native"], row["native"].get("details", {})):
            limits.append(reason)
        if native_changed:
            limits.append(f"The game reference changed by {native_changed:,} pixels")
        if not comparison["non_matte_pixels"]["native"]:
            limits.append("The updated game reference contains only the capture matte")
        result["game_guide_delta"] = {
            "before_changed_pixels": before_count,
            "after_changed_pixels": after_count,
            "changed_pixels_delta": after_count - before_count,
            "native_changed_pixels": native_changed,
            "controlled": not limits,
            "limits": limits,
        }
    return result


def review_data(review):
    status = "unreviewed"
    if review:
        status = "reviewed" if len(review) == len(CRITERIA) else "partial"
    return {"status": status, "criteria": review}


def collect_results(manifest, root, sizes=(), review_path=None, baseline_path=None):
    viewports = set(sizes)
    viewports.update(viewport_size(value) for value in manifest.get("viewports", []))
    viewports.update(viewport_size(path.name) for path in root.iterdir()
                     if path.is_dir() and re.fullmatch(r"[1-9][0-9]*x[1-9][0-9]*", path.name))
    viewports = sorted(viewports, reverse=True)
    matte = manifest["matte"]
    cases = manifest["cases"]
    appearances = capture_appearances(manifest)
    reviews = read_reviews(review_path, {case["id"] for case in cases}, viewports) if review_path else {}
    baseline_cases = {}
    baseline_problem = None
    if baseline_path is not None:
        if not baseline_path.is_dir() or baseline_path.resolve() == root.resolve():
            raise ValueError("The baseline must be a separate capture directory")
        try:
            baseline_cases = {case["id"]: case for case in read_manifest(baseline_path / "cases.json")["cases"]}
        except (OSError, ValueError):
            baseline_problem = "Baseline case instructions could not be read. Treat the reported deltas as observations."
    rows = []
    capture_sets = []
    for viewport in viewports:
        for appearance in appearances:
            group = root / size_name(viewport) / appearance
            indexes = {source: read_capture_index(group / source, viewport, appearance, matte) for source in SOURCES}
            baseline = None
            if baseline_path is not None:
                previous = baseline_path / size_name(viewport) / appearance
                baseline_indexes = {source: read_capture_index(previous / source, viewport, appearance, None)
                                    for source in SOURCES}
                baseline = {"root": baseline_path, "cases": baseline_cases, "indexes": baseline_indexes}
            sources = {}
            for source, (_, problem, metadata) in indexes.items():
                index_path = group / source / "results.json"
                sources[source] = {
                    "path": index_path.relative_to(root).as_posix() if index_path.is_file() else None,
                    "metadata": metadata,
                    "issue": {"status": problem[0], "reason": problem[1]} if problem else None,
                }
            capture_sets.append({"viewport": list(viewport), "appearance": appearance, "sources": sources})
            for case in cases:
                row = compare_case(case, root, group, viewport, appearance, matte, indexes, reviews, baseline)
                rows.append(row)
    summary = Counter(row["status"] for row in rows)
    source_issues = sum(row[source]["status"] not in ("captured", "unrequested")
                        for row in rows for source in SOURCES)
    result = {
        "schema": 1,
        "matte": matte,
        "guide_capture": manifest.get("guide_capture", "html"),
        "viewports": [list(viewport) for viewport in viewports],
        "capture_sets": capture_sets,
        "cases": rows,
        "summary": {status: summary[status] for status in STATUSES},
        "source_issues": source_issues,
        "criteria": {key: {"name": name, "check": rule} for key, (name, rule) in CRITERIA.items()},
        "review_scale": REVIEW_SCALE,
    }
    if baseline_path is not None:
        evidence = [row["baseline"] for row in rows if "baseline" in row]
        result["baseline"] = {
            "native_pairs": sum("native_change" in item for item in evidence),
            "guide_pairs": sum("guide_change" in item for item in evidence),
            "controlled_deltas": sum(item.get("game_guide_delta", {}).get("controlled", False) for item in evidence),
            "manifest_issue": baseline_problem,
        }
    return result


def compare_case(case, root, group, viewport, appearance, matte, indexes, reviews, baseline=None):
    case_id = case["id"]
    row = {
        "id": case_id,
        "title": case.get("title", case_id.replace("-", " ").replace("_", " ").capitalize()),
        "category": case.get("category"),
        "viewport": list(viewport),
        "appearance": appearance,
        "reviews": {source: review_data(reviews.get((case_id, viewport, appearance, source), {})) for source in SOURCES},
    }
    images = {}
    for source, (manifest_key, _) in SOURCES.items():
        row[source], images[source], _ = inspect_capture(root, group / source, viewport, case_id,
                                                          case.get(manifest_key), indexes[source])
    statuses = [row[source]["status"] for source in SOURCES]
    if case.get("boundary"):
        row["status"] = "expected-unpaired"
        row["reason"] = case["boundary"]
    elif all(image is not None for image in images.values()):
        diff = group / "diff" / f"{case_id}.png"
        row["comparison"] = compare_images(images["native"], images["guide"], matte, diff)
        row["comparison"]["diff"] = diff.relative_to(root).as_posix()
        if row["comparison"]["changed_pixels"]:
            row["status"] = "different"
        elif any(row["comparison"]["non_matte_pixels"].values()):
            row["status"] = "exact"
        else:
            row["status"] = "matte-only"
            row["reason"] = "Both screenshots contain only the capture matte"
    else:
        row["status"] = next((status for status in ("malformed", "dimension-mismatch", "missing")
                              if status in statuses), "capture-error")
    if baseline and (case_id in baseline["cases"] or any(case_id in index[0] for index in baseline["indexes"].values())):
        row["baseline"] = compare_baseline(case, row, images, root, group, indexes, baseline)
    return row


STYLE = """
:root{color-scheme:light;--paper:#edf1f3;--card:#fff;--ink:#182331;--muted:#495b68;--rule:#cdd7de;--link:#064e78;--focus:#075ed3}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.55 system-ui,sans-serif}
main{width:min(100% - 32px,1480px);margin:0 auto 5rem}
h1,h2,h3,p{margin:0}h1{font-size:clamp(2rem,4vw,3.25rem);line-height:1.1}h2{font-size:1.35rem}h3{font-size:1.15rem}
header{padding:2.6rem 0 1.4rem}header p,.method p{margin-top:.55rem;max-width:85ch;color:var(--muted)}
a{color:var(--link);text-underline-offset:.16em}a:focus-visible,input:focus-visible,summary:focus-visible{outline:3px solid var(--focus);outline-offset:3px}
.summary,.jump,.links{display:flex;gap:.55rem 1rem;flex-wrap:wrap;list-style:none;margin:.85rem 0;padding:0}
.case-filters{display:flex;flex-wrap:wrap;align-items:end;gap:.7rem 1rem;margin:1rem 0}
.case-filters label{display:grid;gap:.2rem}.case-filters :is(input,select){font:inherit;padding:.35rem .55rem;max-width:100%}
.case-filters output{color:var(--muted)}
.summary li,.status{border-radius:.35rem;background:#e3eaf1;color:#243f55;padding:.25rem .55rem;font-weight:650}
.summary li strong{font-variant-numeric:tabular-nums;margin-right:.2rem}
.summary li.exact,.status.exact{background:#d5ebdf;color:#14462c}
.summary li.different,.status.different,.status.matte-only{background:#f8e4b9;color:#654000}
.summary li.missing,.summary li.malformed,.summary li.capture-error,.summary li.dimension-mismatch,
.status.missing,.status.malformed,.status.capture-error,.status.dimension-mismatch{background:#f8dce0;color:#752138}
.method,.case{background:var(--card);border:1px solid var(--rule);border-radius:.75rem;padding:clamp(.8rem,2vw,1.35rem)}
.method{margin:1.15rem 0 2rem}.method details{margin:.85rem 0 0}.method dl{margin:.7rem 0 0;display:grid;gap:.25rem .6rem;grid-template-columns:auto 1fr}
dt{font-weight:650}dd{margin:0}.technical{font-family:ui-monospace,monospace}.warning{margin:.7rem 0;color:#752138}
.group{margin-top:2.1rem}.group h2{margin-bottom:.45rem}.case{margin:.75rem 0;scroll-margin-top:.75rem}
.case-head{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:.35rem .75rem}
.case-head p,.subdued,figcaption,.review td small{color:var(--muted)}.status{font-size:.85rem}
.stats{font-variant-numeric:tabular-nums;margin:.65rem 0}.stats strong{display:inline-block;margin-right:.9rem}
.panes{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:.75rem;margin:.8rem 0}
figure{margin:0;min-width:0}figure img{display:block;width:100%;height:auto}.frame{border:1px solid var(--rule);background:#161c23;overflow:hidden;border-radius:.35rem}
figcaption{padding:.4rem .2rem;font-size:.9rem}.wipe{position:relative;--split:50%}.wipe .reveal,.divider{position:absolute;inset:0}.wipe img{user-select:none;pointer-events:none}
.wipe .reveal{clip-path:inset(0 calc(100% - var(--split)) 0 0)}
.divider{left:var(--split);width:2px;background:white;box-shadow:0 0 4px #000;pointer-events:none}
.slider-row{display:flex;align-items:center;gap:.55rem}.slider-row label{white-space:nowrap}.slider-row input{min-width:24px;flex:1}
.diff-key{display:inline-block;background:#ff2fa8;width:.8rem;height:.8rem;border:1px solid #771247;border-radius:.15rem;vertical-align:baseline;margin-right:.3rem}
.source-issues{padding-left:1.15rem;color:#752138}.case details{border-top:1px solid var(--rule);padding-top:.6rem;margin-top:.7rem}summary{cursor:pointer;font-weight:650}
.review-table{width:100%;border-collapse:collapse;font-size:.9rem;margin-top:.55rem;table-layout:fixed}.review-table th,.review-table td{text-align:left;vertical-align:top;border-bottom:1px solid var(--rule);padding:.5rem .35rem;overflow-wrap:anywhere}
.review-table th:first-child{width:23%}.review-table td p,.review-table td small{display:block;margin-top:.15rem}
pre{overflow:auto;max-height:22rem;padding:.6rem;background:var(--paper);border-radius:.35rem;font-size:.85rem}
@media(max-width:690px){.panes,.method dl{grid-template-columns:1fr}.method dd:not(:last-child){margin-bottom:.35rem}.review-table th:first-child{width:31%}}
"""

WIPE_SCRIPT = """
const search = document.querySelector('#case-search')
const resultFilter = document.querySelector('#result-filter')
const count = document.querySelector('#case-count')
const cards = Array.from(document.querySelectorAll('.case'))
function filterCases() {
  const match = search.value.toLowerCase().trim()
  let visible = 0
  for (const card of cards) {
    card.hidden = (resultFilter.value && card.dataset.result !== resultFilter.value) || !card.dataset.search.includes(match)
    if (!card.hidden) visible++
  }
  count.value = `${visible} of ${cards.length} captures`
}
search.addEventListener('input', filterCases)
resultFilter.addEventListener('change', filterCases)
filterCases()
for (const wipe of document.querySelectorAll('.wipe')) {
  const range = wipe.closest('figure').querySelector('input')
  const draw = () => {
    const percent = 100 * Number(range.value) / Number(range.max)
    wipe.style.setProperty('--split', `${percent}%`)
    range.setAttribute('aria-valuetext', `${wipe.dataset.reveal} ${Math.round(percent)}%, ${wipe.dataset.background} ${Math.round(100 - percent)}%`)
  }
  const move = event => {
    const bounds = wipe.getBoundingClientRect()
    range.value = Math.round(Number(range.max) * (event.clientX - bounds.left) / bounds.width)
    draw()
  }
  wipe.addEventListener('pointermove', event => {
    if (event.pointerType !== 'touch') move(event)
  })
  wipe.addEventListener('pointerdown', move)
  range.addEventListener('input', draw)
  draw()
}
"""


def image_tag(path, description, size, css_class=""):
    width, height = size
    return (f'<img class="{css_class}" src="{quote(path)}" alt="{escape(description)}" '
            f'width="{width}" height="{height}" loading="lazy" draggable="false">')


def wipe_figure(row, anchor, background, foreground, label):
    viewport = row["viewport"]
    width = viewport[0]
    background_path, background_label = background
    foreground_path, foreground_label = foreground
    return f"""<figure>
    <div class="frame wipe" data-reveal="{foreground_label}" data-background="{background_label}">
      {image_tag(background_path, f'{background_label} screenshot', viewport)}
      {image_tag(foreground_path, f'{foreground_label} screenshot', viewport, 'reveal')}
      <span class="divider" aria-hidden="true"></span>
    </div>
    <figcaption class="slider-row"><label for="{anchor}">{label}</label>
      <input id="{anchor}" type="range" min="0" max="{width}" value="{width // 2}" aria-label="Reveal {foreground_label.lower()} for {escape(row['title'])}">
    </figcaption>
  </figure>"""


def diff_figure(path, viewport, label):
    return f"""<figure>
    <div class="frame">{image_tag(path, f'Map of {label.lower()}', viewport)}</div>
    <figcaption><span class="diff-key" aria-hidden="true"></span>{label}</figcaption>
  </figure>"""


def diff_view(row, anchor):
    wipe = wipe_figure(row, f"wipe-{anchor}", (row["guide"]["path"], "Offline guide"),
                       (row["native"]["path"], "Game"), "Game reveal")
    diff = diff_figure(row["comparison"]["diff"], row["viewport"], "Changed pixels")
    return f'<div class="panes">{wipe}{diff}</div>'


def bounds_stat(bounds):
    return f' · Bounds x [{bounds[0]}, {bounds[2]}), y [{bounds[1]}, {bounds[3]})' if bounds else ''


def baseline_view(row, anchor):
    baseline = row.get("baseline")
    if baseline is None:
        return ""
    sources = []
    issues = []
    for source, (_, label) in SOURCES.items():
        previous = baseline[source]
        if "path" in previous:
            sources.append(f'<li><a href="{quote(previous["path"])}">{label} before PNG</a></li>')
        elif previous["status"] != "unrequested":
            issues.append(f'<li>{label} before · {escape(previous["reason"])}</li>')
    comparisons = []
    for source, label in (("native", "Game"), ("guide", "Guide")):
        change = baseline.get(f"{source}_change")
        if not change:
            continue
        bounds = bounds_stat(change["bounds"])
        wipe = wipe_figure(row, f"baseline-wipe-{source}-{anchor}", (baseline[source]["path"], f"{label} before"),
                           (row[source]["path"], f"{label} after"), f"{label} after reveal")
        diff = diff_figure(change["diff"], row["viewport"], f"{label} pixels changed")
        comparisons.append(f'<h4>{label}</h4><p class="stats">{change["changed_pixels"]:,} of '
                           f'{change["total_pixels"]:,} pixels changed{bounds}</p><div class="panes">{wipe}{diff}</div>')
        sources.append(f'<li><a href="{quote(row[source]["path"])}">{label} after PNG</a></li>')
        sources.append(f'<li><a href="{quote(change["diff"])}">{label} change PNG</a></li>')
    panes = "".join(comparisons) or '<p class="subdued">Both captures are needed for a before and after view.</p>'
    metrics = ""
    delta = baseline.get("game_guide_delta")
    if delta:
        label = "Controlled delta" if delta["controlled"] else "Observed delta"
        before, after = delta["before_changed_pixels"], delta["after_changed_pixels"]
        metrics = (f'<p class="stats"><strong>Game–guide mismatches · {before:,} before → {after:,} after pixels</strong>'
                   f'{label} {delta["changed_pixels_delta"]:+,}</p>')
        if delta["controlled"]:
            metrics += '<p class="subdued">The game screenshots match in every decoded channel. The recorded capture fixtures match.</p>'
        else:
            issues.extend(f'<li>{escape(limit)}</li>' for limit in delta["limits"])
    return f"""
<details class="baseline"><summary>Before and after</summary>
  {metrics}
  {'<ul class="source-issues">' + ''.join(issues) + '</ul>' if issues else ''}
  {panes}
  {'<ul class="links">' + ''.join(sources) + '</ul>' if sources else ''}
</details>"""


def standalone_images(row):
    panes = []
    for source, (_, label) in SOURCES.items():
        capture = row[source]
        if capture["status"] in ("captured", "dimension-mismatch") and "path" in capture:
            image = image_tag(capture["path"], f"{label} screenshot", capture["size"])
            panes.append(f'<figure><div class="frame">{image}</div><figcaption>{label}</figcaption></figure>')
    return '<div class="panes">' + "".join(panes) + '</div>' if panes else ""


def review_table(row):
    reviews = row["reviews"]
    marks = []
    for source, (_, label) in SOURCES.items():
        criteria = reviews[source]["criteria"]
        if not criteria:
            marks.append(f"{label} unreviewed")
            continue
        points = sum(rating["score"] for rating in criteria.values())
        marks.append(f"{label} {points}/{len(criteria) * 2} points across {len(criteria)} of {len(CRITERIA)} checks")
    ratings = []
    for key, (label, _) in CRITERIA.items():
        cells = [f'<th scope="row">{label}</th>']
        for source in SOURCES:
            rating = reviews[source]["criteria"].get(key)
            if rating is None:
                cells.append('<td class="subdued">Unreviewed</td>')
                continue
            score = rating["score"]
            cells.append(f'<td><strong>{score} / 2 · {REVIEW_SCALE[score]}</strong>'
                         f'<p>{escape(rating["observation"])}</p><small>Evidence · {escape(rating["evidence"])}</small></td>')
        ratings.append("<tr>" + "".join(cells) + "</tr>")
    return (f'<details class="review"><summary>Usability review · {" · ".join(marks)}</summary>'
            '<table class="review-table"><thead><tr><th scope="col">Criterion</th><th scope="col">Game</th>'
            '<th scope="col">Offline guide</th></tr></thead><tbody>' + "".join(ratings) + '</tbody></table></details>')


def report_case(row, group_id):
    anchor = f'{group_id}-{row["id"]}'
    title = escape(row["title"])
    status = row["status"]
    sources = []
    issues = []
    metadata = {}
    for source, (_, name) in SOURCES.items():
        capture = row[source]
        details = capture.get("details", {})
        metadata[name] = {key: value for key, value in capture.items() if key != "details"}
        metadata[name]["observed"] = {key: details[key] for key in ("mode", "view", "heading", "focus", "hover", "canvas_scale", "viewport", "samples", "frame", "tutorial") if key in details}
        if capture["status"] not in ("captured", "unrequested"):
            issues.append(f'<li>{name} · {escape(capture["reason"])}</li>')
        if "path" in capture:
            sources.append(f'<li><a href="{quote(capture["path"])}">{name} PNG</a></li>')
    for source, (_, name) in SOURCES.items():
        if prior_frame := row.get("baseline", {}).get(source, {}).get("frame"):
            metadata[f"{name} before"] = {"observed": {"frame": prior_frame}}
    comparison = row.get("comparison")
    statistics = ""
    if comparison:
        changed = comparison["changed_pixels"]
        total = comparison["total_pixels"]
        rectangle = bounds_stat(comparison["bounds"])
        native = comparison["non_matte_pixels"]["native"]
        guide = comparison["non_matte_pixels"]["guide"]
        statistics = (f'<p class="stats"><strong>{changed:,} changed of {total:,} pixels{rectangle}</strong> '
                      f'<span class="subdued">Non-matte pixels · Game {native:,} · Guide {guide:,}</span></p>')
        if changed and (severity := comparison.get("channel_error")):
            statistics += ('<p class="stats subdued">Maximum change in any RGBA channel per pixel · '
                           f'1–3 units {severity["one_to_three"]:,} · 4–255 units {severity["four_or_more"]:,}</p>')
        sources.append(f'<li><a href="{quote(comparison["diff"])}">Diff PNG</a></li>')
    category = f' · {escape(row["category"])}' if row["category"] else ""
    explanation = f'<p class="subdued">{escape(row["reason"])}</p>' if "reason" in row else ""
    width, height = row["viewport"]
    search = escape(f'{row["id"]} {row["title"]} {row["category"] or ""}'.lower(), quote=True)
    return f"""
<article class="case" id="{anchor}" data-result="{status}" data-search="{search}" aria-labelledby="title-{anchor}">
  <div class="case-head"><h3 id="title-{anchor}">{title}</h3><span class="status {status}">{STATUSES[status]}</span></div>
  <p class="subdued"><code>{escape(row['id'])}</code>{category} · {width} × {height} · {row['appearance'].capitalize()}</p>
  {explanation}
  {'<ul class="source-issues">' + ''.join(issues) + '</ul>' if issues else ''}
  {statistics}
  {diff_view(row, anchor) if comparison else standalone_images(row)}
  {'<ul class="links">' + ''.join(sources) + '</ul>' if sources else ''}
  {baseline_view(row, anchor)}
  {review_table(row)}
  <details><summary>Routes and observed state</summary><pre>{escape(json.dumps(metadata, indent=2, ensure_ascii=False))}</pre></details>
</article>"""


def capture_set_notes(capture_set):
    links = []
    renderers = []
    for source, (_, label) in SOURCES.items():
        path = capture_set["sources"][source]["path"]
        metadata = capture_set["sources"][source]["metadata"]
        if path:
            links.append(f'<li><a href="{quote(path)}">{label} capture index</a></li>')
        if metadata.get("renderer"):
            names = (metadata[key] for key in ("renderer", "rendering_driver", "graphics_device") if metadata.get(key))
            description = escape(" · ".join(str(name) for name in names))
            renderers.append(f'<p>{label} renderer · {description}</p>')
        if metadata.get("browser_graphics"):
            renderers.append(f'<p>Browser graphics driver {escape(str(metadata["browser_graphics"]))}</p>')
    if fps := capture_set["sources"]["guide"]["metadata"].get("sample_fps"):
        renderers.append(f'<p>Frame-rate readout sample · {escape(str(fps))} FPS</p>')
    if not links:
        return ""
    coverage = []
    for source, key, label in (("native", "unpaired_routes", "Game routes outside declared native cases"),
                               ("guide", "unpaired_routes", "Preview routes outside paired cases"),
                               ("guide", "unpaired_guide_routes", "Guide chapters outside paired cases")):
        inventory = capture_set["sources"][source]["metadata"].get("inventory", {})
        routes = inventory.get(key) if isinstance(inventory, dict) else None
        if isinstance(routes, list) and routes and all(isinstance(route, str) for route in routes):
            coverage.append(f'<p>{label} ({len(routes)})</p><pre>{escape(", ".join(routes))}</pre>')
    return (f'<details><summary>Capture indexes and route coverage</summary><ul class="links">{"".join(links)}</ul>'
            f'{"".join(renderers)}{"".join(coverage)}</details>')


def render_report(result):
    sections = []
    jumps = []
    groups = {}
    for row in result["cases"]:
        key = (*row["viewport"], row["appearance"])
        groups.setdefault(key, []).append(row)
    for capture_set in result["capture_sets"]:
        width, height = capture_set["viewport"]
        appearance = capture_set["appearance"]
        rows = groups[(width, height, appearance)]
        group_id = f'{width}x{height}-{appearance}'
        heading = f'{width} × {height} · {appearance.capitalize()}'
        jumps.append(f'<li><a href="#{group_id}">{heading}</a></li>')
        body = "".join(report_case(row, group_id) for row in rows)
        notes = capture_set_notes(capture_set)
        sections.append(f'<section class="group" id="{group_id}"><h2>{heading}</h2>{notes}{body}</section>')
    summary = "".join(f'<li class="{status}"><strong>{count}</strong> {STATUSES[status]}</li>'
                      for status, count in result["summary"].items() if count)
    source_issues = result["source_issues"]
    warnings = []
    if not result["viewports"]:
        warnings.append("No viewport folders found. Declare viewports in the manifest or pass --viewport for the expected sizes.")
    if source_issues:
        warnings.append(f"{source_issues} requested captures have evidence issues. See the affected cases below.")
    rubric = "".join(f'<dt>{name}</dt><dd>{check}</dd>' for name, check in CRITERIA.values())
    result_options = "".join(f'<option value="{key}">{label}</option>' for key, label in STATUSES.items() if result["summary"][key])
    measurements = '<li><a href="style-metrics.json">Control states, geometry and typography</a></li>' if result.get("control_measurements") else ''
    baseline = result.get("baseline")
    capture_note = ""
    if result.get("guide_capture") == "godot-web":
        capture_note = ("<p>The offline guide runs the game's UI scene in a Godot Web export. "
                        "The browser and native game use separate renderers and isolated sample states.</p>")
    baseline_note = ""
    if baseline is not None:
        baseline_note = (f'<p>Baseline coverage · {baseline.get("native_pairs", 0):,} game pairs · '
                         f'{baseline["guide_pairs"]:,} guide pairs · '
                         f'{baseline["controlled_deltas"]:,} deltas with the same game reference and recorded fixtures.</p>')
        if baseline["manifest_issue"]:
            warnings.append(baseline["manifest_issue"])
    return f"""<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Puffin Bay UI pixel report</title><style>{STYLE}</style>
<main>
  <header>
    <h1>Puffin Bay UI pixel report</h1>
    <p>Game screenshots and the standalone guide captured at the same viewport and appearance.</p>
    {capture_note}
    <ul class="summary" aria-label="Comparison results">{summary}</ul>
    {baseline_note}
    {''.join(f'<p class="warning">{warning}</p>' for warning in warnings)}
    <nav aria-label="Capture sets"><ul class="jump">{''.join(jumps)}<li><a href="results.json">JSON results</a></li>{measurements}</ul></nav>
  </header>
  <section class="method" aria-label="Comparison and usability review methods">
    <h2>Pixel comparison</h2>
    <p>The capture fixture replaces the island scenery with a {result['matte']} matte. The comparison uses the exact decoded 8-bit RGBA values across the viewport.
       A change in any channel counts as one changed pixel. Bounds are pixel coordinates from the top left with exclusive right and bottom edges.</p>
    <p>Move the pointer across a pair or use its slider to reveal the game over the guide at the same coordinates.
       Differences appear in magenta. PNG links open the original pixel dimensions.</p>
    <details><summary>Usability review rubric</summary>
      <p>Scores come from recorded observations of each surface. An exact pixel match describes rendering parity.</p>
      <p>Score 0 when a check fails, 1 when it partially meets the criterion and 2 when it meets the criterion. Record the observed control or region and the screenshot, measurement or interaction used to verify it.</p>
      <dl>{rubric}</dl>
    </details>
  </section>
  <div class="case-filters">
    <label>Find a screen or state <input id="case-search" type="search"></label>
    <label>Result <select id="result-filter"><option value="">All results</option>{result_options}</select></label>
    <output id="case-count" aria-live="polite"></output>
  </div>
  {''.join(sections)}
</main>
<script>{WIPE_SCRIPT}</script></html>
"""


def strict_pass(result, require_counterparts=False):
    statuses = {row["status"] for row in result["cases"]}
    allowed = {"exact"} if require_counterparts else {"exact", "expected-unpaired"}
    return "exact" in statuses and not result["source_issues"] and statuses <= allowed


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog='A review file uses {"reviews":[{"id":"settings","viewport":[1920,1080],"appearance":"light",'
               '"surface":"native","criteria":{"layout":{"score":2,"observation":"...","evidence":"..."}}}]}. '
               f'Use {" or ".join(SOURCES)} for surface. Criterion IDs are {", ".join(CRITERIA)}.',
    )
    parser.add_argument("--cases", type=Path, required=True, help="JSON manifest of case IDs, capture routes and capture matte")
    parser.add_argument("--out", type=Path, required=True, help="Capture root and report destination")
    parser.add_argument("--viewport", action="append", default=[], metavar="WIDTHxHEIGHT", help="Add an expected viewport to the discovered matrix")
    parser.add_argument("--review", type=Path, help="Optional JSON file with observed usability scores and evidence")
    parser.add_argument("--baseline", type=Path, help="Previous capture directory for guide before-and-after evidence")
    parser.add_argument("--strict", action="store_true", help="Exit 1 for pixel differences, missing or invalid captures, or an empty matrix")
    parser.add_argument("--require-counterparts", action="store_true",
                        help="Require an exact native and guide pair for every requested case")
    args = parser.parse_args(argv)
    try:
        sizes = [viewport_size(value) for value in args.viewport]
        manifest = read_manifest(args.cases)
        args.out.mkdir(parents=True, exist_ok=True)
        result = collect_results(manifest, args.out, sizes, args.review, args.baseline)
        result["control_measurements"] = (args.out / "style-metrics.json").is_file()
        (args.out / "results.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
        (args.out / "report.html").write_text(render_report(result), encoding="utf8")
    except ImportError:
        parser.error("Pillow is required to decode and compare screenshots. Install it with python3 -m pip install Pillow")
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(args.out / "report.html")
    enforce = args.strict or args.require_counterparts
    return 1 if enforce and not strict_pass(result, args.require_counterparts) else 0


if __name__ == "__main__":
    raise SystemExit(main())
