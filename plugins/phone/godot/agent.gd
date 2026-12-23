extends RefCounted
## Phone contribution to the island's settings and media commands.
const Deck := preload("res://plugins/external/phone/deck.gd")


static func describe(settings: Dictionary, tuner) -> void:
    settings.radio = _state(tuner)
    settings.choices.merge({"stations": Deck.NAMES, "playlists": Deck.LISTS, "tracks": Deck.TRACKS})


static func _name(value) -> String:
    if not value is String or value.length() > 48: return ""
    return value.strip_edges().to_lower().replace("_"," ").replace("-"," ")

static func _state(tuner) -> Dictionary:
    var deck = tuner.deck
    return {"station":deck.channel, "track":deck.current, "paused":deck.paused,
        "position":deck.position, "duration":deck.duration, "ready":deck.ready(),
        "muted":deck.volume <= 0., "quiet_for_work":deck.desk, "quiet_for_media":deck.media,
        "play_at_work":tuner._allow(), "separate":tuner._separate(tuner.db.active)}

static func _radio_key(value, entries: Dictionary) -> String:
    var text := _name(value)
    for key in entries:
        var label = entries[key]
        if label is Array: label = label[0]
        if text == _name(key) or text == _name(label): return key
    return ""

static func change(args: Dictionary, tuner) -> Dictionary:
    if not args: return {"error":L10n.text("Supply playback settings, or read puffin_settings.")}
    var deck = tuner.deck
    var db = tuner.db
    var station := ""
    var track := ""
    var action := ""
    for key in args:
        match key:
            "station":
                station = _radio_key(args.station,Deck.NAMES)
                if not station: return {"error":L10n.text("Unknown station. See puffin_settings.")}
            "track":
                track = _radio_key(args.track,Deck.TRACKS)
                if not track: return {"error":L10n.text("Unknown song. See puffin_settings.")}
            "play_at_work","separate":
                if not args[key] is bool: return {"error":L10n.text("Expected a true or false preference.")}
            "action":
                if not args.action is String or args.action not in ["play","pause","next","previous"]:
                    return {"error":L10n.text("Choose play, pause, next or previous.")}
                action = args.action
            "position":
                var v = args.position
                if not (v is int or v is float) or not is_finite(v) or v < 0 or v > 86400:
                    return {"error":L10n.text("Choose a position in seconds.")}
            _: return {"error":L10n.text("Unknown radio setting.")}
    if station and track and track not in Deck.LISTS[station]:
        return {"error":L10n.text("Choose a song from this station or omit the station.")}
    if action in ["next","previous"] and (station or track or args.has("position")):
        return {"error":L10n.text("Use next or previous separately from station, track and seek.")}
    if args.has("position") and (station or track or args.has("separate") or not deck.ready() or args.position > deck.duration):
        return {"error":L10n.text("Seek within a loaded song, separately from station, track and corner changes.")}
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
    return _state(tuner)
