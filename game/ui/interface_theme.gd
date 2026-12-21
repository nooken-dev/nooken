extends RefCounted
## Select one complete interface recipe for the shared Paint controls.
const Config := preload("res://config/game_config.gd")
const Spec := preload("res://ui/interface_spec.gd")
const Parts := preload("res://ui/interface_parts.gd")
const SECTION := "ui.interface"
# HUD toolbar and selected shortcut buttons were plain buttons before recipes could name them.
const PART_FALLBACKS := {"toolbar_button": "button", "shortcut": "button"}

static var _packages: Dictionary[String, Dictionary] = {}
static var _active := ""
static var _faces := {}
static var _icons := {}
static var _layouts := {}
static var _components := {}
static var _allow := true


static func set_package(id: String, recipe: Dictionary, faces: Dictionary) -> void:
    if recipe.is_empty(): _packages.erase(id)
    else: _packages[id] = {"recipe": recipe, "faces": faces}


static func refresh() -> bool:
    _allow = Config.flag(SECTION, "allow_theme_packages", true)
    var packages := _packages.keys()
    packages.sort()
    _active = packages[0] if _allow and packages else ""
    var selected: Dictionary = _packages.get(_active, {})
    var recipe: Dictionary = selected.get("recipe", {})
    var faces: Dictionary = selected.get("faces", {})
    var glyphs: Dictionary = recipe.get("icons", {})
    var previous_controls: Dictionary = _layouts.get("controls", {})
    var repaint_assets := faces != _faces or glyphs != _icons
    _faces = faces
    _icons = glyphs
    _layouts = recipe.get("layout", {}).duplicate(true)
    _components = recipe.get("components", {})
    if _active:
        for slot: String in Spec.LAYOUT_KEYS:
            var fields: Dictionary = _layouts.get(slot, {})
            for field: String in Spec.LAYOUT_KEYS[slot]:
                var value: Variant = Config.local_value(SECTION + "." + slot, field)
                if Spec.valid_layout_value(slot, field, value): fields[field] = value
            if fields: _layouts[slot] = fields
    return repaint_assets or previous_controls != _layouts.get("controls", {})


static func active_id() -> String:
    return _active


static func packages_allowed() -> bool:
    return _allow


static func paint_order(ids: Array) -> Array:
    if not _allow: return []
    var result := ids.filter(func(id: String): return not _packages.has(id))
    result.sort()
    if ids.has(_active): result.push_front(_active)
    return result


static func font(role: String) -> Font:
    return _faces.get(role)


static func icon(symbol: String) -> String:
    return _icons.get(symbol, "")


static func layout(slot: String, page := "") -> Dictionary:
    var result: Dictionary = _layouts.get(slot, {}).duplicate(true)
    if _active and slot == "menu" and page:
        result.merge(_layouts.get("pages", {}).get(page, {}).duplicate(true), true)
        # A player's shared layout choice also wins over a recipe's page-specific choice.
        for field: String in Spec.LAYOUT_KEYS.menu:
            var local: Variant = Config.local_value(SECTION + ".menu", field)
            if Spec.valid_layout_value("menu", field, local): result[field] = local
    return result


static func control(key: String, fallback: Variant) -> Variant:
    return _layouts.get("controls", {}).get(key, fallback)


static func component(part: String, state: String, field: String) -> Variant:
    if not _active or not part: return null
    var base := part.get_slice(".", 0)
    var names := [part] if base == part else [part, base]
    # Newer parts keep following the recipe for the control they replaced.
    if PART_FALLBACKS.has(base): names.append(PART_FALLBACKS[base])
    var states := [state]
    if state == "hover_pressed": states.append("pressed")
    for name: String in names:
        for candidate: String in states:
            var section := SECTION + ".components." + name
            if candidate: section += ".states." + candidate
            var local: Variant = Config.local_value(section, field)
            if local != null and Parts.valid_value(candidate, field, local): return local
    for name: String in names:
        var recipe: Dictionary = _components.get(name, {})
        for candidate: String in states:
            var fields: Dictionary = recipe.get("states", {}).get(candidate, {}) if candidate else recipe
            if fields.has(field): return fields[field]
    return null


static func ordered(slot: String, available: Array) -> Array:
    var result := []
    for id: String in _layouts.get("menus", {}).get(slot, []):
        if available.has(id): result.append(id)
    for id: Variant in available:
        if not result.has(id): result.append(id)
    return result
