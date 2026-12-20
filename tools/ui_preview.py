"""Build the standalone game preview with its integrated UI guide."""
import base64
import hashlib
import json
import re
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ISLAND = ROOT / "island"
SOURCE = ROOT / "docs/ui-preview"
PREVIEW = ROOT / "docs/ui-preview.html"
SCRIPTS = ("island", "settings", "screens", "apps", "widgets", "stock", "stock-colors", "characters", "dock", "window-preview", "launcher", "guide", "hud")
STYLES = ("island", "widgets", "stock", "dock", "window-preview", "launcher", "guide")
# The preview has separate identifiers for a settings tab and the live desktop.
CATEGORIES = {"desktop": "desktop_hud"}
# Pages using the same editor in the preview and the game may have different route names.
ROUTES = {"stock_settings": "config", "plugin_details": "watch_settings", "build_catalog": "build",
          "quick_find": "launcher"}
# CSS names differ from the native role names only in this adapter. Text usages take
# precedence over surface colors (particularly ink on the dark appearance).
ROLES = {
    "paper": "paper", "face": "white", "ink": "ink", "soft": "soft", "seam": "slider_track",
    "edge": "frame_edge", "sea": "heading", "tint": "mint", "hover-fill": "button_hover_accent",
    "ring": "button_focus", "red": "coral", "rim": "frame_rim", "key": "keycap",
    "shade": "frame_shadow", "disabled-face": "button_disabled_background", "clock-weather": "sun",
    "launcher-shade": "desktop.launcher_shade", "launcher-tag": "desktop.launcher_tag",
    "launcher-selection": "teal", "launcher-focus": "pine", "input-border": "input_border",
    "printer-camera-matte": "plugin_defaults.puffin.snapmaker.widget_chamber",
    **{f"printer-tool-{i}": f"plugin_defaults.puffin.snapmaker.reel_{i}" for i in range(1, 5)},
    "carry-background": "dark", "carry-ink": "white", "carry-hint": "sun",
    "carry-title": "carry.item_title", "carry-unavailable": "carry.unavailable",
    "toast-surface": "hud.toast_background", "toast-ink": "white", "toast-icon-color": "sun",
    **{f"watch-{role.replace('_', '-')}": f"watch.{role}" for role in (
        "clock_background", "foreground", "screen", "glass_edge", "case_wall",
        "cpu", "memory", "disk", "gpu",
        "cpu_track", "memory_track", "disk_track", "widget_surface", "widget_outline",
        "widget_dial", "widget_track", "widget_ink", "widget_muted", "widget_cpu", "widget_memory",
        "widget_gpu", "widget_disk",
    )},
    **{f"corner-{i}": f"studio.corner_finish_{i}" for i in range(1, 7)},
    **{key.replace("_", "-"): key for key in (
        "ribbon", "ribbon_edge", "control_outline", "button_face", "button_lip", "active",
        "active_ink", "active_outline", "active_lip", "cancel_fill", "danger_fill", "input_face",
        "readonly_face", "quiet_outline", "scroll_thumb", "scroll_track", "divider", "card_outline",
    )},
}
METRICS = {
    "book-width": "BOOK_WIDTH", "book-height": "BOOK_HEIGHT", "dialog-gap": "LG",
    "menu-gap": "SNUG", "pad": "SECTION", "action": "ACTION", "title-size": "DISPLAY",
    "icon-gap": "SM", "card-corner": "R_CARD",
    "frame-corner": "R_FRAME", "outline": "FOCUS", "selected-outline": "SELECT",
    "compact": "COMPACT", "large": "LARGE", "small-corner": "R_SMALL", "dialog-corner": "R_DIALOG",
    "control-corner": "R_CONTROL", "launcher-inset": "XL",
    "toast-clearance": "XL", "toast-inset": "LG", "toast-pad": "MD", "toast-gap": "GAP",
    "toast-corner": "R_GROUP", "toast-width": "LIMIT", "toast-type": "BODY", "toast-icon": "ICON",
    "library-width": "WIDE", "library-tile": "TILE_MD", "library-row": "ROW_SM", "library-min-tile": "TILE_LG",
    "library-pad": "SNUG", "library-gap": "MD", "library-tight": "XS", "library-page-button": "DENSE",
    "library-art": "ICON_XL", "library-badge": "ICON_FEATURE", "library-heading": "HEADING",
    "library-body": "BODY", "library-caption": "CAPTION", "library-name": "SMALL", "library-status": "MICRO",
    "library-tool-icon": "ICON_MD", "library-small-icon": "ICON_SM",
    "device-pad": "XXL", "device-gap": "MD", "device-small-gap": "XS",
    "device-short-height": "TILE_MD", "device-tall-tile": "TILE_XL", "device-thumbnail-size": "TILE_SM",
    "device-art-size": "EMBLEM", "device-tool-width": "TILE_MD",
    "device-icon-small": "ICON_XS", "device-caption": "CAPTION", "device-body": "BODY",
    "device-small": "SMALL", "device-heading": "HEADING", "device-tool-height": "TOOL",
    "watch-ring": "WIDGET_RING", "watch-compact-height": "HERO", "watch-rule": "RULE",
    "watch-pad": "MD", "watch-pad-wide": "XL", "watch-gap": "SM", "watch-gap-wide": "LG",
    "watch-row-narrow": "SNUG", "watch-line-gap": "XXS", "watch-line-gap-wide": "XS",
    "watch-bar-height": "SNUG", "watch-bar-narrow": "XS", "watch-track-corner": "R_TRACK",
    "watch-icon": "ICON_LG", "watch-icon-wide": "ICON_FEATURE", "watch-icon-narrow": "ICON_MD",
    "watch-label": "CAPTION", "watch-label-wide": "BODY", "watch-label-narrow": "MICRO",
    "watch-value-size": "LEAD", "watch-value-wide": "DISPLAY", "watch-narrow-value-size": "SMALL",
    "watch-value-width": "HERO", "watch-value-rail-wide": "SHORT", "watch-value-rail-narrow": "TOOL",
    "watch-wide-layout": "WIDGET_WIDTH", "watch-illustrated-width": "WIDGET_ILLUSTRATED_WIDTH",
}


