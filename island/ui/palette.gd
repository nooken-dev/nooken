extends RefCounted
## Paint roles stay stable when the active appearance or its TOML colors change.
const Config := preload("res://config/game_config.gd")
const Interface := preload("res://ui/interface_theme.gd")
const MODES := ["dark", "light", "system"]
const PAPER := &"paper"
const WHITE := &"white"
const INK := &"ink"
const SOFT := &"soft"
const PINE := &"pine"
const DARK := &"dark"
const TEAL := &"teal"
const MINT := &"mint"
const SEA := &"sea"
const SUN := &"sun"
const GOLD := &"gold"
const GOLD_INK := &"gold_ink"
const TANGERINE := &"tangerine"
const CORAL := &"coral"
const FOG := &"fog"
const NIGHT := &"night"
const CLEAR := &"clear"
const GHOST := &"ghost"
const SHORTCUT_HOVER := &"shortcut_hover"

static var dark := false
static var _plugin_defaults: Dictionary = {}
static var _plugin_overrides: Dictionary = {}
static var _theme_packages: Array = []
static var _host_colors: Dictionary = {}
static var _host_theme_packages: Array = []


static func section() -> String:
    return "ui.palette.dark" if dark else "ui.palette.light"


static func variable_tables() -> PackedStringArray:
    return PackedStringArray(["ui.colors.dark" if dark else "ui.colors.light", "ui.colors"])


static func resolve(paint: Variant, usage := "surface") -> Color:
    if paint is Color: return paint
    if paint is Callable: return paint.call(usage)
    var value: Variant = named_color(paint, usage)
    return value if value is Color else Color.TRANSPARENT


static func named_color(paint: Variant, usage: String) -> Variant:
    if not (paint is String or paint is StringName): return null
    var name := String(paint)
    var split := name.rfind(".")
    var group := name.left(split) if split >= 0 else ""
    return color_value(group, name.substr(split + 1), usage)


static func local_paint(paint: Variant, usage: String) -> Variant:
    if not (paint is String or paint is StringName): return null
    var name := String(paint)
    var split := name.rfind(".")
    var suffix := "." + name.left(split) if split >= 0 else ""
    var key := name.substr(split + 1)
    var tables := [section() + suffix, "ui.palette.shared" + suffix]
    if suffix.is_empty(): tables.push_front("ui.palette")
    var variables := variable_tables()
    for role: String in [key + "_" + usage, key]:
        for table: String in tables:
            var configured: Variant = Config.local_color_value(table, role, variables)
            if configured is Color: return configured
    return null


static func is_host_theme_role(role: String, allow_future := false) -> bool:
    var split := role.rfind(".")
    var group := role.left(split) if split >= 0 else ""
    if split == 0 or group.get_slice(".", 0) in ["plugins", "plugin_defaults"]: return false
    var suffix := "." + group if group else ""
    var key := role.substr(split + 1)
    for mode: String in ["shared", "light", "dark"]:
        if Config.has_bundled_color("ui.palette." + mode + suffix, key): return true
    if not allow_future or role.length() > 120: return false
    var identifier := RegEx.create_from_string("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_-]*)*$")
    return identifier.search(role) != null


static func color_value(group: String, key: String, usage := "") -> Variant:
    if group.begins_with("plugins."):
        var scoped: Variant = _plugin_color(group.trim_prefix("plugins."), key, usage)
        if scoped is Color: return scoped
        return color_value("", key, usage)
    var suffix := "." + group if group else ""
    var variables := variable_tables()
    if group.is_empty():
        # Existing machine-local overrides at the palette root still take precedence.
        var shared_override: Variant = Config.color_value("ui.palette", key, false, variables)
        if shared_override is Color: return shared_override
    var tables := [section() + suffix, "ui.palette.shared" + suffix]
    var keys := [key + "_" + usage, key] if usage else [key]
    if not _host_theme_packages.is_empty():
        var mode := "dark" if dark else "light"
        var theme_keys := keys.map(func(name: String) -> String: return group + "." + name) if group else keys
        for package: String in _host_theme_packages:
            var themed: Variant = _package_color(_host_colors[package], theme_keys, mode, variables)
            if not themed is Color: continue
            for name: String in keys:
                for table: String in tables:
                    var local: Variant = Config.local_color_value(table, name, variables)
                    if local is Color: return local
            return themed
    for bundled: bool in [false, true]:
        for name: String in keys:
            for table: String in tables:
                var value: Variant = Config.color_value(table, name, bundled, variables)
                if value is Color: return value
    return null


static func set_plugin_colors(id: String, defaults: Dictionary, overrides: Dictionary, host: Dictionary) -> void:
    if defaults.is_empty(): _plugin_defaults.erase(id)
    else: _plugin_defaults[id] = defaults
    if overrides.is_empty(): _plugin_overrides.erase(id)
    else: _plugin_overrides[id] = overrides
    _theme_packages = _plugin_overrides.keys()
    _theme_packages.sort()
    if host.is_empty(): _host_colors.erase(id)
    else: _host_colors[id] = host


static func refresh_theme_packages() -> void:
    _host_theme_packages = Interface.paint_order(_host_colors.keys())


static func plugin_state(paint: Variant, state: String, usage := "") -> Variant:
    if not (paint is String or paint is StringName): return null
    var name := String(paint)
    var split := name.rfind(".")
    if split < 8 or not name.begins_with("plugins."): return null
    var role := name.substr(split + 1)
    # Look for the ordinary pressed role in each layer before consulting
    # lower-priority colors for a pressed button under the pointer.
    var fallback := role + "_pressed" if state == "hover_pressed" else ""
    return _plugin_color(name.substr(8, split - 8), role + "_" + state, usage, fallback)


static func _plugin_color(id: String, role: String, usage: String, fallback := "") -> Variant:
    var mode := "dark" if dark else "light"
    var variables := variable_tables()
    var keys := [role + "_" + usage, role] if usage else [role]
    if fallback:
        if usage: keys.append(fallback + "_" + usage)
        keys.append(fallback)
    for key: String in keys:
        for layer: String in [mode, "shared"]:
            var value: Variant = Config.color_value("ui.palette.%s.plugins.%s" % [layer, id], key, false, variables)
            if value is Color: return value
    for package: String in _theme_packages:
        var value: Variant = _package_color(_plugin_overrides[package].get(id, {}), keys, mode, variables)
        if value is Color: return value
    var authored: Variant = _package_color(_plugin_defaults.get(id, {}), keys, mode, variables)
    if authored is Color: return authored
    for bundled: bool in [false, true]:
        for key: String in keys:
            for layer: String in [mode, "shared"]:
                var value: Variant = Config.color_value("ui.palette.%s.plugin_defaults.%s" % [layer, id], key, bundled, variables)
                if value is Color: return value
    return null


static func _package_color(palette: Dictionary, keys: Array, mode: String, variables: PackedStringArray) -> Variant:
    for key: String in keys:
        for layer: String in [mode, "shared"]:
            var table: Dictionary = palette.get(layer, {})
            var value: Variant = Config.resolve_color(table.get(key), variables)
            if value is Color: return value
    return null


static func apply(mode: String) -> bool:
    var enabled := mode == "dark" or (mode == "system" and DisplayServer.is_dark_mode())
    if dark == enabled: return false
    dark = enabled
    return true
