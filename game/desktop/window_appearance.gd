extends RefCounted

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const InterfaceSpec := preload("res://ui/interface_spec.gd")
const SECTION := "desktop.windows"
const SHADOW_QUALITIES := InterfaceSpec.SHADOW_QUALITIES


static func settings() -> Dictionary:
    var recipe := U.Interface.layout("window")
    var resolved := {
        "border_color": border_color(),
        "shadow_quality": Config.text(SECTION,"shadow_quality","medium",SHADOW_QUALITIES),
        "action_side": recipe.get("action_side", "trailing"),
        "title_alignment": recipe.get("title_alignment", "left"),
    }
    for key: String in InterfaceSpec.WINDOW_GEOMETRY:
        var rule: Array = InterfaceSpec.WINDOW_GEOMETRY[key]
        if rule[0] is int:
            resolved[key] = Config.integer(SECTION, key, rule[0], rule[1], rule[2])
        else:
            resolved[key] = Config.number(SECTION, key, rule[0], rule[1], rule[2])
    for key: String in InterfaceSpec.WINDOW_TOGGLES:
        resolved[key] = Config.flag(SECTION, key, key != "show_shadow")
    for key: String in recipe:
        if key not in ["action_side", "title_alignment"] and Config.local_value(SECTION, key) == null:
            var rule: Array = InterfaceSpec.WINDOW_GEOMETRY.get(key, [])
            resolved[key] = int(recipe[key]) if rule and rule[0] is int else recipe[key]
    return resolved


static func border_color() -> Color:
    var role := &"desktop.window_border" if Config.text(SECTION, "border_color", "accent") == "palette" else U.ACTIVE
    return U.color(U.config_color(SECTION, "border_color", role))


static func inactive_border(border: Color) -> Color:
    var frame := U.color(U.config_color(SECTION, "inactive_frame_color", &"desktop.window_inactive_frame"))
    return Color(border.lerp(frame, .5), border.a)