def source(path):
    return path.read_text(encoding="utf8")


def script_json(data):
    """Never let a name, guide comment or configuration value terminate an inline script."""
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")


def asset(path):
    mime = {".ttf": "font/ttf", ".webp": "image/webp", ".svg": "image/svg+xml", ".jpg": "image/jpeg"}[path.suffix]
    data = source(path).encode("utf8") if path.suffix == ".svg" else path.read_bytes()
    return "data:" + mime + ";base64," + base64.b64encode(data).decode("ascii")


def setting_art():
    """Keep the weather and time cards scalable and available to the dark appearance."""
    drawings = {}
    for name in ("day", "sunset", "night", "local", "clear", "rain", "snow"):
        svg = source(ISLAND / f"art/settings/{name}.svg")
        opening, body = svg.strip().split(">", 1)
        opening = re.sub(r' (width|height)="[^"]+"', "", opening)
        drawings[name] = opening + ' class="art" aria-hidden="true">' + body
    return drawings


def gd_literal(text, key, references=()):
    """The game declares these static dictionaries and lists as JSON-compatible literals."""
    start = re.search(r"^const " + key + r"\s*:?=\s*", text, re.M)
    if not start:
        raise ValueError(f"Missing game constant {key}")
    lines = text[start.end():].splitlines()
    body = "\n".join(line for line in lines if not line.lstrip().startswith("#"))
    # The PC apps chapter is included once, directly from WORKSPACE.
    if key == "LINUX_TOPICS":
        body = body.replace('"PC apps": WORKSPACE,', "")
    for ref in references:
        body = re.sub(r":\s*" + ref + r"\b", ":" + script_json(gd_literal(text, ref)), body)
    return json.JSONDecoder().raw_decode(re.sub(r",\s*([\]}])", r"\1", body))[0]


def stock_entries():
    """Only include stock sources. Local settings and profiles never enter the reference."""
    fragments = sorted((ISLAND / "config.d").glob("*.toml"), key=lambda p: p.name)
    for path in [ISLAND / "game.toml", *fragments]:
        if "." in path.stem:
            continue
        text = source(path)
        config = tomllib.loads(text)
        file = path.relative_to(ISLAND).as_posix()
        comments = []
        section = ""
        group = config
        for line in text.splitlines():
            line = line.strip()
            header = re.match(r"^\[([^\]]+)\]", line)
            field = re.match(r"^([\w-]+)\s*=", line)
            if header:
                section = header[1]
                group = config
                for key in section.split("."):
                    group = group[key]
            elif line.startswith("#"):
                comments.append(line[1:].strip())
                continue
            elif field:
                key = field[1]
                yield [section, key, script_json(group[key]), " ".join(comments), file]
            comments = []


