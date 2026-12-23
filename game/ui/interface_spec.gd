extends RefCounted
## Versioned, data-only interface recipe. Plugins describe presentation, while
## the host supplies every action and retains ownership of its live controls.

const VERSION := 1
const Parts := preload("res://ui/interface_parts.gd")
const MAX_FONT_BYTES := 1024 * 1024
const FONT_ROLES := ["body", "heading"]
const LAYOUT_KEYS := {
    "menu": ["anchor", "align", "navigation", "chrome", "slots", "width", "dividers"],
    "hud": ["top_anchor", "bottom_anchor", "labels", "pocket_shape", "compact"],
    "menus": ["settings", "island", "hud_top", "hud_bottom"],
    "controls": ["bevels", "shadows", "icon_stroke", "icon_corners", "icon_fill", "icon_grid",
        "toggle_labels", "motion_scale"],
    "window": ["title_height_px", "max_title_height_px", "resize_grip_px", "button_width_px",
        "button_face_px", "button_gap_px",
        "button_inset_px", "corner_radius_fraction", "title_text_px", "button_icon_px", "show_title_bar",
        "show_border", "border_width_px", "corner_radius_px", "show_shadow", "shadow_quality",
        "shadow_size_px", "shadow_opacity", "action_side", "title_alignment"],
}
const MENU_SLOTS := ["trail", "header", "navigation", "body", "footer"]
const WINDOW_TOGGLES := ["show_title_bar", "show_border", "show_shadow"]
const SHADOW_QUALITIES := ["low", "medium", "high"]
# Game-owned window decorations use physical pixels.
const WINDOW_GEOMETRY := {
    "title_height_px": [28., 20., 56.], "max_title_height_px": [32., 20., 72.],
    "resize_grip_px": [8., 4., 24.], "button_width_px": [30., 22., 48.],
    "button_face_px": [0, 0, 40], "button_gap_px": [0, 0, 12],
    "button_inset_px": [4., 2., 16.], "corner_radius_fraction": [.8, 0., 1.],
    "title_text_px": [13, 10, 22], "button_icon_px": [18, 10, 28],
    "border_width_px": [4., 1., 12.], "corner_radius_px": [12., 0., 64.],
    "shadow_size_px": [14., 0., 40.], "shadow_opacity": [.42, 0., 1.],
}
const PATH_STEPS := {"m": 2, "l": 2, "h": 1, "v": 1, "c": 6,
    "s": 4, "q": 4, "t": 2, "a": 7, "z": 0}


static func read(value: Variant, files: Dictionary, full: bool) -> Dictionary:
    if not value is Dictionary:
        return {"error": L10n.text("The interface recipe needs a versioned object.")}
    var version: Variant = value.get("version")
    if typeof(version) not in [TYPE_INT, TYPE_FLOAT] or version != VERSION:
        return {"error": L10n.text("This game supports interface recipe version %d.") % VERSION}
    if value.keys().any(func(key: String): return key not in ["version", "fonts", "icons", "layout", "components"]):
        return {"error": L10n.text("List interface fonts, icons, layout, and components in the recipe.")}
    var fonts: Variant = value.get("fonts", {})
    if not fonts is Dictionary:
        return {"error": L10n.text("List interface fonts by role.")}
    var font_path := RegEx.create_from_string("^fonts/[a-zA-Z0-9][a-zA-Z0-9_.-]{0,100}\\.(ttf|otf)$")
    for role: String in fonts:
        var path: Variant = fonts[role]
        if role not in FONT_ROLES or not path is String or not font_path.search(path) or (full and not files.has(path)):
            return {"error": L10n.text("Use body or heading with a .ttf or .otf file in the ZIP's fonts folder.")}
    var icons: Variant = value.get("icons", {})
    if not icons is Dictionary or icons.size() > 192:
        return {"error": L10n.text("List up to 192 interface icon paths by symbol.")}
    var commands := RegEx.create_from_string("[MmLlHhVvCcSsQqTtAaZz][^MmLlHhVvCcSsQqTtAaZz]*")
    var numbers := RegEx.create_from_string("[-+]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)")
    var whitespace := RegEx.create_from_string("^[ ,\\t\\n\\r]*$")
    var symbol := RegEx.create_from_string("^[a-z][a-z0-9_]{0,63}$")
    for key: String in icons:
        var path: Variant = icons[key]
        if not symbol.search(key) or not path is String or not _icon_path(path, commands, numbers, whitespace):
            return {"error": L10n.text("Use a symbol name and a bounded SVG path for icon %s.") % key}
    var layout: Variant = value.get("layout", {})
    if not layout is Dictionary:
        return {"error": L10n.text("List interface layout slots by name.")}
    for slot: String in layout:
        var fields: Variant = layout[slot]
        if slot == "pages":
            if not _page_layouts(fields): return {"error": L10n.text("Use menu layout fields for known or optional page IDs.")}
            continue
        if not LAYOUT_KEYS.has(slot) or not fields is Dictionary:
            return {"error": L10n.text("Unsupported interface layout slot: %s.") % slot}
        for field: String in fields:
            if not valid_layout_value(slot, field, fields[field]):
                return {"error": L10n.text("Unsupported interface layout value for %s.%s.") % [slot, field]}
    var components: Variant = value.get("components", {})
    var component_error := Parts.validate(components)
    if component_error: return {"error": component_error}
    if fonts.is_empty() and icons.is_empty() and components.is_empty() and \
            layout.values().all(func(fields: Dictionary): return fields.is_empty()):
        return {"error": L10n.text("The interface recipe needs a font, icon, layout, or component setting.")}
    return {"version": VERSION, "fonts": fonts, "icons": icons, "layout": layout, "components": components}


