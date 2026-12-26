extends Node
## Draws package contributions and keeps their session-only placements and wearables.

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Actor := preload("res://world/people/actor.gd")
const Place := preload("res://plugins/host/place.gd")
const Cast := preload("res://plugins/host/cast.gd")
const KITT := "player"
const GROUPS := {"commands": ["Command", "play"], "models": ["Model", "group"],
    "characters": ["Character", "person"], "playable_characters": ["Playable character", "person"],
    "wearables": ["Wearable", "shirt"]}
const ACTIONS := {"commands": ["Run"], "models": ["Place nearby", "Remove"],
    "characters": ["Place nearby", "Remove"], "playable_characters": ["Preview"],
    "wearables": ["Wear", "Take off"]}
const PLAY_ACTIONS := ["Play as", "Stop playing"]
const MAX_PLACED := 12
const MAX_ICONS := 96
const MAX_MODEL_HEIGHT := 2.4
const MAX_MODEL_RADIUS := .66

var _app
var _manager
var _world := Node3D.new()
var _placed: Dictionary[String, Dictionary] = {}
var _equipped: Dictionary[String, String] = {}
var _icons: Dictionary[String, Texture2D] = {}
var _places: Dictionary[String, Node] = {}
# The plugin that owns each place. A place that replaces an older plugin's keeps that key.
var _place_owners: Dictionary[String, String] = {}
# Place keys a replacing plugin is taking over: the player stays where they are.
var _handing_over: Array = []
# Character kinds the replacing plugin carries under the same ID: the player keeps playing.
var _handing_kinds: Array = []
var _place_root := Node.new()
var cast := Cast.new()


func setup(controller, manager) -> void:
    _app = controller
    _manager = manager
    _world.name = "AddonPlacements"
    _app.stage.add_child(_world)
    _place_root.name = "AddonPlaces"
    _app.stage.add_child(_place_root)
    _app.db.changed.connect(_ground_changed)
    cast.setup(_app)
    _refresh_cast.call_deferred()


## Make a package's playable characters available to the walking player.
func register_characters(plugin_id: String, manifest: Dictionary) -> void:
    for item: Dictionary in manifest.characters:
        if item.get("playable", false):
            Actor.register_kind(_key(plugin_id, item.id), _build_character.bind(plugin_id, item.asset), item.get("scale", 1.))
    restore_character.call_deferred()


## Add a package's places to Travel and the dock.
func register_places(plugin_id: String, manifest: Dictionary) -> void:
    for item: Dictionary in manifest.get("places", []):
        var key := place_key(plugin_id, item)
        if _places.has(key): continue
        var place := Place.new()
        place.name = "Place_" + key.validate_node_name()
        _place_root.add_child(place)
        var drive_map: Callable = _manager.asset_bytes.bind(plugin_id, item.drive_map) if item.has("drive_map") else Callable()
        var panorama: Callable = _manager.asset_bytes.bind(plugin_id, item.panorama.image) if item.has("panorama") else Callable()
        var walk_map: Callable = _manager.asset_bytes.bind(plugin_id, item.walk_map) if item.has("walk_map") else Callable()
        var problem := place.setup(_app, key, item, _manager.asset_bytes.bind(plugin_id, item.asset), drive_map, panorama, walk_map)
        if not problem.is_empty():
            place.free()
            _app.toast(problem, "help")
            continue
        _places[key] = place
        _place_owners[key] = plugin_id


## A replacing plugin takes over these place keys. The player inside one stays put
## while the old place goes, then `finish_handover` rebuilds it from the new package.
func begin_handover(plugin_id: String, manifest: Dictionary) -> void:
    _handing_over = manifest.get("places", []).filter(func(item: Dictionary): return item.has("key")).map(
        func(item: Dictionary): return place_key(plugin_id, item))
    _handing_kinds = []
    for old: String in manifest.get("replaces", []):
        for item: Dictionary in manifest.get("characters", []): _handing_kinds.append(_key(old, item.id))


func finish_handover() -> void:
    var keys := _handing_over
    _handing_over = []
    _handing_kinds = []
    var db = _app.db
    if db.location_of(db.area) not in keys or not db.location_areas.has(db.area): return
    var problem: String = db.location_areas[db.area].provider.prepare()
    if problem:
        _app.locations.remove(db.location_of(db.area))
        return
    _app.stage.arrive(db.area, Vector2(db.player.x, db.player.y), db.heading, false)


## A place's key: the plugin and place IDs, or the key of the place it replaces.
static func place_key(plugin_id: String, item: Dictionary) -> String:
    return item.get("key", plugin_id + ":" + item.id)