def theme_variables(stock, mode):
    palette = {**stock["palette"]["shared"], **stock["palette"][mode]}
    properties = []
    for name, role in ROLES.items():
        if name in ("ink", "soft", "red", "carry-ink", "carry-hint", "toast-ink", "toast-icon-color") and role + "_text" in palette:
            role += "_text"
        if name in ("launcher-selection", "launcher-focus") and role + "_border" in palette:
            role += "_border"
        value = palette[role]
        if value.startswith("$"):
            value = stock["colors"][value[1:]]
        if not re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", value):
            raise ValueError(f"Invalid {mode} color for {role}")
        properties.append(f"--{name}:{value};")
    return "\n  ".join(properties)


def sizes_and_motion(stock):
    inset, radius, size, icon = stock["buttons"]["ACTION"]
    tokens = {**METRICS, "button-inset": inset, "button-corner": radius, "button-size": size, "icon-size": icon}
    entries = [f"--{name}:{stock['metrics'][token][1]}px;" for name, token in tokens.items()]
    entries.append(f"--button-weight:{stock['metrics']['HEAVY'][1]};")
    entries.append(f"--toast-weight:{stock['metrics']['STRONG'][1]};")
    entries.append(f"--watch-reading-weight:{stock['metrics']['STRONG'][1]};")
    entries.append(f"--watch-detail-weight:{stock['metrics']['TEXT'][1]};")
    entries.append(f"--toast-hold:{round(stock['motion']['toast_seconds'] * 1000)}ms;")
    paint = source(ISLAND / "ui/paint.gd")
    for name in ("QUINT", "EXPO", "QUART"):
        curve = re.search(r"^const " + name + r" := Vector4\(([^)]+)\)", paint, re.M)
        if not curve:
            raise ValueError(f"Paint is missing the {name} transition")
        points = ", ".join(f"{float(n):g}" for n in curve[1].split(","))
        entries.append(f"--{name.lower()}:cubic-bezier({points});")
    return "\n  ".join(entries)


def page_ids(text):
    """Read explicit game, workspace and plugin registrations, including multiline merge calls."""
    text = re.sub(r"^\s*#.*$", "", text, flags=re.M)
    for block in re.findall(r"\bpages\.merge\(\s*\{([^}]+)\}", text):
        yield from re.findall(r'"(\w+)"\s*:', block)
    yield from re.findall(r"\b_?app\.pages\.(\w+)\s*=(?!=)", text)
    keys = re.findall(r"\b_?app\.pages\[([^]]+)\]\s*=(?!=)", text)
    keys += re.findall(r"\.register_page\([^,]+,\s*([^,]+),", text)
    for key in keys:
        if key.isupper():
            value = re.search(r"^const " + key + r"\s*:?=\s*(.*)$", text, re.M)
            if value:
                key = value[1]
        quoted = re.fullmatch(r'"(\w+)"', key.strip())
        if quoted:
            yield quoted[1]


def game_screens():
    """Index native destinations for search. Mark visual source changes even without a new route."""
    stamp = hashlib.sha256()
    screens = {}
    for path in sorted(ISLAND.rglob("*.gd"), key=lambda p: p.as_posix()):
        relative = path.relative_to(ISLAND)
        if relative.parts[0] in (".godot", "addons", "qa"):
            continue
        code = source(path)
        pages = set(page_ids(code))
        if not pages and relative.parts[0] not in ("ui", "options") and "ui/paint.gd" not in code:
            continue
        stamp.update(relative.as_posix().encode())
        stamp.update(code.encode())
        for page in sorted(pages):
            screens[page] = relative.stem.replace("_", " ")
    return screens, stamp.hexdigest()


def check_routes(screens, tabs, scripts):
    ids = set(re.findall(r"\bregister\('(\w+)'", scripts))
    ids.update(re.findall(r"\{id:'(\w+)',key:'\w+',label:", scripts))
    ids.update(re.findall(r"\['(\w+)','(?:wifi|bluetooth)',", scripts))
    ids.update(tabs)
    missing = sorted(page for page in screens if ROUTES.get(page, page) not in ids)
    if missing:
        raise ValueError("Missing interactive HTML screen(s) in docs/ui-preview: " + ", ".join(missing))
    implemented = set(re.findall(r"^  (\w+):\(\)=>", scripts.split("const settingsPages={")[1].split("\n}")[0], re.M))
    if implemented != set(tabs):
        raise ValueError("Update the HTML settings pages for " + ", ".join(sorted(implemented ^ set(tabs))))


