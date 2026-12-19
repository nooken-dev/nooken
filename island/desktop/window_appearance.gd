extends RefCounted

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const SECTION := "desktop.windows"
const PROFILE := "window_appearance"
const SHADOW_QUALITIES := ["low", "medium", "high"]
const DEFAULTS := {
    "show_title_bar": true,
    "show_border": true,
    "border_width_px": 2.,
    "corner_radius_px": 0.,
    "show_shadow": true,
    "shadow_quality": "medium",
    "shadow_size_px": 14.,
    "shadow_opacity": .42,
}
const LIMITS := {
    "border_width_px": Vector2(1.,12.),
    "corner_radius_px": Vector2(0.,64.),
    "shadow_size_px": Vector2(0.,40.),
    "shadow_opacity": Vector2(0.,1.),
}

static func preferences(saved: Variant) -> Dictionary:
    var profile: Dictionary = saved.duplicate() if saved is Dictionary else {}
    for key in DEFAULTS:
        if not profile.has(key): continue
        var value: Variant = profile[key]
        if key in LIMITS:
            if (value is int or value is float) and is_finite(float(value)): continue
        elif typeof(value) == typeof(DEFAULTS[key]):
            if key == "shadow_quality" and value in SHADOW_QUALITIES: continue
            if value is bool: continue
        profile.erase(key)
    var values := {}
    for key in DEFAULTS:
        var choices := SHADOW_QUALITIES if key == "shadow_quality" else []
        values[key] = Config.preferred(profile,SECTION,key,DEFAULTS[key],choices)
        if key in LIMITS:
            var limit: Vector2 = LIMITS[key]
            values[key] = clampf(float(values[key]),limit.x,limit.y)
    var fallback := "#" + U.color(&"desktop.window_border").to_html()
    var configured := Config.text(SECTION,"border_color",fallback)
    if not Color.html_is_valid(configured): configured = fallback
    var saved_border: Variant = profile.get("border_color")
    var use_saved := saved_border is String and Color.html_is_valid(saved_border) and not managed("border_color")
    values.border_color = saved_border if use_saved else configured
    return values

static func managed(key: String) -> bool:
    if key == "border_color": return Config.flag("profile","override_saved_preferences",false)
    return Config.prefers_file(SECTION,key)