## Builder collections the package carries, tied to its own places.
func register_collections(plugin_id: String, manifest: Dictionary) -> String:
    var shared = _app.db.shared_objects
    var changed: Array[String] = []
    var problem := ""
    for collection: Dictionary in manifest.get("collections", []):
        var place := ""
        for item: Dictionary in manifest.places:
            if item.id == collection.place: place = place_key(plugin_id, item)
        var result: Dictionary = shared.add_plugin_collection(plugin_id, collection, place, func(path: String) -> PackedByteArray: return _manager.asset_bytes(plugin_id, path))
        if result.has("error"):
            problem = "%s · %s" % [collection.name, result.error]
            break
        changed.append_array(result.changed)
    if problem: changed.append_array(shared.remove_plugin_collections(plugin_id))
    _app.shared_objects_changed(changed)
    return problem


func forget(plugin_id: String) -> void:
    var prefix := plugin_id + ":"
    for kind: String in Actor.plugin_kinds():
        if kind.begins_with(prefix): Actor.unregister_kind(kind)
    if _app and _app.stage.player.kind.begins_with(prefix) and _app.stage.player.kind not in _handing_kinds:
        # Leave the character where it stands; it comes back with its plugin.
        cast.leave(base_of(_app.stage.player.kind), _app.stage.player.kind)
        _app.stage.apply_character()
        _app.db.remember()
    _refresh_cast()
    for key: String in _placed.keys():
        if key.begins_with(prefix): _remove_model(key)
    for key: String in _equipped.keys():
        if key.begins_with(prefix): _remove_wearable(key)
    for key: String in _icons.keys():
        if key.begins_with(prefix): _icons.erase(key)
    for key: String in _places.keys():
        if _place_owners.get(key) == plugin_id:
            _places[key].teardown(key in _handing_over)
            _places[key].free()
            _places.erase(key)
            _place_owners.erase(key)
    if _app: _app.shared_objects_changed(_app.db.shared_objects.remove_plugin_collections(plugin_id))


func area_changed(_previous: String, current: String) -> void:
    _refresh_cast()
    for entry: Dictionary in _placed.values():
        entry.node.visible = entry.area == current and not _app.stage.ground.streams.overlaps_water(entry.at, entry.radius)


func _ground_changed(_ids: Array, tiles: Array) -> void:
    if not tiles.is_empty(): area_changed(_app.db.area, _app.db.area)


func draw_actions(parent: Control, plugin: Dictionary) -> void:
    for group: String in GROUPS:
        for item: Dictionary in plugin[group]:
            _contribution(parent, plugin.id, group, item)


func _contribution(parent: Control, plugin: String, group: String, item: Dictionary) -> void:
    var key := _key(plugin, item.id)
    var palette := "plugins." + plugin + "."
    var row := U.row(U.sheet(parent, palette + "fog", U.R_SMALL, U.GAP, U.XS), U.SM)
    var icon := _icon(plugin, item.icon)
    if icon: U.texture(row, icon, U.ICON_LG)
    else: U.glyph(row, GROUPS[group][1], U.ICON_MD, palette + "pine")
    var names := U.stretch(U.col(row, U.HAIR))
    U.trim(U.txt(names, item.name, U.SMALL, palette + "ink"))
    var playable: bool = item.get("playable", false)
    U.trim(U.txt(names, L10n.text("Playable character") if playable else L10n.text(GROUPS[group][0]), U.CAPTION, palette + "soft", U.REGULAR))
    var action := _action_label(group, key, playable)
    var button := U.button(row, action, Callable(), palette + "mint", palette + "pine", "", U.COMPACT)
    var labels: Array[String] = []
    for word: String in (PLAY_ACTIONS if playable else ACTIONS[group]): labels.append(L10n.text(word))
    U.reserve_labels(button, labels)
    button.name = "AddonAction_" + key.validate_node_name()
    button.accessibility_name = action + " " + item.name
    button.pressed.connect(_perform.bind(plugin, group, item, button))


func _action_label(group: String, key: String, playable := false) -> String:
    if playable: return L10n.text(PLAY_ACTIONS[1 if _playing(key) else 0])
    if ACTIONS[group].size() == 1: return L10n.text(ACTIONS[group][0])
    var active := _wearing(key) if group == "wearables" else _placed.has(key)
    return L10n.text(ACTIONS[group][1 if active else 0])


func _key(plugin: String, contribution: String) -> String:
    return plugin + ":" + contribution


func _icon(plugin: String, path: String) -> Texture2D:
    if path.is_empty(): return null
    var key := _key(plugin, path)
    if not _icons.has(key):
        if _icons.size() >= MAX_ICONS: _icons.erase(_icons.keys()[0])
        _icons[key] = Assets.icon(_manager.asset_bytes(plugin, path))
    return _icons[key]


