extends RefCounted
## Local settings actions. Use the game's mixer, weather controller, wardrobe
## and station playback directly, without opening a sheet or changing focus.
const Options = preload("res://ui/options.gd")
const Wardrobe = preload("res://ui/settings/wardrobe.gd")
const Switches = preload("res://ui/settings/switches.gd")
const WEATHER := {"clear":"Clear", "sun":"Clear", "sunny":"Clear", "sunny day":"Clear",
    "rain":"Rain", "rainy":"Rain", "rainy day":"Rain", "raining":"Rain",
    "snow":"Snow", "snowing":"Snow", "snowy":"Snow", "snowy day":"Snow"}
const LIGHT := {"day":"Day", "daytime":"Day", "sunset":"Sunset", "dusk":"Sunset",
    "evening":"Sunset", "night":"Night", "nighttime":"Night", "local":"Local time",
    "local time":"Local time"}
const DISPLAY_FLAGS := ["focus","cinematic","vsync","fullscreen","fps","wildlife"]

static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    match tool:
        "puffin_settings":
            if not args.is_empty(): return {"error":"Settings takes no arguments."}
            return _settings(game)
        "puffin_set_weather", "puffin_set_lighting":
            return _set_sky(game, args, tool == "puffin_set_weather")
        "puffin_set_graphics": return _set_graphics(game, args)
        "puffin_set_sound": return _set_sound(game, args)
        "puffin_set_outfit": return _set_outfit(game, args)
        "puffin_radio":
            var replies: Array = game.plugins.call_hook(&"agent_radio", [args])
            if replies.is_empty(): return {"error": "Cove Radio is unavailable. Enable the Phone plugin in Settings."}
            return replies[0] if replies[0].has("error") else _save(game, replies[0])
    return {}

static func _name(value) -> String:
    if not value is String or value.length() > 48: return ""
    return value.strip_edges().to_lower().replace("_"," ").replace("-"," ")

static func _choice(value, options: Array) -> int:
    var key := _name(value)
    for i in options.size():
        if _name(options[i]) == key: return i
    return -1

static func _sky(game) -> Dictionary:
    return {"weather":game.stage.weather.mode, "lighting":game.wall_clock_mode,
        "outdoors":game.db.outdoors(game.db.area)}

static func _graphics(game) -> Dictionary:
    var quality: int = game.db.graphics_quality()
    var result := {"quality":Options.QUALITY[quality],
        "app_theme":Options.APP_THEMES[game.modules.options.theme_index()]}
    for key in DISPLAY_FLAGS: result[key] = game.modules.options._flag(key)
    result.cinematic_active = game.stage.light.cinematic
    result.distance_blur_active = game.stage.light.lens.dof_blur_far_enabled
    return result

static func _sound(game) -> Dictionary:
    var result := {"directional":game.sound.placement.enabled}
    for key in Options.VOLUMES:
        if key == "music" and not game.pages.has("tuner"): continue
        result[key] = game.modules.options._level_percent(key)
    var index := Switches.IDS.find(game.sound.switches.get(game.db.active,""))
    result.switch = Switches.TITLES[maxi(0,index)]
    return result

static func _outfit(game) -> Dictionary:
    var result := {}
    for key in Wardrobe.NAMES:
        var options: Array = Wardrobe.NAMES[key]
        result[key] = options[game.stage.player.get("style" if key == "outfit" else key)]
    game.plugins.call_hook(&"outfit_values",[result])
    return result

static func _settings(game) -> Dictionary:
    var result := _sky(game)
    result.graphics = _graphics(game)
    result.sound = _sound(game)
    result.outfit = _outfit(game)
    result.choices = {"weather":Options.WEATHER, "lighting":Options.LIGHTS, "quality":Options.QUALITY,
        "switch":Switches.TITLES, "outfit":Wardrobe.NAMES, "app_theme":Options.APP_THEMES}
    game.plugins.call_hook(&"agent_settings", [result])
    game.plugins.call_hook(&"outfit_choices",[result.choices])
    return result

static func _save(game, result: Dictionary) -> Dictionary:
    # The in-memory settings map has other owners. Never replace it or return
    # it to the agent. Keep an already-open settings sheet in sync.
    if game.mode in ["settings","sound_detail","tuner"]: game.redraw()
    if not game.db.persist("settings",game.db.settings):
        return {"error":"Applied this session, but the island could not save the settings."}
    return result