def game_data(stock):
    menu = source(ISLAND / "ui/menu_book.gd")
    settings = gd_literal(menu, "SETTINGS")
    island = gd_literal(menu, "ISLAND")
    tabs = {CATEGORIES.get(k, k): v for k, v in settings.items()}
    for name, symbol in [*settings.values(), *island.values()]:
        if symbol not in stock["icons"]:
            raise ValueError(f"Missing Ink symbol {symbol} for {name}")
    guide = source(ISLAND / "options/guide.gd")
    chapters = [*gd_literal(guide, "CHAPTERS"), gd_literal(guide, "WORKSPACE"),
                *gd_literal(guide, "LINUX_TOPICS").values()]
    rules = source(ISLAND / "world/character_rules.gd")
    characters = gd_literal(rules, "CHARACTERS")
    catalog = json.loads(source(ROOT / "bridge/catalog.json"))
    tracks = re.findall(r'"(\w+)":\["([^"]+)","([^"]+)"\],?\s*$', source(ISLAND / "audio/deck.gd"), re.M)
    game_settings = tomllib.loads(source(ISLAND / "game.toml"))
    preferences = game_settings["preferences"]
    editor = source(ISLAND / "options/stock_data.gd")
    stock_page = source(ISLAND / "options/stock_settings.gd")
    widgets = source(ISLAND / "ui/hud_widgets.gd")
    limits = re.search(r"^const WIDTH_LIMITS := Vector2i\((\d+),\s*(\d+)\)", widgets, re.M)
    if not limits:
        raise ValueError("Document the HUD widget width limits in the preview")
    # Chart color roles use Godot's &"name" StringName literal.
    regions = gd_literal(source(ISLAND / "ui/chart.gd").replace('&"chart.', '"chart.'), "STYLES")
    examples = source(ISLAND / "options/window_preview.gd")
    launcher = source(ISLAND / "ui/quick_find.gd")
    library = source(ISLAND / "desktop/app_library.gd")
    find_index = source(ISLAND / "core/find_index.gd")
    apps = source(ISLAND / "desktop/linux_apps.gd")
    landscapes = {key: asset(ISLAND / f"regions/previews/{key}.jpg") for key in regions}
    data = {
        # The guide reads the same stock rows, icons and badges as the screens.
        # Only Paint's named recipes and bounds need additional metadata.
        "paint": {key: stock[key] for key in ("metrics", "buttons", "scaleBounds")},
        "menu": {
            "island": island,
            "owners": {ROUTES.get(k, k): CATEGORIES.get(v, v) for k, v in gd_literal(menu, "OWNERS").items()},
            "titles": {ROUTES.get(k, k): v for k, v in gd_literal(menu, "TITLES").items() if k != "plugin_details"},
        },
        "agentRules": {
            "characters": characters, "apps": gd_literal(rules, "APPS"),
            "runtimes": gd_literal(rules, "RUNTIMES"),
            "portraits": {k: asset(ISLAND / f"people/portraits/{k}.webp") for k in characters},
        },
        "badges": {p.stem: asset(p) for p in sorted((ISLAND / "badges").glob("*.svg"), key=lambda p: p.name)},
        "windowScenes": gd_literal(examples, "SCENES"),
        "windowNotes": gd_literal(examples, "NOTES"),
        "windowGroups": gd_literal(stock_page, "WINDOW_GROUPS"),
        "layoutChoices": gd_literal(source(ISLAND / "desktop/layout_picker.gd"), "CHOICES"),
        "launcher": {
            "rows": gd_literal(launcher, "ROWS"), "actions": gd_literal(find_index, "ACTIONS"),
            "filters": gd_literal(find_index, "WORK_FILTERS"), "tools": gd_literal(find_index, "TOOLS"),
            "halfLife": game_settings["desktop"]["launcher"]["usage_half_life_days"],
            "apps": gd_literal(apps, "SHORTCUTS"), "terms": gd_literal(apps, "TERMS"),
            "badges": gd_literal(source(ISLAND / "ui/hud.gd"), "APP_BADGES"),
        },
        "appLibrary": {
            "columns": gd_literal(library, "COLS"), "gridRows": gd_literal(library, "GRID_ROWS"),
            "listRows": gd_literal(library, "LIST_ROWS"), "defaultView": game_settings["desktop"]["launcher"]["default_view"],
        },
        "records": asset(SOURCE / "assets/records.webp"),
        "printerCamera": asset(SOURCE / "assets/printer-camera.webp"),
        "printerPortrait": asset(SOURCE / "assets/printer-portrait.webp"),
        "landscapes": landscapes,
        "regionStyles": {key: [style[0], style[4], style[3]] for key, style in regions.items()},
        "regionStarts": gd_literal(source(ISLAND / "ui/travel.gd"), "STARTS"),
        "choices": gd_literal(editor, "CHOICES", ("ON_OFF", "DIRECTIONS")),
        "indices": gd_literal(editor, "INDICES"),
        "stockPageSize": gd_literal(stock_page, "PAGE"),
        "config": list(stock_entries()), "chapters": chapters, "tracks": tracks,
        "outfits": [asset(SOURCE / f"assets/look-{i}.webp") for i in range(4)],
        "tiles": json.loads(source(SOURCE / "assets/tiles.json")),
        "catalog": [[key, value["name"], value["section"]] for key, value in catalog.items()],
        "widgetDefaults": preferences["hud_widgets"], "phoneTab": stock["phone"]["opening_tab"],
        "widgetBounds": [int(n) for n in limits.groups()],
        "watchMetrics": gd_literal(source(ISLAND / "plugins/watch/watch_readings.gd"), "HUD_METRICS"),
        "watchDefaultMetrics": preferences["watch"]["hud_metrics"],
        "shortcuts": preferences["hud_shortcuts"], "animation": preferences["hud_animation"],
        "workCornersEnabled": game_settings["plugins"]["work_corners_enabled"],
        "presets": gd_literal(source(ISLAND / "plugins/work_corners/workspaces.gd"), "PRESETS"),
    }
    return data, tabs


