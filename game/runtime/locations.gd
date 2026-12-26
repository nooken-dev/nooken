extends RefCounted
## A type supplies its floors and travel behavior. Each saved destination owns
## a separate set of areas, while pockets and app sessions stay with the player.
signal changed

const ISLAND := {"id":"island", "name":"Island", "icon":"island", "badge":"dock_island"}
var _app
var _places := {"island":ISLAND}
var _templates := {}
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

func current_instance() -> String:
    return _app.db.location_instance_of(_app.db.area)

func destination(id: String) -> Dictionary:
    if _app.db.outdoors(id):
        return ISLAND.merged({"kind":"island", "id":id, "name":_app.db.title(id), "area":id}, true)
    var saved: Dictionary = _app.db.location_instances.get(id, {})
    var kind: String = saved.get("kind", id)
    if not _places.has(kind): return {}
    var entry := _display_entry(_places[kind])
    if id == "island":
        entry.area = "bay"
    elif saved:
        entry.name = saved.name
        entry.area = instance_area(id, entry.area)
        if not _app.db.location_areas.has(entry.area): return {}
    elif not entry.get("default_instance", true):
        return {}
    return entry.merged({"kind":kind, "id":id}, true)

func destinations() -> Array[Dictionary]:
    var ids: Array = ["bay"] + _app.db.islands.keys()
    ids.append_array(_places.keys().filter(func(kind): return kind != "island"))
    ids.append_array(_app.db.location_instances.keys())
    var result: Array[Dictionary] = []
    for id: String in ids:
        var entry := destination(id)
        if entry: result.append(entry)
    return result

func type_name(kind: String) -> String:
    return L10n.text(_places[kind].get("instance_name", _places[kind].name))

func default_name(kind: String) -> String:
    var label := type_name(kind)
    var number := 1
    var candidate := label
    while _name_used(kind, candidate, ""):
        number += 1
        candidate = "%s %d" % [label, number]
    return candidate

func _name_used(kind: String, label: String, except: String) -> bool:
    return destinations().any(func(entry):
        return entry.kind == kind and entry.id != except and entry.name.nocasecmp_to(label) == 0)

func ensure_instance(kind: String, label: String, id: String) -> Dictionary:
    var existing: Dictionary = _app.db.location_instances.get(id, {})
    if existing:
        return {"id": id} if existing.kind == kind else {"error": L10n.text("This location is unavailable.")}
    return save_instance(kind, label, "", id)


func save_instance(kind: String, label: String, id := "", new_id := "") -> Dictionary:
    if _app.busy or not _templates.has(kind):
        return {"error":L10n.text("This location type is unavailable.")}
    label = label.strip_edges()
    if label.is_empty() or label.length() > 52 or label != label.strip_escapes():
        return {"error":L10n.text("Enter a location name of 1 to 52 characters.")}
    if _name_used(kind, label, id):
        return {"error":L10n.text("That name is already used for this location type.")}
    var record: Dictionary
    var patch := {}
    var creating := id.is_empty()
    if creating:
        id = new_id if new_id else _app.db.native.uid()
        var areas := {}
        var definitions := {}
        for template: String in _templates[kind]:
            var source: Dictionary = _templates[kind][template]
            var size: Vector2 = source.size
            var definition := {"size":[size.x, size.y]}
            if source.has("build"): definition.build = source.build
            definitions[template] = definition
            areas[template] = template + "~" + id
        record = {"kind":kind, "areas":definitions, "name":label}
        var provider = _places[kind].provider
        if provider.has_method("starter_layout"):
            patch = provider.starter_layout(areas)
            for item: Dictionary in patch.get("put", []):
                if _app.db.objects.has(item.id):
                    return {"error":L10n.text("A starter item already uses this ID.")}
    else:
        record = _app.db.location_instances.get(id, {}).duplicate()
        if record.get("kind") != kind:
            return {"error":L10n.text("This location is unavailable.")}
        record.name = label
    patch.locations = {id:record}
    var problem: String = _app.db.change(patch)
    if problem: return {"error":problem}
    if creating: _register_areas(kind, id, record.areas.keys())
    changed.emit()
    return {"id":id}

func instance_area(id: String, template: String) -> String:
    if _app.db.location_instances.has(id): return template + "~" + id
    return template


func _display_entry(entry: Dictionary) -> Dictionary:
    return entry.merged({"name": L10n.text(entry.name)}, true)


func register(provider: Node, entry: Dictionary, areas: Dictionary) -> void:
    _places[entry.id] = entry.merged({"provider":provider})
    _templates[entry.id] = areas
    if entry.get("default_instance", true): _register_areas(entry.id, entry.id, areas.keys())
    for id: String in _app.db.location_instances:
        var record: Dictionary = _app.db.location_instances[id]
        if record.kind == entry.id: _register_areas(entry.id, id, record.areas.keys())
    changed.emit()