static func _set_sky(game, args: Dictionary, weather: bool) -> Dictionary:
    if not args.has("weather" if weather else "lighting"):
        return {"error":"Supply weather or lighting."}
    var managed: bool = not game.configured_lighting().is_empty()
    if managed and args.has("lighting"):
        return {"error":"Island lighting is controlled by game/game.toml."}
    var changes := {}
    for key in args:
        if key != "lighting" and (not weather or key != "weather"):
            return {"error":"Unknown environment option."}
        var name_ := _name(args[key])
        if key == "weather":
            if not WEATHER.has(name_): return {"error":"Choose Clear, Rain or Snow."}
            changes.weather = WEATHER[name_]
            if name_.ends_with(" day") and not managed and not args.has("lighting"): changes.lighting = "Day"
        else:
            if not LIGHT.has(name_): return {"error":"Choose Day, Sunset, Night or Local time."}
            changes.lighting = LIGHT[name_]
    game.db.settings.merge(changes,true)
    # This also relights the existing scene and notifies ecology and Cove Radio.
    game.apply_settings()
    return _save(game,_sky(game))

static func _set_graphics(game, args: Dictionary) -> Dictionary:
    if not args: return {"error":"Supply one or more graphics settings."}
    var theme := -1
    var quality := -1
    for key in args:
        if key == "quality":
            quality = 0 if _name(args.quality) == "low" else _choice(args.quality,Options.QUALITY)
            if quality < 0: return {"error":"Choose Low, Balanced, High or Ultra."}
        elif key == "app_theme":
            theme = 2 if _name(args.app_theme) == "system" else _choice(args.app_theme,Options.APP_THEMES)
            if theme < 0: return {"error":"Choose Dark, Light or System."}
        elif key not in DISPLAY_FLAGS or not args[key] is bool:
            return {"error":"Use a supported graphics switch and a boolean value."}
    # Each toggle has platform-specific side effects (VSync, F11, FPS label).
    var options = game.modules.options
    if theme >= 0 and not options.set_theme_index(theme):
        return {"error":"Appearance is managed by the game configuration."}
    if quality >= 0: game.db.settings.quality = quality
    for key in DISPLAY_FLAGS:
        if args.has(key) and args[key] != options._flag(key): options._toggle(key)
    game.apply_settings()
    return _save(game,_graphics(game))

static func _set_sound(game, args: Dictionary) -> Dictionary:
    if not args: return {"error":"Supply one or more sound settings."}
    var changes := {}
    for key in args:
        var value = args[key]
        if key == "music" and not game.pages.has("tuner"):
            return {"error": "Cove Radio is unavailable. Enable the Phone plugin in Settings."}
        if Options.VOLUMES.has(key):
            if not (value is int or value is float) or not is_finite(value) or value < 0 or value > 100 or int(value) != value:
                return {"error":"Use whole percentages from 0 to 100."}
            changes[key] = value*.01
        elif key == "directional" and value is bool:
            changes.directional = value
        elif key == "switch":
            var index := _choice(value,Switches.TITLES)
            if index < 0: return {"error":"Choose Off, Felt, Maple, Porcelain or Ink."}
            var switches: Dictionary = game.sound.switches.duplicate()
            if index: switches[game.db.active] = Switches.IDS[index]
            else: switches.erase(game.db.active)
            changes.typing_switches = switches
        else: return {"error":"Unknown or invalid audio setting."}
    game.db.settings.merge(changes,true)
    game.apply_settings()
    return _save(game,_sound(game))

static func _set_outfit(game, args: Dictionary) -> Dictionary:
    if not args: return {"error":"Supply clothing, appearance or accessory settings."}
    if game.mode == "style" or game.trail.any(func(page): return page[0] == "style"):
        return {"error":"Finish the current outfit draft first."}
    var changes := {}
    var accessory_changes := {}
    for key in args:
        if Wardrobe.NAMES.has(key):
            var index := _choice(args[key],Wardrobe.NAMES[key])
            if index < 0: return {"error":"Unknown appearance. Read puffin_settings for the available names."}
            changes[key] = index
        else:
            var accepted := false
            for response in game.plugins.call_hook(&"outfit_validate",[key,args[key]]):
                if not response is Dictionary: continue
                if response.has("error"): return response
                if response.has("value"):
                    accessory_changes[key] = response.value
                    accepted = true
                    break
            if not accepted: return {"error":"Unknown or invalid outfit setting."}
    game.db.settings.merge(changes,true)
    if changes: game.stage.features(changes.has("outfit"))
    if accessory_changes: game.plugins.call_hook(&"outfit_apply",[accessory_changes])
    return _save(game,_outfit(game))
