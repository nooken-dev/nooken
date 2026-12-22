"""Build the standalone game preview with its integrated UI guide."""
import base64
import hashlib
import json
import re
import struct
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ISLAND = ROOT / "game"
PHONE = ROOT / "plugins/phone"
SOURCE = ROOT / "docs/ui-preview"
PREVIEW = ROOT / "docs/ui-preview.html"
SCRIPTS = ("island", "settings", "screens", "gameplay-collections", "work-apps", "apps", "model-studio", "widgets", "stock", "stock-colors", "characters", "dock", "window-preview", "launcher", "keyboard-shortcuts", "native-desktop", "performance", "guide", "hud")
STYLES = ("island", "menu-book", "settings", "widgets", "stock", "dock", "window-preview", "launcher", "guide", "gameplay", "integrations", "work-apps", "native-desktop", "performance", "interface-theme")
BREAKWATER = ROOT / "plugins/breakwater"
# The preview has separate identifiers for a settings tab and the live desktop.
CATEGORIES = {"desktop": "desktop_hud"}
# Pages using the same editor in the preview and the game may have different route names.
ROUTES = {"stock_settings": "config", "plugin_details": "watch_settings", "build_catalog": "build",
          "window_style": "window_appearance_stock",
          "quick_find": "launcher"}