func _perform(plugin: String, group: String, item: Dictionary, button: Button) -> void:
    var key := _key(plugin, item.id)
    if group == "playable_characters":
        _app.open("player_characters", {"character": key})
        return
    var error: String
    match group:
        "commands": error = _manager.run_command(plugin, item.id)
        "wearables":
            if _wearing(key): _remove_wearable(key)
            else: error = _wear(plugin, key, item)
        "characters" when item.get("playable", false):
            error = _play(KITT if _playing(key) else key)
        _:
            if _placed.has(key): _remove_model(key)
            else: error = _place(plugin, key, item.asset)
    if not error.is_empty(): _app.toast(error, "help")
    if group != "commands":
        button.text = _action_label(group, key, item.get("playable", false))
        button.accessibility_name = button.text + " " + item.name


func _build_character(plugin: String, asset: String) -> Node3D:
    if not _manager: return null
    var loaded := Assets.model(_manager.asset_bytes(plugin, asset), Assets.RIG)
    return loaded.get("scene")


## Kitt and every enabled playable character, in plugin order, for the character picker.
func characters() -> Array[Dictionary]:
    var people: Array[Dictionary] = [{"key": KITT, "base": KITT, "name": "Kitt", "outfit": "", "icon": null}]
    if not _manager: return people
    for manifest: Dictionary in _manager.content_plugins():
        for item: Dictionary in manifest.get("characters", []):
            var key := _key(manifest.id, item.id)
            if item.get("playable", false) and Actor.has_kind(key):
                var base := _key(manifest.id, item.outfit_of) if item.has("outfit_of") else key
                people.append({"key": key, "base": base, "name": item.name, "outfit": item.get("outfit", ""),
                    "icon": _icon(manifest.id, item.get("icon", ""))})
    return people


## The character a kind belongs to: itself, or the character an outfit is of.
func base_of(kind: String) -> String:
    for person: Dictionary in characters():
        if person.key == kind: return person.base
    return kind


func _refresh_cast() -> void:
    if not _app or not _app.stage.player: return
    # While a saved character's plugin is off, Kitt stands in without taking Kitt's own spot.
    var saved: Variant = _app.db.settings.get("character")
    var stand_in: bool = saved is String and saved != _app.stage.player.kind
    cast.refresh(base_of(_app.stage.player.kind), stand_in)


## Bring `key`'s character to stand beside the player, placing it if it isn't in the world yet.
func call_character(key: String) -> String:
    var base := base_of(key)
    if not Actor.has_kind(key): return L10n.text("Enable this plugin before calling its character.")
    if base == base_of(_app.stage.player.kind): return L10n.text("You are playing this character.")
    var spot := _nearby(Cast.RADIUS)
    if not spot.is_finite(): return L10n.text("Move somewhere with more open ground and try again.")
    var kind: String = cast.spots().get(base, {}).get("kind", key)
    var facing := atan2(_app.db.player.x - spot.x, _app.db.player.y - spot.y)
    cast.put(base, kind if Actor.has_kind(kind) else key, spot, facing)
    _refresh_cast()
    _app.db.remember()
    return ""


## Walk the island as `key`, or as Kitt. Returns a problem to show, or "".
func play_character(key: String) -> String:
    return "" if _playing(key) else _play(key)


## Switch to the next character in picker order. Returns the new name, or "" when there is no one to switch to.
func next_character() -> String:
    var people := characters().filter(func(person: Dictionary) -> bool: return person.key == person.base)
    if people.size() < 2 or not _app.stage.player: return ""
    var at := 0
    for i in people.size():
        if people[i].key == _app.stage.player.kind or _app.stage.player.kind.begins_with(people[i].key + "-"): at = i
    for step in range(1, people.size()):
        var person: Dictionary = people[(at + step) % people.size()]
        if play_character(person.key).is_empty(): return person.name
    return ""


func _playing(key: String) -> bool:
    return _app.stage.player.kind == key


func _play(kind: String) -> String:
    if not Actor.has_kind(kind): return L10n.text("Enable this plugin before playing as its character.")
    if _app.stage.flight.active: return L10n.text("Wait until you land, then try again.")
    if _app.stage.driving.active: return L10n.text("Get out of the vehicle, then try again.")
    var old_kind: String = _app.stage.player.kind
    var old_base := base_of(old_kind)
    var new_base := base_of(kind)
    var left := Vector2(_app.db.player)
    var left_area: String = _app.db.area
    var left_yaw: float = _app.db.heading
    var previous: Variant = _app.db.settings.get("character")
    _app.db.settings.character = kind
    _app.stage.apply_character()
    if _app.stage.player.kind != kind:
        if previous == null: _app.db.settings.erase("character")
        else: _app.db.settings.character = previous
        return L10n.text("Couldn’t load this character.")
    if old_base != new_base:
        # Take over the other character where it stands, or beside you the first time.
        var target: Dictionary = cast.spots().get(new_base, {})
        if target and cast._valid(target) and _app.db.area_available(target.area):
            _app.stage.arrive(target.area, Vector2(target.x, target.z), float(target.yaw), false)
        else:
            var spot := _nearby(Cast.RADIUS)
            if spot.is_finite(): _app.stage.arrive(_app.db.area, spot, _app.db.heading, false)
        cast.spots()[old_base] = {"kind": old_kind, "area": left_area, "x": left.x, "z": left.y, "yaw": left_yaw}
    _refresh_cast()
    _app.db.remember()
    return ""


