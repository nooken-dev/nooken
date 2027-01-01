extends RefCounted
## Pass named metrics to Paint. Resolve only at the point of measurement or drawing.
## Keep the bounds here usable before the config parser or a player profile exists.
const Config := preload("res://config/game_config.gd")
const Interface := preload("res://ui/interface_theme.gd")
const METRICS := "ui.metrics"

const MICRO := &"font_micro"
const CAPTION := &"font_caption"
const SMALL := &"font_small"
const BODY := &"font_body"
const LEAD := &"font_lead"
const HEADING := &"font_heading"
const TITLE := &"font_title"
const DISPLAY := &"font_display"
const CLOCK := &"font_clock"

const TEXT := &"weight_text"
const REGULAR := &"weight_regular"
const STRONG := &"weight_strong"
const HEAVY := &"weight_heavy"

const TIGHT := &"space_tight"
const HAIR := &"space_hair"
const XXS := &"space_xxs"
const XS := &"space_xs"
const SNUG := &"space_snug"
const SM := &"space_sm"
const GAP := &"space_gap"
const MD := &"space_md"
const LG := &"space_lg"
const XL := &"space_xl"
const XXL := &"space_xxl"
const SECTION := &"space_section"
const GUTTER := &"space_gutter"

const R_TRACK := &"radius_track"
const R_CHIP := &"radius_chip"
const R_SMALL := &"radius_small"
const R_CONTROL := &"radius_control"
const R_CARD := &"radius_card"
const R_GROUP := &"radius_group"
const R_DIALOG := &"radius_dialog"
const R_FRAME := &"radius_frame"

const MINI := &"button_mini"
const DENSE := &"button_dense"
const COMPACT := &"button_compact"
const TOOL := &"button_tool"
const ACTION := &"button_action"
const LARGE := &"button_large"
const HERO := &"button_hero"

const ROW_SM := &"row_sm"
const ROW_MD := &"row_md"
const ROW_LG := &"row_lg"
const TILE_SM := &"row_tile_sm"
const TILE_MD := &"row_tile_md"
const TILE_LG := &"row_tile_lg"
const TILE_XL := &"row_tile_xl"

const SHORT := &"width_short"
const TOGGLE := &"width_toggle"
const NORMAL := &"width_normal"
const WIDE := &"width_wide"
const PICKER := &"width_picker"
const LIMIT := &"width_limit"

const ICON_XS := &"icon_xs"
const ICON_SM := &"icon_sm"
const ICON_MD := &"icon_md"
const ICON := &"icon_default"
const ICON_LG := &"icon_lg"
const ICON_XL := &"icon_xl"
const ICON_FEATURE := &"icon_feature"
const ICON_HERO := &"icon_hero"
const BADGE := &"icon_badge"
const EMBLEM := &"icon_emblem"

const RULE := &"line_rule"
const BUTTON_OUTLINE := &"line_button"
const BUTTON_TILE_OUTLINE := &"line_button_tile"
const BUTTON_BEVEL := &"line_button_bevel"
const BUTTON_LINES := [BUTTON_OUTLINE, BUTTON_TILE_OUTLINE, BUTTON_BEVEL]
const FOCUS := &"line_focus"
const SELECT := &"line_select"
const RIM := &"line_rim"

const SANDBOX_DOCK := &"sandbox_dock"
const SANDBOX_DOCK_COMPACT := &"sandbox_dock_compact"
const SANDBOX_STATUS := &"sandbox_status"
const SANDBOX_STATUS_COMPACT := &"sandbox_status_compact"
const SANDBOX_SYMBOL := &"sandbox_symbol"

const SCROLL_THUMB := &"scroll_thumb"

const EDIT_SHORT := &"field_edit_short"
const EDIT_MEDIUM := &"field_edit_medium"
const EDIT_TALL := &"field_edit_tall"
const EDIT_PAGE := &"field_edit_page"

const WIDGET_WIDTH := &"widget_width"
const WIDGET_ILLUSTRATED_WIDTH := &"widget_illustrated_width"
const WIDGET_HEIGHT := &"widget_height"
const WIDGET_LEADING := &"widget_leading"
const WIDGET_RING := &"widget_ring"

const SHUTTER := &"special_shutter"
const BOOK_WIDTH := &"book_width"
const BOOK_HEIGHT := &"book_height"
const BOOK_WIDE_WIDTH := &"book_wide_width"
const BOOK_NAV_WIDTH := &"menu_navigation_width"

