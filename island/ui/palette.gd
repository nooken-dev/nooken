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


static func resolve(paint: Variant, usage := "surface") -> Color:
    if paint is Color: return paint
    if paint is Callable: return paint.call(usage)
    if not (paint is String or paint is StringName): return Color.TRANSPARENT
    var name := String(paint)
    var table := section()
    var split := name.rfind(".")
    if split >= 0:
        table += "." + name.left(split)
        name = name.substr(split + 1)
    else:
        # A shared override also works with existing machine-local palette patches.
        var shared: Variant = Config.color_value("ui.palette", name)
        if shared is Color: return shared
    var state := "%s_%s" % [name, usage]
    var value: Variant = Config.color_value(table, state)
    if value is Color: return value
    value = Config.color_value(table, name)
    if value is Color: return value
    value = Config.color_value(table, state, true)
    if value is Color: return value
    value = Config.color_value(table, name, true)
    return value if value is Color else Color.TRANSPARENT


static func apply(mode: String) -> bool:
    var enabled := mode == "dark" or (mode == "system" and DisplayServer.is_dark_mode())
    if dark == enabled: return false
    dark = enabled
    return true
