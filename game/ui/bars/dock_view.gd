extends RefCounted
## The dock and the Pockets bar share one shape: a 64 px white bar of 48 px cells.
## Both run across or down. The desktop dock and the HUD build them from data.
const Kit := preload("res://ui/bars/kit.gd")

# App kinds drawn with the spec's icon set: icon and tile tone.
const APP_ICONS := {
    "t3": ["code", "k"], "terminal": ["term", "n"], "claude": ["spark", "r"], "claude_chat": ["chat", "r"],
    "codex": ["cloudterm", "k"], "chrome": ["net", "k"], "firefox": ["net", "k"], "browser": ["net", "k"],
    "tuner": ["radio", "r"], "opencode": ["braces", "n"], "nautilus": ["fold", "n"], "drawer": ["fold", "n"],
    "editor": ["doc", "n"], "mousepad": ["doc", "n"], "calculator": ["calc", "n"], "archive": ["archive", "n"],
    "camera": ["cam", "w"], "album": ["img", "w"], "phone": ["phone", "w"], "watch": ["watch", "m"],
    "visor": ["vr", "m"], "devices": ["mon", "m"], "bag": ["bag", "w"], "launcher": ["srch", "n"],
    "quick_find": ["srch", "n"], "app_library": ["grid", "k"], "system_panel": ["sl", "n"], "build": ["ham", "m"],
    "board": ["tile", "k"], "browser_app": ["net", "k"], "pip_chat": ["chat", "k"], "snapmaker": ["printer", "m"],
    "tailscale": ["nodes", "n"], "hermes": ["bot", "r"], "style": ["shirt", "n"], "outfits": ["shirt", "n"], "settings": ["gear", "n"], "help": ["help", "n"],
}


static func app_icon(kind: String) -> Array:
    var key := kind.trim_prefix("app_").trim_prefix("linux_app:").to_lower()
    if APP_ICONS.has(key): return APP_ICONS[key]
    for name: String in APP_ICONS:
        if key.contains(name): return APP_ICONS[name]
    return []


## A bar shell: 64 tall across, 64 wide down.
static func shell(parent: Node, vertical: bool, name: String) -> PanelContainer:
    var radius := Kit.n("dock_radius_px")
    var pad := Kit.n("dock_padding_px")
    var p := Kit.panel(parent, "surface", radius, "float")
    var style: StyleBoxFlat = p.get_theme_stylebox("panel")
    # Across, the bar's height centres its contents; down, the ends get the same
    # inset the 44 px Apps tile and desk well have at the sides.
    if vertical: Kit.padded(style, 0, pad + Kit.of(2))
    else: Kit.padded(style, pad, 0)
    p.name = name
    if vertical: p.custom_minimum_size.x = Kit.n("dock_height_px")
    else: p.custom_minimum_size.y = Kit.n("dock_height_px")
    return p


