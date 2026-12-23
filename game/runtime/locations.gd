extends RefCounted
## The dock and Travel share the same destinations. The island owns its
## regions and houses. Each active extension supplies its own interior areas.
signal changed

const ISLAND := {"id":"island", "name":"Island", "icon":"island", "badge":"dock_island"}
var _app
var _places := {"island":ISLAND}
var _saved: Array


func setup(app) -> void:
    _app = app
    _saved = app.db.settings.get("where", [])
    app.stage.area_changed.connect(_arrived)


func options() -> Array:
    return _places.values().map(_display_entry)


func current() -> String:
    return _app.db.location_of(_app.db.area)


func current_entry() -> Dictionary:
    return _display_entry(_places.get(current(), ISLAND))


func _display_entry(entry: Dictionary) -> Dictionary:
    return entry.merged({"name": L10n.text(entry.name)}, true)


func register(provider: Node, entry: Dictionary, areas: Dictionary) -> void:
    _places[entry.id] = entry.merged({"provider":provider})
    for area: String in areas:
        _app.db.location_areas[area] = areas[area].merged({"provider":provider, "location":entry.id})
    changed.emit()


func remove(id: String) -> void:
    if current() == id and not _app.busy:
        # Disabling a location in Settings keeps the plugin list open.
        # At shutdown the game has already saved the player's actual floor.
        _return_to_island()
    var areas: Dictionary = _app.db.location_areas
    for area: String in areas.keys():
        if areas[area].location == id: areas.erase(area)
    _places.erase(id)
    changed.emit()


func restore() -> void:
    var db = _app.db
    if not _valid(_saved) or not db.location_areas.has(db.region_of(_saved[0])): return
    var id: String = db.location_of(_saved[0])
    var problem: String = _places[id].provider.prepare()
    if problem:
        db.warning = problem
        return
    var hand: String = db.settings.get("hand", "")
    if db.objects.get(hand, {}).get("holder", "") == "bag": db.hand = hand
    _app.stage.arrive(_saved[0], Vector2(_saved[1], _saved[2]), _saved[3], false)


func _valid(saved: Array) -> bool:
    return saved.size() == 4 and saved[0] is String and _app.db.area_available(saved[0]) \
        and saved.slice(1).all(func(n): return (n is float or n is int) and is_finite(n))


func _saved_return(id: String) -> Array:
    var saved: Array = _app.db.settings.get("location_returns", {}).get(id, [])
    return saved if _valid(saved) and _app.db.location_of(saved[0]) == id else []


func _return_to_island() -> void:
    var saved := _saved_return("island")
    if saved:
        _app.stage.arrive(saved[0], Vector2(saved[1], saved[2]), saved[3])
    else:
        _app.stage.home()


func choose(id: String, floor_id := "") -> void:
    if _app.busy or not _places.has(id): return
    var entry: Dictionary = _places[id]
    if floor_id and _app.db.location_areas.get(floor_id, {}).get("location") != id: return
    if current() != id and entry.has("provider"):
        var problem: String = entry.provider.prepare()
        if problem:
            _app.toast(problem, "help")
            return
    # Location arrival refreshes reservations. Keep the existing pocket
    # buttons and textures when dismissing the menu before travel.
    if _app.mode: _app.close_all(false)
    _app.monitors.leave()
    if id == current() and not floor_id: return
    _app.stage.dismount()
    _app.carry.cancel()
    _app.stage.footpath.cancel()
    _app.busy = true
    var saved := _saved_return(id)
    var target: String = floor_id if floor_id else (saved[0] if saved else entry.get("area", "bay"))
    _app.stage.prepare_arrival(target)
    await transition(id, _arrive.bind(entry, floor_id))
    _app.stage.cancel_arrival()
    _app.busy = false
    _app.toast(_app.db.title(_app.db.area), entry.icon)


func flight_provider(id: String):
    var origin := current()
    if id == origin: return null
    for endpoint in [id, origin]:
        var provider = _places.get(endpoint, {}).get("provider")
        if not provider or not provider.has_method("travel"): continue
        if not provider.has_method("can_travel") or provider.can_travel(origin, id): return provider
    return null


# The host owns the save and arrival. A location can animate both sides of
# the change and call the supplied landing at its handoff.
func transition(id: String, land: Callable) -> void:
    var provider = flight_provider(id)
    if provider and not GameConfig.preferred(_app.db.settings, "preferences.display", "reduced_motion", false):
        # Keep the HUD laid out and its textures resident during flight.
        # Rebuilding every pocket on the landing frame interrupts the reveal.
        var hud: Control = _app.ui.play
        hud.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
        hud.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
        var notices: Control = _app.ui.notices
        var opacity := notices.modulate.a
        var keep_hud: bool = provider.get_meta(&"keep_travel_hud", false)
        if not keep_hud:
            hud.modulate.a = 0.
            notices.modulate.a = 0.
        await provider.travel(land, id)
        if not keep_hud:
            notices.modulate.a = opacity
            hud.create_tween().tween_property(hud,"modulate:a",1.,.16)
        hud.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
        hud.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
        if _app.feeds.nested: _app.monitors.workspace.refresh_dock()
        return
    var fade: Control = _app.ui.fade
    await fade.create_tween().tween_property(fade, "modulate:a", 1., .23).finished
    land.call()
    await fade.create_tween().tween_property(fade, "modulate:a", 0., .26).finished


func _arrive(entry: Dictionary, floor_id: String) -> void:
    var id: String = entry.id
    if floor_id:
        _app.stage.arrive(floor_id, entry.spawn, PI)
    elif id == "island":
        _return_to_island()
    else:
        var saved := _saved_return(id)
        if saved:
            _app.stage.arrive(saved[0], Vector2(saved[1], saved[2]), saved[3])
        else:
            _app.stage.arrive(entry.area, entry.spawn, PI)


func _arrived(previous: String, _area: String) -> void:
    if current() == _app.db.location_of(previous): return
    _app.focus_id = ""
    _app.mouse_id = ""
    _app.ui.refresh_location_pockets()
    changed.emit()
