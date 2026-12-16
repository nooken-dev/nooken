extends RefCounted
## Local settings actions. Use the game's mixer, weather controller, wardrobe
## and station playback directly, without opening a sheet or changing focus.
const Options = preload("res://ui/options.gd")
const Wardrobe = preload("res://options/wardrobe.gd")
const Switches = preload("res://options/switches.gd")
const Deck = preload("res://audio/deck.gd")
const WEATHER := {"clear":"Clear", "sun":"Clear", "sunny":"Clear", "sunny day":"Clear",
    "rain":"Rain", "rainy":"Rain", "rainy day":"Rain", "raining":"Rain",
    "snow":"Snow", "snowing":"Snow", "snowy":"Snow", "snowy day":"Snow"}
const LIGHT := {"day":"Day", "daytime":"Day", "sunset":"Sunset", "dusk":"Sunset",
    "evening":"Sunset", "night":"Night", "nighttime":"Night", "local":"Local time",
    "local time":"Local time"}
const DISPLAY_FLAGS := ["focus","vsync","fullscreen","fps","wildlife"]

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
        "puffin_radio": return _set_radio(game, args)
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
    var quality := clampi(int(game.db.settings.get("quality",2)),0,Options.QUALITY.size()-1)
    var result := {"quality":Options.QUALITY[quality]}
    if game.modules.options.supports_themes():
        result.app_theme = Options.APP_THEMES[game.modules.options.theme_index()]
    for key in DISPLAY_FLAGS: result[key] = game.modules.options._flag(key)
    result.distance_blur_active = (quality >= 2 and result.focus and not game.stage.editing
        and not game.stage.light.compatibility and not game.stage.light.room)
    return result

static func _sound(game) -> Dictionary:
    var settings: Dictionary = game.db.settings
    var result := {"directional":settings.get("directional",true)}
    for key in Options.VOLUMES:
        result[key] = roundi(float(settings.get(key,Options.VOLUMES[key]))*100.)
    var index := Switches.IDS.find(game.sound.switches.get(game.db.active,""))
    result.switch = Switches.TITLES[maxi(0,index)]
    return result

const Watch = preload("res://people/wristwatch.gd")


static func _outfit(game) -> Dictionary:
    var result := {"visor":game.stage.player.visor_equipped,
        "watch":game.modules.watch.worn, "watch_band":Watch.STRAPS[game.modules.watch.band]}
    for key in Wardrobe.NAMES:
        var options: Array = Wardrobe.NAMES[key]
        result[key] = options[posmod(int(game.db.settings.get(key,0)),options.size())]
    return result

static func _radio(game) -> Dictionary:
    var tuner = game.modules.tuner
    var deck = game.sound.deck
    return {"station":deck.channel, "track":deck.current, "paused":deck.paused,
        "position":deck.position, "duration":deck.duration, "ready":deck.ready(),
        "muted":deck.volume <= 0., "quiet_for_work":deck.desk, "quiet_for_media":deck.media,
        "play_at_work":tuner._allow(), "separate":tuner._separate(game.db.active)}

static func _settings(game) -> Dictionary:
    var result := _sky(game)
    result.graphics = _graphics(game)
    result.sound = _sound(game)
    result.outfit = _outfit(game)
    result.radio = _radio(game)
    result.choices = {"weather":Options.WEATHER, "lighting":Options.LIGHTS, "quality":Options.QUALITY,
        "switch":Switches.TITLES, "outfit":Wardrobe.NAMES, "watch_band":Watch.STRAPS, "stations":Deck.NAMES,
        "playlists":Deck.LISTS, "tracks":Deck.TRACKS}
    if game.modules.options.supports_themes(): result.choices.app_theme = Options.APP_THEMES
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
    var changes := {}
    for key in args:
        if key != "lighting" and (not weather or key != "weather"):
            return {"error":"Unknown environment option."}
        var name_ := _name(args[key])
        if key == "weather":
            if not WEATHER.has(name_): return {"error":"Choose Clear, Rain or Snow."}
            changes.weather = WEATHER[name_]
            if name_.ends_with(" day") and not args.has("lighting"): changes.lighting = "Day"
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
            quality = _choice(args.quality,Options.QUALITY)
            if quality < 0: return {"error":"Choose Light, Balanced, High or Ultra."}
        elif key == "app_theme":
            theme = _choice(args.app_theme,Options.APP_THEMES)
            if theme < 0: return {"error":"Choose Dark, Light or Default."}
        elif key not in DISPLAY_FLAGS or not args[key] is bool:
            return {"error":"Use a supported graphics switch and a boolean value."}
    # Each toggle has platform-specific side effects (VSync, F11, FPS label).
    var options = game.modules.options
    if theme >= 0 and not options.set_theme_index(theme):
        return {"error":"This desktop could not update the Linux app theme."}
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
    game.modules.editor.refresh_typing()
    return _save(game,_sound(game))