## A 48 px cell holding an app or item. `entry` keys: icon, tone, texture, photo,
## running, held, number, tip, action, context, empty, reserved.
static func cell(parent: Node, entry: Dictionary, dots := true) -> Button:
    var side := Kit.n("cell_px")
    var b := Button.new()
    b.custom_minimum_size = Vector2(side, side)
    b.focus_mode = Control.FOCUS_ALL
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    var radius := Kit.of(12)
    var held: bool = entry.get("held", false)
    var rest := Kit.box("selected" if held else "", radius, "", false, "ink" if held else "", Kit.of(2))
    b.add_theme_stylebox_override("normal", rest)
    b.add_theme_stylebox_override("hover", Kit.box("selected" if held else "hover", radius, "", false, "ink" if held else "", Kit.of(2)))
    b.add_theme_stylebox_override("pressed", Kit.box("selected", radius, "", false, "ink" if held else "", Kit.of(2)))
    b.add_theme_stylebox_override("hover_pressed", b.get_theme_stylebox("pressed"))
    b.add_theme_stylebox_override("disabled", rest)
    var ring := Kit.box("", radius + Kit.of(3), "", false, "ink", Kit.of(2))
    ring.set_expand_margin_all(Kit.of(3))
    b.add_theme_stylebox_override("focus", ring)
    var tile := Kit.n("cell_tile_px")
    var corner := Vector2.ONE * (side - tile) * .5
    var empty: bool = entry.get("empty", false)
    if empty:
        # An empty pocket is the same tile, faint, with its number in the middle.
        var faint := Panel.new()
        faint.add_theme_stylebox_override("panel", Kit.box("tile_system", Kit.tile_radius(tile), "", false, "tile_line"))
        faint.modulate.a = .45
        faint.mouse_filter = Control.MOUSE_FILTER_IGNORE
        b.add_child(faint)
        faint.position = corner
        faint.size = Vector2(tile, tile)
    else:
        var art: Control
        if entry.get("reserved", false):
            art = Kit.picture(b, Kit.tile("lock", "n", tile, entry.has("number")), tile)
        elif entry.get("icon", ""):
            art = Kit.picture(b, Kit.tile(entry.icon, entry.get("tone", "n"), tile, entry.has("number")), tile)
        elif entry.get("photo", false):
            art = Kit.picture(b, Kit.thumbnail(entry.get("texture"), tile, Kit.tile_radius(tile)), tile)
        else:
            art = Kit.tile_with(b, entry.get("texture"), tile, Kit.of(24 if entry.has("number") else 28))
            if entry.has("number"): art.get_child(0).position -= Vector2.ONE * Kit.of(2)
        art.position = corner
        art.size = Vector2(tile, tile)
    if entry.get("running", false) and dots:
        var dot := Panel.new()
        dot.add_theme_stylebox_override("panel", Kit.box("ink", Kit.of(2), "", false))
        dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
        b.add_child(dot)
        dot.size = Vector2.ONE * Kit.of(4)
        dot.position = Vector2((side - dot.size.x) * .5, side - Kit.of(2) - dot.size.y)
    if entry.has("number"):
        # The slot number sits inside the tile, with no chip of its own; over a
        # photo it gets a soft shadow so it stays readable.
        var l := Kit.label(null, str(entry.number), "type_key_px", "control", "faint" if empty else "soft")
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if empty else HORIZONTAL_ALIGNMENT_RIGHT
        l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if empty else VERTICAL_ALIGNMENT_BOTTOM
        if entry.get("photo", false):
            l.add_theme_color_override(&"font_color", Color.WHITE)
            l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, .55))
            l.add_theme_constant_override(&"shadow_outline_size", Kit.of(3))
        l.add_theme_constant_override(&"line_spacing", 0)
        b.add_child(l)
        if empty:
            l.position = corner
            l.size = Vector2(tile, tile)
        else:
            var fit := l.get_combined_minimum_size()
            l.size = fit
            l.position = corner + Vector2(tile, tile) - fit - Vector2(Kit.of(4), Kit.of(1))
    var tip: String = entry.get("tip", "")
    if tip:
        b.tooltip_text = tip
        b.accessibility_name = tip
    var action: Callable = entry.get("action", Callable())
    if action.is_valid(): b.pressed.connect(action)
    var context: Callable = entry.get("context", Callable())
    if context.is_valid():
        b.gui_input.connect(context)
        b.set_meta(&"own_context", true)
    if parent: parent.add_child(b)
    return b


## The row of cells in the dock or Pockets bar. A bar resized past one cell's
## thickness runs its `count` cells in `lines` rows (across) or columns (down).
static func cells(parent: Node, vertical: bool, lines: int, count: int) -> Container:
    var gap := Kit.n("cell_gap_px")
    if lines <= 1: return Kit.box_for(vertical, parent, gap)
    var grid := GridContainer.new()
    grid.columns = lines if vertical else ceili(float(count) / lines)
    grid.add_theme_constant_override(&"h_separation", gap)
    grid.add_theme_constant_override(&"v_separation", gap)
    grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
    grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    if parent: parent.add_child(grid)
    return grid