static func valid_layout_value(slot: String, field: String, value: Variant) -> bool:
    if field not in LAYOUT_KEYS.get(slot, []): return false
    match slot + "." + field:
        "menu.anchor": return value in ["left", "center", "right"]
        "menu.align": return value in ["top", "center", "bottom"]
        "menu.navigation": return value in ["rail", "leading", "trailing", "top", "picker"]
        "menu.chrome": return value in ["stock", "plain", "preferences"]
        "menu.slots": return _unique_ids(value, MENU_SLOTS)
        "menu.dividers": return _unique_ids(value)
        "menu.width": return value in ["book_width", "book_wide_width"]
        "hud.top_anchor": return value in ["top_left", "top_center", "top_right"]
        "hud.bottom_anchor": return value in ["bottom_left", "bottom_center", "bottom_right"]
        "hud.pocket_shape": return value in ["round", "control"]
        "hud.labels", "hud.compact", "controls.bevels", "controls.shadows", "controls.icon_fill", "controls.toggle_labels":
            return value is bool
        "controls.icon_corners": return value in ["round", "square"]
        "controls.icon_stroke": return _in_range(value, 1., 3.)
        "controls.icon_grid": return _in_range(value, 16., 48.) and value == floorf(value)
        "controls.motion_scale": return _in_range(value, 0., 4.)
        "window.shadow_quality": return value in SHADOW_QUALITIES
        "window.action_side": return value in ["leading", "trailing"]
        "window.title_alignment": return value in ["left", "center", "right"]
    if slot == "window":
        if field in WINDOW_TOGGLES: return value is bool
        var rule: Array = WINDOW_GEOMETRY[field]
        return _in_range(value, rule[1], rule[2]) and (not rule[0] is int or value == floorf(value))
    return slot == "menus" and _unique_ids(value)


static func _page_layouts(value: Variant) -> bool:
    if not value is Dictionary or value.size() > 128: return false
    var identifier := RegEx.create_from_string("^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,95}$")
    for page: String in value:
        var fields: Variant = value[page]
        if not identifier.search(page) or not fields is Dictionary: return false
        for field: String in fields:
            if not valid_layout_value("menu", field, fields[field]): return false
    return true


static func _in_range(value: Variant, low: float, high: float) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and value >= low and value <= high


static func valid_future_metric(value: Variant) -> bool:
    return _in_range(value, -4096., 4096.) and value == floorf(value)


static func _unique_ids(value: Variant, choices := []) -> bool:
    if not value is Array or value.size() > 64: return false
    var names := RegEx.create_from_string("^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,95}$")
    var seen := {}
    for id: Variant in value:
        if not id is String or not names.search(id) or seen.has(id) or (choices and not choices.has(id)):
            return false
        seen[id] = true
    return true


static func _icon_path(path: String, commands: RegEx, numbers: RegEx, whitespace: RegEx) -> bool:
    if path.length() > 4096 or (not path.begins_with("M") and not path.begins_with("m")):
        return false
    var segments := commands.search_all(path)
    if segments.size() > 192: return false
    var draws := false
    for segment in segments:
        var command := segment.get_string()[0].to_lower()
        var parameters := segment.get_string().substr(1)
        var components := numbers.search_all(parameters)
        var arity: int = PATH_STEPS[command]
        if not whitespace.search(numbers.sub(parameters, "", true)): return false
        if arity == 0:
            if not components.is_empty(): return false
        elif components.is_empty() or components.size() % arity != 0:
            return false
        for index in components.size():
            var number := components[index].get_string().to_float()
            if not _in_range(number, -48., 72.): return false
            if command == "a" and index % arity in [3, 4] and number not in [0., 1.]: return false
        if command != "m" and command != "z" or command == "m" and components.size() > 2:
            draws = true
    return draws


static func open_fonts(recipe: Dictionary, files: Dictionary) -> Dictionary:
    var faces := {}
    var loaded := {}
    for role: String in recipe.get("fonts", {}):
        var path: String = recipe.fonts[role]
        if not loaded.has(path):
            var bytes: PackedByteArray = files.get(path, PackedByteArray())
            if not _font_container(bytes):
                return {"error": L10n.text("%s needs a single TrueType or OpenType face up to 1 MiB.") % path}
            var face := FontFile.new()
            face.data = bytes
            # The host still supplies fallbacks for scripts the custom face does not cover.
            if face.get_font_name().is_empty() or not face.has_char(65):
                return {"error": L10n.text("Could not read the interface font %s.") % path}
            loaded[path] = face
        faces[role] = loaded[path]
    return {"faces": faces}


static func _font_container(bytes: PackedByteArray) -> bool:
    if bytes.size() < 28 or bytes.size() > MAX_FONT_BYTES: return false
    if bytes.decode_u32(0) != 0x00000100 and bytes.slice(0, 4).get_string_from_ascii() != "OTTO":
        return false
    var count := (bytes[4] << 8) | bytes[5]
    var data_begin := 12 + 16 * count
    if count < 1 or count > 128 or data_begin > bytes.size(): return false
    for index in count:
        var record := 12 + 16 * index
        var offset := _be32(bytes, record + 8)
        var length := _be32(bytes, record + 12)
        if offset < data_begin or offset > bytes.size() or length > bytes.size() - offset: return false
    return true


static func _be32(bytes: PackedByteArray, offset: int) -> int:
    return (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]