# Default, lower and upper bound, then the global multiplier.
const RULES := {
    MICRO: [12, 11, 14, "font"],
    CAPTION: [14, 12, 16, "font"],
    SMALL: [16, 14, 18, "font"],
    BODY: [18, 16, 20, "font"],
    LEAD: [20, 18, 22, "font"],
    HEADING: [24, 20, 26, "font"],
    TITLE: [28, 24, 32, "font"],
    DISPLAY: [32, 28, 36, "font"],
    CLOCK: [44, 36, 52, "font"],
    TEXT: [400, 300, 500, ""],
    REGULAR: [700, 400, 750, ""],
    STRONG: [800, 500, 850, ""],
    HEAVY: [900, 600, 950, ""],
    TIGHT: [-2, -4, 0, "spacing"],
    HAIR: [1, 0, 2, "spacing"],
    XXS: [2, 0, 4, "spacing"],
    XS: [4, 2, 6, "spacing"],
    SNUG: [6, 4, 8, "spacing"],
    SM: [8, 6, 10, "spacing"],
    GAP: [10, 8, 12, "spacing"],
    MD: [12, 8, 16, "spacing"],
    LG: [16, 12, 20, "spacing"],
    XL: [20, 16, 24, "spacing"],
    XXL: [24, 20, 32, "spacing"],
    SECTION: [32, 24, 40, "spacing"],
    GUTTER: [64, 40, 96, "spacing"],
    R_TRACK: [4, 0, 8, "corner"],
    R_CHIP: [8, 0, 12, "corner"],
    R_SMALL: [12, 0, 16, "corner"],
    R_CONTROL: [16, 0, 24, "corner"],
    R_CARD: [20, 0, 28, "corner"],
    R_GROUP: [24, 0, 32, "corner"],
    R_DIALOG: [28, 0, 40, "corner"],
    R_FRAME: [32, 0, 48, "corner"],
    MINI: [28, 28, 32, "control"],
    DENSE: [32, 28, 36, "control"],
    COMPACT: [36, 32, 40, "control"],
    TOOL: [40, 36, 44, "control"],
    ACTION: [44, 40, 48, "control"],
    LARGE: [48, 44, 52, "control"],
    HERO: [56, 48, 56, "control"],
    ROW_SM: [64, 56, 72, "control"],
    ROW_MD: [72, 64, 80, "control"],
    ROW_LG: [80, 72, 88, "control"],
    TILE_SM: [96, 80, 112, "control"],
    TILE_MD: [112, 96, 128, "control"],
    TILE_LG: [144, 128, 160, "control"],
    TILE_XL: [192, 160, 224, "control"],
    SHORT: [80, 64, 96, "control"],
    TOGGLE: [92, 80, 120, "control"],
    NORMAL: [120, 96, 144, "control"],
    WIDE: [176, 144, 208, "control"],
    PICKER: [212, 168, 256, "control"],
    LIMIT: [320, 240, 480, "control"],
    ICON_XS: [12, 10, 16, "icon"],
    ICON_SM: [16, 12, 20, "icon"],
    ICON_MD: [20, 16, 24, "icon"],
    ICON: [24, 20, 28, "icon"],
    ICON_LG: [28, 24, 32, "icon"],
    ICON_XL: [32, 28, 40, "icon"],
    ICON_FEATURE: [40, 32, 48, "icon"],
    ICON_HERO: [48, 40, 56, "icon"],
    BADGE: [56, 48, 64, "icon"],
    EMBLEM: [64, 56, 80, "icon"],
    RULE: [1, 1, 2, ""],
    BUTTON_OUTLINE: [2, 1, 4, ""],
    BUTTON_TILE_OUTLINE: [3, 1, 5, ""],
    BUTTON_BEVEL: [3, 0, 5, ""],
    FOCUS: [2, 1, 4, ""],
    SELECT: [3, 2, 5, ""],
    RIM: [4, 3, 6, ""],
    SANDBOX_DOCK: [60, 48, 80, "control"],
    SANDBOX_DOCK_COMPACT: [51, 40, 64, "control"],
    SANDBOX_STATUS: [34, 28, 44, "control"],
    SANDBOX_STATUS_COMPACT: [30, 26, 40, "control"],
    SANDBOX_SYMBOL: [26, 24, 36, "control"],
    SCROLL_THUMB: [6, 4, 12, "control"],
    EDIT_SHORT: [112, 88, 136, "control"],
    EDIT_MEDIUM: [144, 112, 184, "control"],
    EDIT_TALL: [208, 168, 248, "control"],
    EDIT_PAGE: [288, 240, 336, "control"],
    WIDGET_WIDTH: [317, 304, 400, ""],
    WIDGET_ILLUSTRATED_WIDTH: [360, 320, 400, ""],
    WIDGET_HEIGHT: [104, 104, 136, "control"],
    WIDGET_LEADING: [94, 88, 100, ""],
    WIDGET_RING: [32, 28, 36, ""],
    SHUTTER: [88, 72, 96, "control"],
    BOOK_WIDTH: [710, 560, 960, "control"],
    BOOK_HEIGHT: [748, 480, 960, "control"],
    BOOK_WIDE_WIDTH: [990, 720, 1280, "control"],
    BOOK_NAV_WIDTH: [240, 128, 256, "control"],
}