## The desk switcher: one 40 px tile per desk with its number. The current
## desk has the selected fill; the others are plain until hovered.
static func desks(parent: Node, entries: Array, vertical: bool) -> BoxContainer:
    var row := Kit.box_for(vertical, null, Kit.of(4))
    row.name = "Desks"
    row.accessibility_name = L10n.text("Desks")
    row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    var side := Kit.n("cell_tile_px")
    var radius := Kit.tile_radius(side)
    for entry: Dictionary in entries:
        var on: bool = entry.get("current", false)
        var b := Button.new()
        b.name = "Desk%d" % int(entry.get("number", 0))
        b.text = str(entry.get("label", entry.get("number", "")))
        b.custom_minimum_size = Vector2(side, side)
        b.focus_mode = Control.FOCUS_ALL
        b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
        b.add_theme_font_override(&"font", Kit.U.font(Kit.weight("title" if on else "control")))
        b.add_theme_font_size_override(&"font_size", Kit.type(14))
        var face := Kit.box("selected" if on else "", radius, "", false)
        b.add_theme_stylebox_override("normal", face)
        b.add_theme_stylebox_override("hover", Kit.box("selected" if on else "hover", radius, "", false))
        b.add_theme_stylebox_override("pressed", Kit.box("selected", radius, "", false))
        b.add_theme_stylebox_override("hover_pressed", Kit.box("selected", radius, "", false))
        var ring := Kit.box("", radius + Kit.of(3), "", false, "ink", Kit.of(2))
        ring.set_expand_margin_all(Kit.of(3))
        b.add_theme_stylebox_override("focus", ring)
        for key: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
            b.add_theme_color_override(key, Kit.c("ink" if on else "soft"))
        var tip: String = entry.get("tip", "")
        if tip:
            b.tooltip_text = tip
            b.accessibility_name = tip
        var action: Callable = entry.get("action", Callable())
        if action.is_valid(): b.pressed.connect(action)
        row.add_child(b)
    if parent: parent.add_child(row)
    return row


## Build the whole dock. `data` keys: desks (Array), apps (Array of cell entries),
## apps_action (Callable), options (Dictionary).
static func dock(parent: Node, data: Dictionary, vertical: bool) -> PanelContainer:
    var bar := shell(parent, vertical, "BarsDock")
    var row := Kit.box_for(vertical, bar, Kit.of(4) if vertical else Kit.n("dock_spacing_px"))
    var options: Dictionary = data.get("options", {})
    var desk_list: Array = data.get("desks", [])
    if options.get("desks", true) and desk_list.size() > 0:
        desks(row, desk_list, vertical)
        Kit.divider(row, vertical)
    var apps: Array = data.get("apps", [])
    if apps:
        var app_cells := cells(row, vertical, int(data.get("lines", 1)), apps.size())
        app_cells.name = "DockApps"
        for entry: Dictionary in apps:
            var e := entry.duplicate()
            if not options.get("names", true): e.erase("tip")
            cell(app_cells, e, options.get("dots", true))
        Kit.divider(row, vertical)
    var action: Callable = data.get("apps_action", Callable())
    var tip := L10n.text("Apps") + "    " + str(data.get("apps_key", ""))
    var apps_button := Kit.button(row, "pri", action, false, tip.strip_edges())
    apps_button.name = "DockAppsButton"
    if vertical:
        apps_button.custom_minimum_size = Vector2.ONE * Kit.of(44)
        # A square tile, centred like the cells, never stretched to the bar's edges.
        apps_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        Kit.content(apps_button, "grid")
    else:
        Kit.content(apps_button, "grid", L10n.text("Apps"))
    return bar


class Dashed extends Control:
    var radius := 11.
    var color := Color.GRAY
    var width := 1.5

    func _draw() -> void:
        var r := minf(radius, minf(size.x, size.y) * .5)
        var inset := width * .5
        var a := Vector2(inset, inset)
        var b := size - Vector2(inset, inset)
        var dash := maxf(2., width * 2.6)
        draw_dashed_line(Vector2(a.x + r, a.y), Vector2(b.x - r, a.y), color, width, dash)
        draw_dashed_line(Vector2(a.x + r, b.y), Vector2(b.x - r, b.y), color, width, dash)
        draw_dashed_line(Vector2(a.x, a.y + r), Vector2(a.x, b.y - r), color, width, dash)
        draw_dashed_line(Vector2(b.x, a.y + r), Vector2(b.x, b.y - r), color, width, dash)
        draw_arc(Vector2(a.x + r, a.y + r), r - inset * 0., PI, PI * 1.5, 8, color, width, true)
        draw_arc(Vector2(b.x - r, a.y + r), r, PI * 1.5, TAU, 8, color, width, true)
        draw_arc(Vector2(b.x - r, b.y - r), r, 0., PI * .5, 8, color, width, true)
        draw_arc(Vector2(a.x + r, b.y - r), r, PI * .5, PI, 8, color, width, true)