func _register_areas(kind: String, id: String, templates: Array) -> void:
    for template: String in templates:
        var area: Dictionary = _templates[kind].get(template, {})
        if area.is_empty(): continue
        var key := instance_area(id, template)
        _app.db.location_areas[key] = area.merged({"provider":_places[kind].provider,
            "location":kind, "instance":id, "template":template})

## `keep_player` is for a place handed straight to a replacement under the same ID.
func remove(id: String, keep_player := false) -> void:
    if current() == id and not _app.busy and not keep_player:
        # Disabling a location in Settings keeps the plugin list open.
        # At shutdown the game has already saved the player's actual floor.
        _return_to_island()
    var areas: Dictionary = _app.db.location_areas
    for area: String in areas.keys():
        if areas[area].location == id: areas.erase(area)
    _templates.erase(id)
    _places.erase(id)
    changed.emit()


func restore() -> void:
    var db = _app.db
    if not _valid(_saved) or not db.location_areas.has(db.region_of(_saved[0])): return
    var entry := destination(db.location_instance_of(_saved[0]))
    var problem := _prepare_default(entry)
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
    var db = _app.db
    var returns: Dictionary = db.settings.get("location_returns", {})
    var saved: Array = returns.get(id, returns.get("island", []) if db.outdoors(id) else [])
    if not _valid(saved): return []
    var actual: String = db.location_of(saved[0]) if id == "island" else db.location_instance_of(saved[0])
    return saved if actual == id else []


func _return_to_island() -> void:
    var saved := _saved_return("island")
    if saved:
        _app.stage.arrive(saved[0], Vector2(saved[1], saved[2]), saved[3])
    else:
        _app.stage.home()


func choose(id: String, floor_id := "") -> void:
    var target := current_instance() if id == current() else id
    await choose_instance(target, floor_id)

func _prepare_default(entry: Dictionary) -> String:
    var provider = entry.get("provider")
    if provider and entry.id == entry.kind and provider.has_method("prepare"):
        return provider.prepare()
    return ""

func choose_instance(id: String, floor_id := "") -> void:
    if _app.busy: return
    var entry := destination(id)
    if entry.is_empty(): return
    var db = _app.db
    if floor_id and db.location_areas.get(floor_id, {}).get("instance") != id: return
    if current_instance() != id:
        var problem := _prepare_default(entry)
        if problem:
            _app.toast(problem, "help")
            return
    var saved := _saved_return(id)
    var target: String = floor_id if floor_id else (saved[0] if saved else entry.area)
    if entry.kind == "island" and current() == "island" and id != "island" and id != current_instance():
        var point := Vector2(saved[1], saved[2]) if saved else Vector2(.16, 4.95)
        var yaw: float = saved[3] if saved else PI
        await _app.modules.travel.visit_destination({"area":target, "spot":point, "yaw":yaw})
        return
    # Location arrival refreshes reservations. Keep the existing pocket
    # buttons and textures when dismissing the menu before travel.
    if _app.mode: _app.close_all(false)
    _app.monitors.leave()
    if id == current_instance() and not floor_id: return
    _app.stage.dismount()
    _app.carry.cancel()
    _app.stage.footpath.cancel()
    _app.busy = true
    _app.stage.prepare_arrival(target)
    await transition(entry.kind, _arrive.bind(entry, target, saved, floor_id.is_empty()), target)
    _app.stage.cancel_arrival()
    _app.busy = false
    _app.toast(_app.db.title(_app.db.area) if floor_id else entry.name, entry.icon)


func flight_provider(id: String):
    var origin := current()
    if id == origin: return null
    for endpoint in [id, origin]:
        var provider = _places.get(endpoint, {}).get("provider")
        if not provider or not (provider.has_method("travel") or provider.has_method("travel_to_area")): continue
        if not provider.has_method("can_travel") or provider.can_travel(origin, id): return provider
    return null


# The host owns the save and arrival. A location can animate both sides of
# the change and call the supplied landing at its handoff.
func transition(id: String, land: Callable, target := "") -> void:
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
        if provider.has_method("travel_to_area"):
            await provider.travel_to_area(land, id, target)
        else:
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


func _arrive(entry: Dictionary, target: String, saved: Array, reuse_saved: bool) -> void:
    if reuse_saved and saved:
        _app.stage.arrive(target, Vector2(saved[1], saved[2]), saved[3])
    else:
        var spawn: Vector2 = _app.db.location_areas.get(target, {}).get("spawn", entry.get("spawn", Vector2(.16, 4.95)))
        _app.stage.arrive(target, spawn, PI)


func _arrived(previous: String, _area: String) -> void:
    if current_instance() == _app.db.location_instance_of(previous): return
    _app.focus_id = ""
    _app.mouse_id = ""
    _app.ui.refresh_location_pockets()
    changed.emit()
