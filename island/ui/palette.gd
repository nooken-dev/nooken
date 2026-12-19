extends RefCounted
## Paint roles stay stable when the active appearance or its TOML colors change.
const Config := preload("res://config/game_config.gd")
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


static func section() -> String:
    return "ui.palette.dark" if dark else "ui.palette.light"


static func variable_tables() -> PackedStringArray:
    return PackedStringArray(["ui.colors.dark" if dark else "ui.colors.light", "ui.colors"])


static func resolve(paint: Variant, usage := "surface") -> Color:
    if paint is Color: return paint
    if paint is Callable: return paint.call(usage)
    if not (paint is String or paint is StringName): return Color.TRANSPARENT
    var name := String(paint)
    var split := name.rfind(".")
    var group := name.left(split) if split >= 0 else ""
    var value: Variant = color_value(group, name.substr(split + 1), usage)
    return value if value is Color else Color.TRANSPARENT


static func color_value(group: String, key: String, usage := "") -> Variant:
    var suffix := "." + group if group else ""
    var variables := variable_tables()
    if group.is_empty():
        # Existing machine-local overrides at the palette root still take precedence.
        var shared_override: Variant = Config.color_value("ui.palette", key, false, variables)
        if shared_override is Color: return shared_override
    var tables := [section() + suffix, "ui.palette.shared" + suffix]
    var keys := [key + "_" + usage, key] if usage else [key]
    for bundled: bool in [false, true]:
        for name: String in keys:
            for table: String in tables:
                var value: Variant = Config.color_value(table, name, bundled, variables)
                if value is Color: return value
    return null


static func apply(mode: String) -> bool:
    var enabled := mode == "dark" or (mode == "system" and DisplayServer.is_dark_mode())
    if dark == enabled: return false
    dark = enabled
    return true