static func _set_outfit(game, args: Dictionary) -> Dictionary:
    if not args: return {"error":"Supply clothing, appearance, watch or visor settings."}
    if game.mode == "style" or game.trail.any(func(page): return page[0] == "style"):
        return {"error":"Finish the current outfit draft first."}
    var changes := {}
    for key in args:
        if key == "visor" and args.visor is bool:
            var desk = game.monitors
            if not args.visor and game.stage.player.visor_equipped and (desk.spatial.busy() or
                    desk.mode in [desk.Mode.EDIT,desk.Mode.PICK] or (desk.mode == desk.Mode.USE and not desk.close_up)):
                return {"error":"Leave the spatial screen before removing the headset."}
        elif key == "watch" and args.watch is bool: continue
        elif key == "watch_band":
            var strap := _choice(args.watch_band,Watch.STRAPS)
            if strap < 0: return {"error":"Unknown watch band. Read puffin_settings for the available names."}
            changes.watch_band = strap
        elif Wardrobe.NAMES.has(key):
            var index := _choice(args[key],Wardrobe.NAMES[key])
            if index < 0: return {"error":"Unknown appearance. Read puffin_settings for the available names."}
            changes[key] = index
        else: return {"error":"Unknown or invalid outfit setting."}
    game.db.settings.merge(changes,true)
    if changes.has("outfit"): game.stage.player.set_style(changes.outfit)
    if changes: game.stage.features()
    if args.has("visor"): game.set_visor(args.visor,false)
    if args.has("watch") or changes.has("watch_band"):
        var watch = game.modules.watch
        watch.equip(args.get("watch",watch.worn),changes.get("watch_band",-1),false)
    return _save(game,_outfit(game))

static func _radio_key(value, entries: Dictionary) -> String:
    var text := _name(value)
    for key in entries:
        var label = entries[key]
        if label is Array: label = label[0]
        if text == _name(key) or text == _name(label): return key
    return ""

static func _set_radio(game, args: Dictionary) -> Dictionary:
    if not args: return {"error":"Supply playback settings, or read puffin_settings."}
    var tuner = game.modules.tuner
    var deck = game.sound.deck
    var db = game.db
    var station := ""
    var track := ""
    var action := ""
    for key in args:
        match key:
            "station":
                station = _radio_key(args.station,Deck.NAMES)
                if not station: return {"error":"Unknown station. See puffin_settings."}
            "track":
                track = _radio_key(args.track,Deck.TRACKS)
                if not track: return {"error":"Unknown song. See puffin_settings."}
            "play_at_work","separate":
                if not args[key] is bool: return {"error":"Expected a true or false preference."}
            "action":
                if not args.action is String or args.action not in ["play","pause","next","previous"]:
                    return {"error":"Choose play, pause, next or previous."}
                action = args.action
            "position":
                var v = args.position
                if not (v is int or v is float) or not is_finite(v) or v < 0 or v > 86400:
                    return {"error":"Choose a position in seconds."}
            _: return {"error":"Unknown radio setting."}
    if station and track and track not in Deck.LISTS[station]:
        return {"error":"Choose a song from this station or omit the station."}
    if action in ["next","previous"] and (station or track or args.has("position")):
        return {"error":"Use next or previous separately from station, track and seek."}
    if args.has("position") and (station or track or args.has("separate") or not deck.ready() or args.position > deck.duration):
        return {"error":"Seek within a loaded song, separately from station, track and corner changes."}
    # Match the tuner page's shared/corner transition without constructing its UI.
    if args.has("separate") and args.separate != tuner._separate(db.active):
        if args.separate:
            tuner.remember()
            db.settings.radio_corners[db.active] = {}
        else:
            db.settings.radio_corners.erase(db.active)
            tuner._listen(db.active)
    if args.has("play_at_work"):
        var desks: Dictionary = db.settings.get("radio_desks",{})
        if args.play_at_work: desks[db.active] = true
        else: desks.erase(db.active)
        db.settings.radio_desks = desks
        tuner._focus_changed()
    if track and not station and track not in Deck.LISTS[deck.channel]: station = "island"
    if action in ["play","next","previous"] or ((station or track) and action != "pause"):
        tuner._unmute()
    if station and station != deck.channel: deck.change(station)
    if track: deck.start(track)
    if action == "pause": deck.paused = true
    if action in ["next","previous"]: deck.step(1 if action == "next" else -1)
    if args.has("position"): deck.seek(args.position)
    tuner.remember()
    return _save(game,_radio(game))