## Walk as the saved character: once a package that may provide it is ready, or when the setting changes.
func restore_character() -> void:
    if not _app: return
    _app.stage.apply_character()
    _refresh_cast()


func _place(plugin: String, key: String, asset: String) -> String:
    if _placed.size() >= MAX_PLACED: return L10n.text("Remove an add-on model before placing another.")
    var loaded := Assets.model(_manager.asset_bytes(plugin, asset))
    if loaded.has("error"): return loaded.error
    var scene: Node3D = loaded.scene
    var bounds: AABB = loaded.bounds
    var radius := Vector2(bounds.size.x, bounds.size.z).length() * .5
    var factor := minf(1., minf(MAX_MODEL_HEIGHT / maxf(.001, bounds.size.y), MAX_MODEL_RADIUS / maxf(.001, radius)))
    radius = maxf(.12, radius * factor)
    var spot := _nearby(radius)
    if not spot.is_finite():
        scene.free()
        return L10n.text("Move somewhere with more open ground and try again.")
    var center := bounds.get_center()
    scene.position -= Vector3(center.x, bounds.position.y, center.z)
    var node := Node3D.new()
    node.name = "AddonModel_" + key.validate_node_name()
    node.scale = Vector3.ONE * factor
    node.position = Vector3(spot.x, _app.stage.altitude(spot), spot.y)
    node.rotation.y = _app.db.heading + PI
    node.add_child(scene)
    _world.add_child(node)
    _placed[key] = {"node": node, "area": _app.db.area, "at": spot, "radius": radius}
    return ""


func _nearby(radius: float) -> Vector2:
    var position: Vector3 = _app.stage.player.position
    var origin := Vector2(position.x, position.z)
    for ring in 4:
        var distance := maxf(1.2, radius + .72) + ring * .55
        for slice: int in [0, 1, -1, 2, -2, 3, -3, 4]:
            var spot := origin + Vector2.DOWN.rotated(-_app.db.heading + slice * TAU / 8.) * distance
            if _spot_clear(spot, radius): return spot
    return Vector2.INF


func _spot_clear(spot: Vector2, radius: float) -> bool:
    var area: String = _app.db.area
    if not _app.db.native.can_stand(area, spot, radius): return false
    if _app.db.outdoors(area):
        if _app.stage.ground.streams.overlaps_water(spot, radius): return false
        for offset: Vector2 in [Vector2.ZERO, Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
            if not _app.stage.bay.can_walk(spot + offset * radius): return false
    for entry: Dictionary in _placed.values():
        if entry.area == area and spot.distance_to(entry.at) < radius + entry.radius + .16: return false
    for at: Vector2 in cast.taken():
        if spot.distance_to(at) < radius + Cast.RADIUS + .1: return false
    for visitor: Dictionary in _app.stage.visitors.values():
        if not visitor.actor.visible: continue
        var at: Vector3 = visitor.actor.position
        if spot.distance_to(Vector2(at.x, at.z)) < radius + .42: return false
    return true


func _remove_model(key: String) -> void:
    var node: Node3D = _placed[key].node
    _placed.erase(key)
    _world.remove_child(node)
    node.queue_free()


func _wearing(key: String) -> bool:
    return _app.stage.player.get_accessory(StringName(key)) != null


func _wear(plugin: String, key: String, item: Dictionary) -> String:
    for current: String in _equipped.keys():
        if not _wearing(current): _equipped.erase(current)
    if item.socket in _equipped.values(): return L10n.text("Take off the add-on already using that attachment point.")
    var loaded := Assets.model(_manager.asset_bytes(plugin, item.asset))
    if loaded.has("error"): return loaded.error
    var scene: Node3D = loaded.scene
    var bounds: AABB = loaded.bounds
    var edge := bounds.position.abs().max(bounds.end.abs())
    var limit := .62 if item.socket == "head" else .34
    if edge.length() > limit:
        scene.free()
        return L10n.text("This wearable is too large or too far from its attachment origin.")
    if not _app.stage.player.attach_accessory(StringName(key), Package.SOCKETS[item.socket], scene):
        scene.free()
        return L10n.text("The player has no usable attachment point for this wearable.")
    _equipped[key] = item.socket
    return ""


func _remove_wearable(key: String) -> void:
    _equipped.erase(key)
    _app.stage.player.detach_accessory(StringName(key))