# CSS names differ from the native role names only in this adapter. Text usages take
# precedence over surface colors (particularly ink on the dark appearance).
ROLES = {
    "paper": "paper", "face": "white", "fog": "fog", "ink": "ink", "soft": "soft", "seam": "slider_track", "slider-fill": "slider_fill",
    "edge": "frame_edge", "sea": "heading", "tint": "mint", "hover-fill": "button_hover_accent",
    "ring": "button_focus", "red": "coral", "rim": "frame_rim", "key": "keycap",
    "shade": "frame_shadow", "disabled-face": "button_disabled_background", "clock-weather": "sun",
    "launcher-shade": "desktop.launcher_shade", "launcher-tag": "desktop.launcher_tag",
    "launcher-selection": "teal", "launcher-focus": "pine", "input-border": "input_border",
    "launcher-hover": "button_hover_transparent", "launcher-press": "button_pressed_transparent",
    "work-focus-start": "desktop.focus_backdrop_start", "work-focus-end": "desktop.focus_backdrop_end",
    "desktop-performance-surface": "desktop.performance_panel",
    "desktop-dock-surface": "desktop.dock_background", "desktop-dock-divider": "desktop.dock_divider",
    "dock-office": "desktop.dock_office", "dock-office-edge": "desktop.dock_office_edge",
    "dock-moon": "desktop.dock_moon", "dock-moon-edge": "desktop.dock_moon_edge",
    "desktop-dock-disabled": "desktop.dock_disabled_text", "desktop-title-surface": "desktop.window_active_frame",
    "desktop-title-text": "desktop.window_title_text", "desktop-window-border": "desktop.window_border",
    "desktop-inactive-title-surface": "desktop.window_inactive_frame", "desktop-inactive-title-text": "desktop.window_title_inactive_text",
    "desktop-snap-preview": "desktop.snap_preview", "desktop-snap-edge": "desktop.snap_preview_edge",
    "shortcut-shade": "desktop.shortcut_editor_shade",
    "hud-shortcut-outline": "hud.shortcut_border", "hud-shortcut-hover-outline": "hud.shortcut_hover_border",
    "hud-shortcut-hover": "hud.shortcut_hover",
    "hud-keycap-outline": "hud.keycap_border", "hud-pocket-outline": "hud.quickbar_empty_border",
    "hud-pocket-hover": "hud.quickbar_hover_background", "hud-pocket-hover-outline": "hud.quickbar_hover_border",
    "printer-camera-matte": "plugin_defaults.puffin.snapmaker.widget_chamber",
    **{f"printer-{role.replace('_', '-')}": f"plugin_defaults.puffin.snapmaker.{role}" for role in (
        "widget_surface", "widget_edge", "widget_ink", "widget_muted", "widget_track",
        "widget_progress", "widget_chamber", "widget_trim",
    )},
    "printer-spool-flange": "plugin_defaults.puffin.snapmaker.widget_spool_flange",
    "printer-spool-rim": "plugin_defaults.puffin.snapmaker.widget_spool_rim",
    **{f"printer-tool-{i}": f"plugin_defaults.puffin.snapmaker.reel_{i}" for i in range(1, 5)},
    **{f"tailnet-{role.replace('_', '-')}": f"tailscale.{role}" for role in (
        "surface", "sidebar", "field", "rule", "hover", "selected", "selected_hover", "control",
        "control_hover", "control_edge", "focus", "online", "offline", "idle",
    )},
    **{f"model-{name}": f"plugin_defaults.puffin.snapmaker.{role}" for name, role in {
        "top": "backdrop_top", "bottom": "backdrop_bottom", "shadow": "backdrop_shadow",
        "stand": "pedestal_top", "measure": "measurements_panel", "toolpath": "toolpath_line",
        "x": "axis_x", "y": "axis_y", "z": "axis_z", "hover": "highlight_hover",
        "active-hover": "highlight_hover_active", "press": "highlight_pressed", "idle-press": "highlight_pressed_idle",
    }.items()},
    "model-action": "pine", "model-action-ink": "white", "model-preset": "fog", "model-selectable": "mint",
    "assistant-default-chip": "sea", "assistant-model-outline": "teal", "assistant-model-hover": "conversations.model_hover",
    "assistant-model-selected-hover": "conversations.model_selected_hover",
    **{f"glaze-{glaze}{'-hover' if hover else ''}": f"plugin_defaults.puffin.snapmaker.glaze_{glaze}{'_hover' if hover else ''}"
       for glaze in ("lagoon", "papaya", "marigold", "periwinkle", "orchid", "porcelain") for hover in (False, True)},
    **{f"watch-{strap}-{part}": f"watch.straps.{strap}_{part}"
       for strap in ("lagoon", "mandarin", "blueberry", "graphite") for part in ("body", "swatch", "shadow")},
    **{f"watch-{metric}-selected{suffix}": f"watch.metrics.{metric}_selection{role}"
       for metric in ("cpu", "memory", "disk") for suffix, role in (("", ""), ("-hover", "_hover"))},
    "meeting-matte": "meeting.screen_backdrop", "whiteboard-paper": "whiteboard.editor_paper",
    "whiteboard-grid": "whiteboard.pan_grid", "whiteboard-border": "whiteboard.canvas_border",
    "settings-quit-warning": "settings.quit_warning_background",
    "native-tint": "mint", "native-audio-input": "sea", "native-inactive-card": "settings.inactive_card",
    "native-tray-power": "settings.tray_power_background", "native-tray-clock": "settings.tray_clock_background",
    "native-warning": "settings.warning_background",
    "native-range-track": "media.record_track", "native-range-fill": "media.record_progress",
    "native-range-hover": "media.record_progress_hover", "native-range-thumb": "media.record_thumb",
    "native-range-thumb-hover": "media.record_thumb_hover",
    "sharing-shade": "desktop.sharing_shade", "sharing-stop": "desktop.sharing_stop", "sharing-indicator": "night",
    **{f"typing-{key.replace('_', '-')}": f"typing_switches.{key}" for key in (
        "tile", "tile_hover", "tile_selected", "tile_selected_border", "key_shadow", "key_legend", "key_legend_ink",
        "selection_marker", "selection_check",
        *(f"{style}_{face}" for style in ("off", "felt", "maple", "porcelain", "ink") for face in ("side", "body", "top")),
    )},
    "carry-background": "dark", "carry-ink": "white", "carry-hint": "sun",
    "carry-title": "carry.item_title", "carry-unavailable": "carry.unavailable",
    "builder-unavailable": "catalog.feedback_text", "builder-feedback-surface": "catalog.render_panel",
    "toast-surface": "hud.toast_background", "toast-ink": "white", "toast-icon-color": "sun",
    "world-hint": "hud.hint_background",
    "work-wood": "project_drawer.shell_wood",
    "work-drawer-edge": "project_drawer.shell_base", "work-drawer-pull": "project_drawer.pull_inset",
    "work-drawer-deck": "project_drawer.surface", "work-board-wood": "board.wood", "work-board-trim": "board.trim",
    "work-board-tint": "board.cork_tint", "work-board-inspector": "board.pale",
    "work-key-case": "keypad.case_finish_1", "work-key-bed": "keypad.rack_panel", "work-key-compose": "keypad.compose_panel",
    "work-led": "keypad.ready_indicator", "work-key-ink": "board.card_ink", "work-chrome": "browser.chrome_bar",
    "work-chrome-ink": "media.video_text", "work-chrome-hover": "browser.tab_idle", "work-web-card": "browser.home_panel",
    "work-table-top": "table.top", "work-table-ribbon": "table.ribbon",
    "work-table-header": "table.frozen_cell", "work-grid-rule": "table.grid_rule",
    "work-grid-axis": "table.axis_surface", "work-grid-stripe": "table.row_stripe",
    "work-grid-selection": "table.selected_cell", "work-grid-match": "table.matched_cell",
    "work-crop-backdrop": "capture.editor_background", "work-video": "media.video_backdrop", "work-video-panel": "media.video_panel",
    "disabled-ink": "button_disabled_text", "tooltip-ink": "keycap", "pine-ink": "pine",
    "slider-handle": "slider_handle", "slider-rim": "slider_rim",
    "switch-idle": "settings.switch_idle", "switch-on-hover": "settings.switch_on_hover",
    "switch-off-hover": "settings.switch_off_hover", "hover-tint": "button_hover_tint", "pressed-tint": "button_pressed_tint",
    "agent-action": "pine", "agent-action-ink": "white", "agent-menu-shade": "hud.backdrop",
    **{f"launch-{key.replace('_', '-')}": f"loading.{key}" for key in (
        "background", "title", "message", "track", "progress", "close_normal", "close_normal_text",
        "close_hover", "close_pressed", "close_focus_border",
    )},
    **{f"watch-{role.replace('_', '-')}": f"watch.{role}" for role in (
        "clock_background", "foreground", "secondary", "screen", "glass_edge", "case_wall",
        "case_shadow", "case_highlight", "case_inset", "chart_background", "chart_grid", "strap_weave",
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
    "work-table-row": "TABLE_ROW",
    "book-width": "BOOK_WIDTH", "book-height": "BOOK_HEIGHT", "book-wide-width": "BOOK_WIDE_WIDTH",
    "menu-nav-width": "BOOK_NAV_WIDTH", "menu-corner": "R_GROUP",
    "tool-height": "TOOL", "tool-icon": "ICON_MD",
    "dialog-gap": "LG", "frame-shadow-softness": "HAIR",
    "hero-icon": "ICON_HERO", "setup-tile-height": "TILE_MD", "setup-check-size": "ICON_LG", "setup-plugin-list-height": "EDIT_PAGE",
    "book-margin": "GUTTER", "book-edge": "LG", "book-inset-y": "XXL", "book-inset-x": "SECTION",
    "book-bevel": "SNUG", "book-row-gap": "SM", "book-lift": "GAP", "book-tab": "ROW_MD",
    "book-rail": "HERO", "book-bird": "TILE_SM", "book-badge-type": "TITLE", "book-badge-icon": "ICON",
    "menu-gap": "SNUG", "pad": "SECTION", "action": "ACTION", "title-size": "DISPLAY",
    "scroll-thumb-size": "SCROLL_THUMB", "scroll-start-inset": "XS", "scroll-end-inset": "XXS",
    "settings-lead": "LEAD", "settings-choice-height": "HERO", "settings-key-width": "TILE_SM",
    "environment-icon": "ICON_HERO",
    "native-clock-type": "CLOCK",
    "settings-lane-height": "LIMIT", "settings-lane-width": "PICKER",
    "hud-catalog-tile": "ROW_LG", "hud-catalog-compact": "EDIT_TALL",
    "icon-gap": "SM", "card-corner": "R_CARD", "meter-corner": "R_TRACK",
    "frame-corner": "R_FRAME", "outline": "FOCUS", "selected-outline": "SELECT",
    "rule": "RULE", "button-outline": "BUTTON_OUTLINE", "button-tile-outline": "BUTTON_TILE_OUTLINE",
    "button-bevel-height": "BUTTON_BEVEL", "button-depth": "XXS", "shortcut-depth": "XS",
    "compact": "COMPACT", "large": "LARGE", "small-corner": "R_SMALL", "dialog-corner": "R_DIALOG",
    "control-corner": "R_CONTROL", "chip-corner": "R_CHIP", "launcher-inset": "XL", "launcher-header-gap": "GAP",
    "launcher-result-art": "ICON_LG", "launcher-copy-gap": "XXS",
    "tooltip-corner": "R_SMALL", "tooltip-inset": "MD", "tooltip-pad": "SM", "tooltip-type": "SMALL",
    "toggle-width": "TOGGLE", "toggle-inset": "SNUG", "toggle-thumb": "ICON_LG", "toggle-type": "SMALL",
    "picker-width": "PICKER", "picker-height": "TOOL", "picker-inset": "MD", "picker-gap": "XS",
    "stock-number-width": "NORMAL", "stock-color-width": "LIMIT", "stock-spectrum-height": "EDIT_SHORT",
    "agent-menu-width": "LIMIT", "agent-menu-close": "DENSE", "agent-menu-icon": "ICON_XL",
    "launch-rail-width": "TILE_XL", "launch-rail-height": "XS", "launch-rail-corner": "R_TRACK",
    "launch-close-width": "NORMAL",
    "integration-compact": "DENSE", "integration-panel": "LIMIT", "integration-height": "TILE_XL",
    "toast-clearance": "XL", "toast-inset": "LG", "toast-pad": "MD", "toast-gap": "GAP",
    "toast-corner": "R_GROUP", "toast-width": "LIMIT", "toast-type": "BODY", "toast-icon": "ICON",
    "library-width": "WIDE", "library-tile": "TILE_MD", "library-row": "ROW_SM", "library-min-tile": "TILE_LG",
    "library-pad": "SNUG", "library-gap": "MD", "library-tight": "XS", "library-page-button": "DENSE",
    "workspace-label-width": "SHORT", "workspace-label-size": "MINI", "workspace-rename-width": "LIMIT",
    "workspace-inset": "XXS", "workspace-corner": "R_CHIP", "dock-group-gap": "GAP",
    "dock-task-width": "WIDE",
    "collection-tile-height": "NORMAL", "badge-size": "BADGE",
    "library-art": "ICON_XL", "library-badge": "ICON_FEATURE", "library-heading": "HEADING",
    "library-body": "BODY", "library-caption": "CAPTION", "library-name": "SMALL", "library-status": "MICRO",
    "library-tool-icon": "ICON_MD", "library-small-icon": "ICON_SM",
    "device-pad": "XXL", "device-gap": "MD", "device-small-gap": "XS", "phone-radio-height": "ROW_MD",
    "device-short-height": "TILE_MD", "device-tall-tile": "TILE_XL", "device-thumbnail-size": "TILE_SM",
    "device-art-size": "EMBLEM", "device-tool-width": "TILE_MD",
    "device-icon-small": "ICON_XS", "device-caption": "CAPTION", "device-body": "BODY",
    "device-small": "SMALL", "device-heading": "HEADING", "device-tool-height": "TOOL",
    "printer-inset": "MD", "printer-compact-inset": "SM", "printer-row-gap": "SNUG",
    "printer-compact-gap": "XS", "printer-tool-size": "DENSE", "printer-art-rise": "SECTION",
    "printer-min-height": "WIDGET_HEIGHT", "printer-illustrated-height": "TILE_LG",
    "printer-compact-height": "HERO", "printer-art-edge": "XXS",
    "printer-track-height": "SNUG", "printer-compact-track": "XS",
    "printer-lead": "LEAD", "printer-card-corner": "R_CARD",
    "watch-ring": "WIDGET_RING", "watch-compact-height": "HERO", "watch-rule": "RULE",
    "watch-pad": "MD", "watch-pad-wide": "XL", "watch-gap": "SM", "watch-gap-wide": "LG",
    "watch-row-narrow": "SNUG", "watch-line-gap": "XXS", "watch-line-gap-wide": "XS",
    "watch-bar-height": "SNUG", "watch-bar-narrow": "XS", "watch-track-corner": "R_TRACK",
    "watch-icon": "ICON_LG", "watch-icon-wide": "ICON_FEATURE", "watch-icon-narrow": "ICON_MD",
    "watch-label": "CAPTION", "watch-label-wide": "BODY", "watch-label-narrow": "MICRO",
    "watch-value-size": "LEAD", "watch-value-wide": "DISPLAY", "watch-narrow-value-size": "SMALL",
    "watch-value-width": "HERO", "watch-value-rail-wide": "SHORT", "watch-value-rail-narrow": "TOOL",
    "watch-wide-layout": "WIDGET_WIDTH", "watch-illustrated-width": "WIDGET_ILLUSTRATED_WIDTH",
    "camera-shutter": "SHUTTER",
}


def source(path):
    return path.read_text(encoding="utf8")


def script_json(data):
    """Never let a name, guide comment or configuration value terminate an inline script."""
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")


def asset(path):
    mime = {".ttf": "font/ttf", ".webp": "image/webp", ".svg": "image/svg+xml", ".jpg": "image/jpeg", ".ogg": "audio/ogg",
            ".mp3": "audio/mpeg", ".png": "image/png", ".webm": "video/webm"}[path.suffix]
    data = source(path).encode("utf8") if path.suffix == ".svg" else path.read_bytes()
    return "data:" + mime + ";base64," + base64.b64encode(data).decode("ascii")


def track_seconds(key):
    path = ISLAND / "assets/art/samples/Tidepool.bin" if key == "tidepool" else PHONE / f"godot/songs/{key}.ogg"
    data = path.read_bytes()
    # Vorbis's identification header carries the rate; the final Ogg page
    # stores the end position in samples. Only the resulting duration is bundled.
    info = data.index(b"\x01vorbis")
    final = data.rindex(b"OggS")
    rate = int.from_bytes(data[info + 12:info + 16], "little")
    duration = int.from_bytes(data[final + 6:final + 14], "little")
    return round(duration / rate, 2)


def wardrobe_art():
    game = source(ISLAND / "ui/settings/wardrobe.gd")
    def roles(key):
        return gd_literal(game.replace('&"wardrobe.stickers.', '"wardrobe.stickers.'), key)

    backdrop = re.search(r'const BACKDROP := """(.*?)"""', game, re.S)[1].strip()
    shirt = re.search(r'const SHIRT := """(.*?)"""', game, re.S)[1].strip()
    hats = re.findall(r"^\s*'([^']+)',?$", game.split("const HATS := [", 1)[1].split("]", 1)[0], re.M)
    shirt_roles = [[colors[i] for i in (0, 1, 3, 0, 2, 4)] for colors in roles("OUTFIT_PAINT")]
    return {
        "backdrop": ["0 0 350 350", backdrop, roles("BACKDROP_PAINT")],
        "outfit": [["0 0 72 62", shirt, colors] for colors in shirt_roles],
        "hat": [["0 0 72 62", ink, colors] for ink, colors in zip(hats, roles("HAT_PAINT"), strict=True)],
    }


def setting_art():
    """Keep the weather and time cards scalable and available to the dark appearance."""
    drawings = {}
    for name in ("day", "sunset", "night", "local", "clear", "rain", "snow"):
        svg = source(ISLAND / f"assets/art/settings/{name}.svg")
        opening, body = svg.strip().split(">", 1)
        opening = re.sub(r' (width|height)="[^"]+"', "", opening)
        drawings[name] = opening + ' class="art" aria-hidden="true">' + body
    return drawings


def glove_cursor(stock):
    game = source(ISLAND / "ui/glove_cursor.gd")
    parts = "".join(re.search(r"^const " + name + r' := """(.*?)"""', game, re.M | re.S)[1].strip()
                    for name in ("HAND", "CUFF"))
    shade = {key.split(".", 1)[1]: value for key, value in stock["palette"]["shared"].items()
             if key.startswith("glove_cursor.")}
    colors = {key: stock["colors"][value[1:]] if value.startswith("$") else value for key, value in shade.items()}
    art = parts.format_map(colors)
    return {
        name: "data:image/svg+xml;base64," + base64.b64encode((
            '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">'
            f'<g transform="{transform}" stroke="{colors["outline"]}" stroke-width="2.2" '
            f'stroke-linecap="round" stroke-linejoin="round">{art}</g></svg>'
        ).encode("utf8")).decode("ascii")
        for name, transform in (("arrow", "translate(5 3) rotate(-27) translate(-13 -2)"), ("hand", "translate(0 0)"))
    }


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


def paint_colors(stock, mode, host_colors=None):
    palette = {**stock["palette"]["shared"], **stock["palette"][mode]}
    overrides = {**host_colors.get("shared", {}), **host_colors.get(mode, {})} if host_colors else {}

    def color(role, usage=""):
        key = role + "_" + usage if usage else role
        value = overrides.get(key, overrides.get(role, palette.get(key, palette.get(role))))
        if isinstance(value, str) and value.startswith("$"):
            value = stock["colors"].get(value[1:])
        if isinstance(value, str) and re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", value):
            return value
        return None

    return palette, color


def theme_variables(stock, mode, host_colors=None):
    palette, color = paint_colors(stock, mode, host_colors)
    properties = []
    for name, role in ROLES.items():
        usage = ""
        if name in ("ink", "soft", "red", "carry-ink", "carry-hint", "toast-ink", "toast-icon-color",
                    "disabled-ink", "tooltip-ink", "agent-action-ink", "pine-ink"):
            usage = "text"
        if name in ("launcher-selection", "launcher-focus"):
            usage = "border"
        if name in ("hover-fill", "hover-tint", "pressed-tint", "switch-idle", "switch-on-hover", "switch-off-hover",
                    "agent-action", "launcher-hover", "launcher-press"):
            usage = "surface"
        value = color(role, usage)
        if value is None:
            raise ValueError(f"Invalid {mode} color for {role}")
        properties.append(f"--{name}:{value};")
    down_modulate = color("button_down_modulate")[1:].ljust(8, "f")
    for channel, value in zip("rgba", bytes.fromhex(down_modulate), strict=True):
        properties.append(f"--button-down-{channel}:{value / 255:.9g};")
    for name, key in (("hover-blend", "button_hover_blend"), ("bright-hover-blend", "bright_hover_blend"),
                      ("pressed-blend", "button_pressed_blend"), ("disabled-opacity", "disabled_opacity"),
                      ("action-hover-blend", "action_hover_blend"), ("action-bevel-blend", "action_bevel_blend")):
        properties.append(f"--{name}:{100 * palette[key]:g}%;")
    return "\n  ".join(properties)


def component_variables(stock, mode, theme):
    _, color = paint_colors(stock, mode, theme["colors"])
    metrics = {rule[0]: theme["metrics"].get(rule[0], rule[1]) for rule in stock["metrics"].values()}
    paints = {"fill": "surface", "border": "border", "ink": "text"}
    properties = []
    for part, recipe in theme["interface"].get("components", {}).items():
        if not re.fullmatch(r"[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)?", part):
            raise ValueError(f"Invalid Paint component name {part}")
        for state, fields in [("", recipe), *recipe.get("states", {}).items()]:
            for key, value in fields.items():
                identifier = "-".join(filter(None, (part, state, key))).replace(".", "-").replace("_", "-")
                if not re.fullmatch(r"[a-z][a-z0-9-]*", identifier):
                    raise ValueError(f"Invalid Paint component property {identifier}")
                if key == "states":
                    continue
                if key in paints:
                    resolved = color(value, paints[key])
                else:
                    metric = metrics.get(value, 0 if value == 0 else None)
                    resolved = f"{metric}px" if metric is not None else None
                if resolved is not None:
                    properties.append(f"--part-{identifier}:{resolved};")
    return "\n  ".join(properties)


def font_metrics(path, face):
    """Read the line box from the bundled font used by Paint and Chromium."""
    data = path.read_bytes()
    count, = struct.unpack_from(">H", data, 4)
    tables = dict((name, offset) for name, _, offset, _ in struct.iter_unpack(">4sIII", data[12:12 + count * 16]))
    units, = struct.unpack_from(">H", data, tables[b"head"] + 18)
    ascent, descent = struct.unpack_from(">hh", data, tables[b"hhea"] + 4)
    return {f"{face}-font-ascent": ascent / units, f"{face}-font-descent": -descent / units}


def metric_variables(stock, overrides=None):
    overrides = overrides or {}
    inset, radius, size, icon = stock["buttons"]["ACTION"]
    compact_inset, compact_radius, compact_size, _ = stock["buttons"]["COMPACT"]
    tokens = {**METRICS, "button-inset": inset, "button-corner": radius, "button-size": size, "icon-size": icon,
              "compact-button-inset": compact_inset, "compact-button-corner": compact_radius, "compact-button-size": compact_size}
    weights = {"reading-weight": "REGULAR", "button-weight": "HEAVY", "tooltip-weight": "HEAVY",
               "picker-weight": "STRONG", "toast-weight": "STRONG", "watch-reading-weight": "STRONG",
               "watch-detail-weight": "TEXT", "performance-text-weight": "TEXT", "performance-value-weight": "STRONG"}

    def value(token):
        key, default, *_ = stock["metrics"][token]
        if token in {"BUTTON_OUTLINE", "BUTTON_TILE_OUTLINE", "BUTTON_BEVEL"}:
            default = overrides.get("line_rule", default)
        return overrides.get(key, default)

    return {name: f"{value(token)}px" for name, token in tokens.items()} | {
        name: value(token) for name, token in weights.items()}


def sizes_and_motion(stock):
    entries = [f"--{name}:{value};" for name, value in metric_variables(stock).items()]
    for filename, face in (("Nunito.ttf", "body"), ("LilitaOne-Regular.ttf", "title")):
        entries.extend(f"--{name}:{value:g};" for name, value in font_metrics(ISLAND / "assets/art/fonts" / filename, face).items())
    entries.append(f"--toast-hold:{round(stock['motion']['toast_seconds'] * 1000)}ms;")
    paint = source(ISLAND / "ui/paint.gd")
    for name in ("QUINT", "EXPO", "QUART"):
        curve = re.search(r"^const " + name + r" := Vector4\(([^)]+)\)", paint, re.M)
        if not curve:
            raise ValueError(f"Paint is missing the {name} transition")
        points = ", ".join(f"{float(n):g}" for n in curve[1].split(","))
        entries.append(f"--{name.lower()}:cubic-bezier({points});")
    return "\n  ".join(entries)


def interface_sample(stock):
    manifest = json.loads(source(BREAKWATER / "plugin.json"))
    theme = manifest["host_theme"]
    interface = theme["interface"]
    sample = {key: manifest[key] for key in ("name", "version", "description")}
    layout = interface["layout"]
    menus = {kind: [CATEGORIES.get(id, id) if kind == "settings" else ROUTES.get(id, id) for id in ids]
             for kind, ids in layout.get("menus", {}).items()}
    pages = {ROUTES.get(id, id): fields for id, fields in layout.get("pages", {}).items()}
    icons = interface["icons"]
    for key, path in icons.items():
        if not re.fullmatch(r"[a-z][a-z0-9_]{0,63}", key) or not re.fullmatch(r"[MmLlHhVvCcSsQqTtAaZz0-9 ,.+-]{1,1024}", path):
            raise ValueError(f"Invalid Ink symbol {key} in Breakwater")
    sample.update(layout={**layout, "menus": menus, "pages": pages}, metrics=theme["metrics"],
                  colors=theme["colors"], icons=icons, components=interface.get("components", {}))
    selector = "body[data-interface-theme]"
    stock_metrics = metric_variables(stock)
    styles = []
    properties = {name: value for name, value in metric_variables(stock, theme["metrics"]).items()
                  if stock_metrics[name] != value}
    fonts = {}
    for role, path in interface["fonts"].items():
        if path not in fonts:
            family = f"Breakwater{role.title()}"
            fonts[path] = family
            styles.append(f'@font-face{{font-family:{family};src:url("{asset(BREAKWATER / path)}") '
                          "format('truetype');font-weight:200 800}")
        face = "title" if role == "heading" else "body"
        fallback = "Letter,Bay,sans-serif" if face == "title" else "Bay"
        properties[face] = f"{fonts[path]},{fallback}"
        properties.update({name: f"{value:g}" for name, value in font_metrics(BREAKWATER / path, face).items()})
    declarations = "\n  ".join(f"--{key}:{value};" for key, value in properties.items())
    styles.append(f"{selector}{{\n  {declarations}\n  {theme_variables(stock, 'light', theme['colors'])}\n"
                  f"  {component_variables(stock, 'light', theme)}\n}}")
    styles.append(f"{selector}.dark{{\n  {theme_variables(stock, 'dark', theme['colors'])}\n"
                  f"  {component_variables(stock, 'dark', theme)}\n}}")
    return sample, "\n".join(styles), source(BREAKWATER / "LICENSE.txt").strip()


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


def game_sources():
    for path in sorted(ISLAND.rglob("*.gd")):
        relative = path.relative_to(ISLAND).parts
        if relative[0] in (".godot", "addons", "qa") or relative[:2] == ("plugins", "external"):
            continue
        yield path
    for name in ("christmas", "hermes", "office", "moon", "phone", "snapmaker", "tailscale"):
        yield from sorted((ROOT / "plugins" / name / "godot").rglob("*.gd"))


def game_screens():
    """Index native destinations for search. Mark visual source changes even without a new route."""
    stamp = hashlib.sha256()
    screens = {}
    for path in game_sources():
        relative = path.relative_to(ROOT)
        code = source(path)
        pages = set(page_ids(code))
        if not pages and relative.parts[:2] != ("game", "ui") and "ui/paint.gd" not in code:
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
    guide = source(ISLAND / "ui/settings/guide.gd")
    linux_topics = gd_literal(guide, "LINUX_TOPICS")
    chapters = [linux_topics.get(topic["name"], topic) for topic in gd_literal(guide, "CHAPTERS")]
    rules = source(ISLAND / "world/character_rules.gd")
    characters = gd_literal(rules, "CHARACTERS")
    catalog = json.loads(source(ROOT / "platform/bridge/catalog.json"))
    moon = ROOT / "plugins/moon/godot"
    catalog.update(json.loads(source(moon / "catalog.json")))
    radio = source(PHONE / "godot/deck.gd")
    phone = source(PHONE / "godot/plugin.gd")
    building = source(ISLAND / "ui/catalog.gd")
    plans = source(ISLAND / "runtime/project_home.gd")
    tracks = [[key, *track, track_seconds(key)] for key, track in gd_literal(radio, "TRACKS").items()]
    radio_names = gd_literal(radio, "NAMES")
    radio_lists = gd_literal(radio, "LISTS")
    actor = source(ISLAND / "world/people/actor.gd")
    game_settings = tomllib.loads(source(ISLAND / "game.toml"))
    window = game_settings["display"]["window"]
    project = source(ISLAND / "project.godot")
    startup = source(ISLAND / "runtime/island.gd")
    milestones = [[message, float(progress)] for message, progress in
                  re.findall(r'await _loading\("([^"]+)",(\.[\d]+)\)', startup)]
    canvas = [int(re.search(rf"^window/size/viewport_{axis}=(\d+)$", project, re.M)[1])
              for axis in ("width", "height")]
    preferences = game_settings["preferences"]
    editor = source(ISLAND / "ui/settings/stock_data.gd")
    stock_page = source(ISLAND / "ui/settings/stock_settings.gd")
    widgets = source(ISLAND / "ui/hud_widgets.gd")
    limits = re.search(r"^const WIDTH_LIMITS := Vector2i\((\d+),\s*(\d+)\)", widgets, re.M)
    if not limits:
        raise ValueError("Document the HUD widget width limits in the preview")
    # Chart color roles use Godot's &"name" StringName literal.
    regions = gd_literal(source(ISLAND / "ui/chart.gd").replace('&"chart.', '"chart.'), "STYLES")
    examples = source(ISLAND / "ui/settings/window_preview.gd")
    tour_agents = source(ISLAND / "ui/tutorial_agents.gd")
    tour_providers = gd_literal(tour_agents, "PROVIDERS")
    launcher = source(ISLAND / "ui/quick_find.gd")
    window_name_size = [int(value) for value in re.search(r'ui\.window\("Name this window",\s*(\d+),\s*(\d+),', launcher).groups()]
    hud = source(ISLAND / "ui/hud.gd")
    window_size = [int(value) for value in re.search(r'func window\(title:String,w:=(\d+),h:=(\d+)', hud).groups()]
    library = source(ISLAND / "desktop/app_library.gd")
    desktop_keys = source(ISLAND / "desktop/keybindings.gd")
    desktop_dock = source(ISLAND / "desktop/window_dock.gd")
    dialog_opacity = {name: float(re.search(r"\bui\.dim\((0?\.\d+)\)", source(ISLAND / f"ui/{script}.gd"))[1])
                      for name, script in (("board", "board"), ("keypad", "keypad"),
                                           ("drawer", "project_drawer"), ("confirm_quit", "options"))}
    dialog_opacity["tuner"] = float(re.search(r"\bui\.dim\((0?\.\d+)\)", source(PHONE / "godot/tuner.gd"))[1])
    dialog_opacity["keypad_edit"] = dialog_opacity["keypad"]
    find_index = source(ISLAND / "runtime/find_index.gd")
    apps = source(ISLAND / "desktop/linux_apps.gd")
    landscapes = {key: asset(ISLAND / f"world/regions/previews/{key}.jpg") for key in regions}
    display, sound, world = (preferences[key] for key in ("display", "sound", "world"))
    settings_defaults = {key: display[key] for key in ("focus", "cinematic", "battery_saver")}
    settings_defaults.update(
        quality=2 if display["quality"] == -1 else display["quality"], render=display["render_percent"],
        frame_limit=display["frame_limit"], vsync=display["vsync"] != "off", show_fps=display["fps"],
        cursor=int(display["glove_cursor"]), motion=display["reduced_motion"],
        theme=["dark", "light", "system"].index(display["app_theme"]),
        time=["Day", "Sunset", "Night", "Local time"].index(world["lighting"] if world["lighting"] != "saved" else "Day"),
        weather=["Clear", "Rain", "Snow"].index(world["weather"]), wildlife=world["wildlife"],
        directional=sound["directional"],
        pockets=["auto", "top", "bottom"].index(preferences["hud"]["pockets_position"]),
    )
    for preview, game in (("volume", "master"), ("radio", "music"), ("typing", "key_level"),
                          ("effects", "effects"), ("ambience", "ambience"), ("footsteps", "footsteps")):
        settings_defaults[preview] = round(sound[game] * 100)
    settings_view = source(ISLAND / "ui/settings/settings_view.gd")
    setting_choices = {
        key: gd_literal(settings_view, name)
        for key, name in (("theme", "COLOR_THEME"), ("quality", "GRAPHICS_QUALITY"), ("cursor", "MOUSE_POINTER"),
                          ("pockets", "POCKETS_POSITION"))
    }
    options = source(ISLAND / "ui/options.gd")
    setting_choices["quality"]["details"] = gd_literal(options, "DETAIL")
    if len(setting_choices["quality"]["choices"]) != len(setting_choices["quality"]["details"]):
        raise ValueError("Each Graphics quality choice needs a detail")
    setting_choices["time"] = gd_literal(options, "LIGHTS")
    setting_choices["weather"] = gd_literal(options, "WEATHER")
    pip_sample = source(ISLAND / "ui/pip_sample.gd")
    data = {
        # The guide reads the same stock rows, icons and badges as the screens.
        # Only Paint's named recipes and bounds need additional metadata.
        "paint": {key: stock[key] for key in ("metrics", "buttons", "scaleBounds")},
        "settingsDefaults": settings_defaults,
        "menu": {
            "island": island,
            "owners": {ROUTES.get(k, k): CATEGORIES.get(v, v) for k, v in gd_literal(menu, "OWNERS").items()},
            "titles": {ROUTES.get(k, k): v for k, v in gd_literal(menu, "TITLES").items() if k != "plugin_details"},
            "dialogOpacity": dialog_opacity,
            "books": sorted(set(gd_literal(hud, "MENU_PAGES")) | {
                "album", "archive", "bag", "build", "customize", "help", "import_issues", "item", "note", "pocket_slots",
                "plugin_content", "rename", "search", "send_to", "storage", "style",
            }),
            "canvas": canvas,
            "windowSize": window_size,
            "minimumWindow": [window["minimum_width"], window["minimum_height"]],
        },
        "assistantSample": {"models": gd_literal(pip_sample, "MODELS"),
                            "chat": gd_literal(pip_sample, "CHAT_NAME"),
                            "claudeFolder": gd_literal(pip_sample, "CLAUDE_FOLDER")},
        "setupPluginDefaults": {key.removesuffix("_enabled"): value for key, value in game_settings["plugins"].items()
                                if key.endswith("_enabled") and isinstance(value, bool)},
        "launchStages": [["Loading game resources…", 0.0], *milestones, ["Ready", 1.0]],
        "agentRules": {
            "characters": characters, "apps": gd_literal(rules, "APPS"),
            "runtimes": gd_literal(rules, "RUNTIMES"),
            "portraits": {k: asset(ISLAND / f"world/people/portraits/{k}.webp") for k in characters},
        },
        "badges": {p.stem: asset(p) for p in sorted((ISLAND / "assets/badges").glob("*.svg"), key=lambda p: p.name)},
        "windowScenes": gd_literal(examples, "SCENES"),
        "tourArt": dict(re.findall(r'^const (\w+) := """(.*?)"""', source(ISLAND / "ui/tutorial_art.gd"), re.M | re.S)),
        "tourWindows": gd_literal(source(ISLAND / "ui/tutorial_windows.gd"), "LESSONS"),
        "tourProviders": tour_providers,
        "tourProviderIcons": {key: asset(ISLAND / "assets/badges/agent_apps" / app[2])
                              for key, app in tour_providers.items()},
        "tourRequest": gd_literal(tour_agents, "REQUEST"),
        "tourT3Request": gd_literal(tour_agents, "T3_REQUEST"),
        "tourT3Signin": gd_literal(tour_agents, "T3_SIGNIN"),
        "windowNotes": gd_literal(examples, "NOTES"),
        "windowGroups": gd_literal(stock_page, "WINDOW_GROUPS"),
        "layoutChoices": gd_literal(source(ISLAND / "desktop/layout_picker.gd"), "CHOICES"),
        "desktopKeys": {
            "groups": gd_literal(desktop_keys, "GROUPS"),
            "titles": dict(re.findall(r'_add\("(\w+)",\s*"([^"]+)"', desktop_keys)),
            "icons": gd_literal(source(ISLAND / "desktop/key_editor.gd"), "ICONS"),
            "page": gd_literal(source(ISLAND / "desktop/key_editor.gd"), "PAGE"),
            "reference": gd_literal(source(ISLAND / "desktop/desktop_palette.gd"), "KEYS"),
            "referenceRows": gd_literal(source(ISLAND / "desktop/desktop_palette.gd"), "ROWS"),
        },
        "desktopDock": {
            "widthFraction": float(re.search(r"^const MAX_WIDTH_FRACTION := ([.\d]+)$", desktop_dock, re.M)[1]),
            "hideDelay": gd_literal(desktop_dock, "HIDE_DELAY_MS"),
            "revealEdge": gd_literal(desktop_dock, "REVEAL_EDGE"),
        },
        "settingChoices": setting_choices,
        "gloveCursor": glove_cursor(stock),
        "dock": game_settings["desktop"]["dock"],
        "audioSamples": {
            "fairy": asset(ISLAND / "audio/fx/hey_listen.mp3"),
            **{key: asset(ISLAND / f"audio/fx/{key}.ogg") for key in ("click", "bird0", "success")},
            **{key: asset(ISLAND / f"audio/touch/{key}0.ogg")
               for key in ("grass", "wood", "snow", "felt", "maple", "porcelain", "ink")},
        },
        "launcher": {
            "rows": gd_literal(launcher, "ROWS"), "actions": gd_literal(find_index, "ACTIONS"),
            "windowNameSize": window_name_size,
            "chunk": gd_literal(launcher, "CHUNK"),
            "filters": gd_literal(find_index, "WORK_FILTERS"),
            "tools": gd_literal(find_index, "TOOLS") + gd_literal(phone, "FIND_TOOLS"),
            "halfLife": game_settings["desktop"]["launcher"]["usage_half_life_days"],
            "apps": gd_literal(apps, "SHORTCUTS"), "terms": gd_literal(apps, "TERMS"),
            "badges": gd_literal(source(ISLAND / "ui/hud.gd"), "APP_BADGES"),
        },
        "appLibrary": {
            "columns": gd_literal(library, "COLS"), "gridRows": gd_literal(library, "GRID_ROWS"),
            "listRows": gd_literal(library, "LIST_ROWS"), "defaultView": game_settings["desktop"]["launcher"]["default_view"],
        },
        "records": asset(SOURCE / "assets/records.webp"),
        "workCork": asset(ISLAND / "features/board/cork.png"),
        # Offline browser playback of the bundled island tour, encoded as WebM.
        "workMovie": asset(SOURCE / "assets/tour.webm"),
        "workKeyColors": gd_literal(source(ISLAND / "features/keypad/layout.gd"), "PAINT"),
        "workBrowserShortcuts": gd_literal(source(ISLAND / "ui/browser_home.gd"), "INITIAL"),
        "printerCamera": asset(SOURCE / "assets/printer-camera.webp"),
        "printerPortrait": asset(SOURCE / "assets/printer-portrait.webp"),
        "hermes": {
            **json.loads(source(ROOT / "plugins/hermes/manifest.json")),
            "enabled": game_settings["plugins"]["hermes_enabled"],
            "portraits": {state: asset(SOURCE / f"assets/hermes-{state}.webp")
                          for state in ("idle", "thinking", "working", "attention", "speaking")},
        },
        "rack": {side: asset(SOURCE / f"assets/rack-{side}.webp") for side in ("front", "back")},
        "landscapes": landscapes,
        "regionStyles": {key: [style[0], style[4], style[3]] for key, style in regions.items()},
        "regionStarts": gd_literal(source(ISLAND / "ui/travel.gd"), "STARTS"),
        "choices": gd_literal(editor, "CHOICES", ("ON_OFF", "DIRECTIONS")),
        "indices": gd_literal(editor, "INDICES"),
        "stockPageSize": gd_literal(stock_page, "PAGE"),
        "config": list(stock_entries()), "chapters": chapters, "tracks": tracks,
        "album": [
            [label, "data:image/jpeg;base64," + base64.b64encode((ISLAND / f"assets/art/samples/{key}.bin").read_bytes()).decode("ascii"), location]
            for key, label, location in [("Spring", "North Point.jpg", "Seaside Studio"), ("Pier", "South pier.jpg", "Locker")]
        ],
        "radioStations": [[radio_names[key], radio_lists[key]] for key in radio_lists],
        "lockIllustration": asset(ROOT / "platform/linux/lock/art/south-pier.png"),
        "buildCategories": gd_literal(building, "CATEGORIES"),
        "buildSearch": gd_literal(building, "SUGGEST"),
        "buildHomeHelp": gd_literal(building, "HOME_HELP"),
        "buildHomeArt": asset(ISLAND / "assets/art/build_homes.png"),
        "homePlans": [
            [label, info, asset(ISLAND / f"assets/art/plans/{i}.jpg")]
            for i, (label, info) in enumerate(zip(gd_literal(plans, "LABELS"), gd_literal(plans, "BLURBS"), strict=True))
        ],
        "finishes": gd_literal(source(ISLAND / "features/objects/kit.gd"), "STYLES"),
        "wardrobe": {key: gd_literal(actor, name + "_NAMES") for key, name in (
            ("outfit", "STYLE"), ("hat", "HAT"), ("hair", "HAIR"), ("skin", "SKIN")
        )},
        "wardrobeArt": wardrobe_art(),
        "outfits": [asset(SOURCE / f"assets/look-{i}.webp") for i in range(4)],
        "harborRobot": {
            **json.loads(source(ROOT / "plugins/harbor-robot/plugin.json")),
            "portrait": asset(SOURCE / "assets/harbor-robot.webp"),
        },
        "tiles": json.loads(source(SOURCE / "assets/tiles.json")),
        "catalog": [[key, value["name"], value["section"]] for key, value in catalog.items()],
        "inventoryKinds": {key: {field: spec[field] for field in (
            "capacity", "accept", "small", "file", "yard", "wall", "paint", "surface", "shelves", "under", "placement", "size", "locations", "search"
        ) if field in spec}
                           for key, spec in catalog.items()},
        "widgetDefaults": preferences["hud_widgets"], "phoneTab": stock["phone"]["opening_tab"],
        "widgetBounds": [int(n) for n in limits.groups()],
        "watchMetrics": gd_literal(source(ISLAND / "plugins/bundled/watch/watch_readings.gd"), "HUD_METRICS"),
        "watchDefaultMetrics": preferences["watch"]["hud_metrics"],
        "shortcuts": preferences["hud_shortcuts"], "animation": preferences["hud_animation"],
        "hudControlSymbols": gd_literal(source(ISLAND / "ui/hud_shortcut_catalog.gd"), "CONTROL_SYMBOLS"),
        "phonePlugin": {
            **json.loads(source(PHONE / "manifest.json")),
            "enabled": game_settings["plugins"]["phone_enabled"],
        },
        "workCornersEnabled": game_settings["plugins"]["work_corners_enabled"],
        "moon": {
            **json.loads(source(moon.parent / "manifest.json")),
            "enabled": game_settings["plugins"]["moon_enabled"],
            "guide": gd_literal(source(moon / "plugin.gd"), "GUIDE"),
            "kinds": gd_literal(source(moon / "kit.gd"), "IDS"),
            "outbound": asset(SOURCE / "assets/moon-outbound.webm"),
            "returning": asset(SOURCE / "assets/moon-return.webm"),
            "fromOffice": asset(SOURCE / "assets/office-moon.webm"),
            "toOffice": asset(SOURCE / "assets/moon-office.webm"),
            "comets": asset(SOURCE / "assets/moon-comets.webm"),
        },
        "office": {
            **json.loads(source(ROOT / "plugins/office/manifest.json")),
            "enabled": game_settings["plugins"]["office_enabled"],
            "directory": gd_literal(source(ROOT / "plugins/office/godot/plugin.gd"), "DIRECTORY"),
            "kinds": gd_literal(source(ROOT / "plugins/office/godot/kit.gd"), "IDS"),
        },
        "starChime": {
            **gd_literal(source(ISLAND / "plugins/bundled/star_chime.gd"), "MANIFEST", ("ID",)),
            "enabled": game_settings["plugins"]["star_chime_enabled"],
        },
        "presets": gd_literal(source(ISLAND / "plugins/bundled/work_corners/workspaces.gd"), "PRESETS"),
    }
    return data, tabs


def render(stock):
    """Generate one self-contained file with hash entry points for every screen."""
    data, tabs = game_data(stock)
    sample, interface_styles, interface_license = interface_sample(stock)
    scripts = "\n".join(source(SOURCE / (name + ".js")) for name in SCRIPTS)
    styles = "\n".join(source(SOURCE / (name + ".css")) for name in STYLES)
    screens, revision = game_screens()
    check_routes(set(screens) | set(data["menu"]["island"]) | set(data["menu"]["owners"]), tabs, scripts)
    data["native"] = {ROUTES.get(page, page): file for page, file in screens.items()}
    fonts = ISLAND / "assets/art/fonts"
    licenses = "\n\n".join(source(fonts / (key + "-OFL.txt")).strip()
                           for key in ("Nunito", "LilitaOne", "PuffinArrows", "PuffinReturn"))
    licenses += "\n\n" + interface_license
    # Separate lines keep stock, artwork and hand-written changes reviewable in diffs.
    payload = json.dumps(data, ensure_ascii=False, indent=1, allow_nan=False).replace("<", r"\u003c")
    template = source(SOURCE / "menu-preview.source.html")
    replacements = {
        "/* BAY_STYLES */": styles, "/* BAY_RUNTIME */": scripts,
        "/* BAY_INTERFACE_THEME */": script_json(sample), "/* BAY_INTERFACE_STYLES */": interface_styles,
        "/* BAY_DATA */": payload, "/* BAY_INK */": script_json(stock["icons"]),
        "/* BAY_STROKES */": script_json(stock["widths"]), "/* BAY_STROKE */": str(stock["stroke"]),
        "/* BAY_TABS */": script_json(tabs), "/* BAY_ALIASES */": script_json(ROUTES),
        "/* BAY_SETTINGS_ART */": script_json(setting_art()),
        "<!-- BAY_PUFFIN -->": source(ISLAND / "assets/art/menu_puffin.svg").split(">", 1)[1].rsplit("</svg>", 1)[0].strip(),
        "/* BAY_LIGHT */": theme_variables(stock, "light"), "/* BAY_DARK */": theme_variables(stock, "dark"),
        "/* BAY_METRICS */": sizes_and_motion(stock),
        "@@BODY_FONT@@": asset(fonts / "Nunito.ttf"), "@@TITLE_FONT@@": asset(fonts / "LilitaOne-Regular.ttf"),
        "@@ARROW_FONT@@": asset(fonts / "PuffinArrows.ttf"),
        "@@RETURN_FONT@@": asset(fonts / "PuffinReturn.ttf"),
        "@@OFFICE_MINIS@@": asset(ROOT / "plugins/office/godot/miniatures.png"),
        "@@OFFICE_RECEPTION@@": asset(SOURCE / "assets/office-reception.webp"),
        "@@OFFICE_STUDIO@@": asset(SOURCE / "assets/office-studio.webp"),
        "@@MOON_MINIS@@": asset(ROOT / "plugins/moon/godot/miniatures.png"),
        "@@MOON_LANDING@@": asset(SOURCE / "assets/moon-landing.webp"),
        "@@MOON_BUILDER@@": asset(SOURCE / "assets/moon-builder.webp"),
        "@@MOON_CABIN@@": asset(SOURCE / "assets/moon-cabin.webp"),
        "@@MOON_FAR@@": asset(SOURCE / "assets/moon-far.webp"),
        "@@MINIS@@": asset(SOURCE / "assets/items.webp"), "@@UI_REVISION@@": revision,
        "@@FONT_LICENSES@@": "\n".join(line.rstrip() for line in licenses.splitlines()),
        **{f"@@ISLAND_{tag}@@": asset(SOURCE / f"assets/bay-{file}.webp")
           for tag, file in (("SCENE", "day"), ("SUNSET", "sunset"), ("NIGHT", "night"), ("TUTORIAL", "tutorial"))},
    }
    for slot, value in replacements.items():
        if template.count(slot) != 1:
            raise ValueError(f"Expected one {slot} in the preview sources")
        template = template.replace(slot, value)
    return template