def render(stock):
    """Generate one self-contained file with hash entry points for every screen."""
    data, tabs = game_data(stock)
    scripts = "\n".join(source(SOURCE / (name + ".js")) for name in SCRIPTS)
    styles = "\n".join(source(SOURCE / (name + ".css")) for name in STYLES)
    screens, revision = game_screens()
    check_routes(set(screens) | set(data["menu"]["island"]) | set(data["menu"]["owners"]), tabs, scripts)
    data["native"] = {ROUTES.get(page, page): file for page, file in screens.items()}
    fonts = ISLAND / "art/fonts"
    licenses = "\n\n".join(source(fonts / (key + "-OFL.txt")).strip() for key in ("Nunito", "LilitaOne"))
    # Separate lines keep stock, artwork and hand-written changes reviewable in diffs.
    payload = json.dumps(data, ensure_ascii=False, indent=1, allow_nan=False).replace("<", r"\u003c")
    template = source(SOURCE / "menu-preview.source.html")
    replacements = {
        "/* BAY_STYLES */": styles, "/* BAY_RUNTIME */": scripts,
        "/* BAY_DATA */": payload, "/* BAY_INK */": script_json(stock["icons"]),
        "/* BAY_STROKES */": script_json(stock["widths"]), "/* BAY_STROKE */": str(stock["stroke"]),
        "/* BAY_TABS */": script_json(tabs), "/* BAY_ALIASES */": script_json(ROUTES),
        "/* BAY_SETTINGS_ART */": script_json(setting_art()),
        "<!-- BAY_PUFFIN -->": source(ISLAND / "art/menu_puffin.svg").split(">", 1)[1].rsplit("</svg>", 1)[0].strip(),
        "/* BAY_LIGHT */": theme_variables(stock, "light"), "/* BAY_DARK */": theme_variables(stock, "dark"),
        "/* BAY_METRICS */": sizes_and_motion(stock),
        "@@BODY_FONT@@": asset(fonts / "Nunito.ttf"), "@@TITLE_FONT@@": asset(fonts / "LilitaOne-Regular.ttf"),
        "@@MINIS@@": asset(SOURCE / "assets/items.webp"), "@@UI_REVISION@@": revision,
        "@@FONT_LICENSES@@": "\n".join(line.rstrip() for line in licenses.splitlines()),
        **{f"@@ISLAND_{tag}@@": asset(SOURCE / f"assets/bay-{file}.webp")
           for tag, file in (("SCENE", "day"), ("SUNSET", "sunset"), ("NIGHT", "night"))},
    }
    for slot, value in replacements.items():
        if template.count(slot) != 1:
            raise ValueError(f"Expected one {slot} in the preview sources")
        template = template.replace(slot, value)
    return template