static var _theme_metrics: Dictionary = {}
static var _effective_theme_metrics: Dictionary = {}
static var _cached_revision := -1
static var _metrics: Dictionary[StringName, int] = {}
static var _pixels: Dictionary[StringName, int] = {}
static var _scales: Dictionary[String, float] = {}
static var _smoothing: float


static func set_theme_metrics(id: String, metrics: Dictionary) -> void:
    if metrics.is_empty():
        _theme_metrics.erase(id)
        return
    var values := metrics.duplicate()
    if values.has(RULE):
        for token: StringName in BUTTON_LINES:
            if not values.has(token): values[token] = values[RULE]
    _theme_metrics[id] = values


static func refresh_theme_metrics() -> void:
    var effective := {}
    for package: String in Interface.paint_order(_theme_metrics.keys()):
        effective.merge(_theme_metrics[package])
    # A package can change sizes without a TOML edit. Color-only refreshes
    # can keep both the unscaled values and the rounded pixel measurements.
    if effective == _effective_theme_metrics: return
    _effective_theme_metrics = effective
    _metrics.clear()
    _pixels.clear()


# The loading screen can ask for sizes before a config watcher exists. Check
# the snapshot on read and resolve only the named metrics actually requested.
static func _refresh_sizing() -> void:
    _metrics.clear()
    _pixels.clear()
    _scales = {
        "font": Config.number("ui.sizing", "font_scale", 1., .75, 1.3),
        "icon": Config.number("ui.sizing", "icon_scale", 1., .6, 1.3),
        "control": Config.number("ui.sizing", "control_scale", 1., .8, 1.25),
        "spacing": Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35),
        "corner": Config.number("ui.sizing", "corner_scale", 1., 0., 1.5),
    }
    _smoothing = Config.number("ui.paint", "outline_smoothing_px", 1.5, .75, 2.)
    _cached_revision = Config.revision


static func metric(token: StringName) -> int:
    if _cached_revision != Config.revision: _refresh_sizing()
    if not _metrics.has(token): _metrics[token] = _resolve_metric(token)
    return _metrics[token]


static func _resolve_metric(token: StringName) -> int:
    var local_key := _local_metric_key(token)
    if _effective_theme_metrics.has(token) and Config.local_value(METRICS, local_key) == null:
        return _effective_theme_metrics[token]
    var rule: Array = RULES[local_key]
    return Config.integer(METRICS, local_key, rule[0], rule[1], rule[2])


static func _local_metric_key(token: StringName) -> StringName:
    # Earlier profiles used one rule for both the dividers and raised buttons.
    if token in BUTTON_LINES and Config.local_value(METRICS, token) == null and Config.local_value(METRICS, RULE) != null:
        return RULE
    return token


static func scale_for(kind: String) -> float:
    if _cached_revision != Config.revision: _refresh_sizing()
    return _scales.get(kind, 1.)


static func outline_smoothing() -> float:
    if _cached_revision != Config.revision: _refresh_sizing()
    return _smoothing


static func px(token: StringName) -> int:
    if _cached_revision != Config.revision: _refresh_sizing()
    if not _pixels.has(token):
        _pixels[token] = roundi(metric(token) * scale_for(RULES[token][3]))
    return _pixels[token]


static func part_metric(part: String, state: String, field: String, fallback: Variant) -> Variant:
    var value: Variant = Interface.component(part, state, field)
    if value == null or (fallback is StringName and Config.local_value(METRICS, _local_metric_key(fallback)) != null):
        return fallback
    if value is int or value is float: return int(value)
    var token := StringName(value)
    return token if RULES.has(token) else fallback


# A measured extent (for example a HUD slot from ui.hud) keeps its own units.
# Zero deliberately removes spacing, borders, corners or a minimum.
static func scaled(value: Variant, family: String) -> int:
    if value is StringName: return px(value)
    return roundi(float(value) * scale_for(family)) if value else 0
