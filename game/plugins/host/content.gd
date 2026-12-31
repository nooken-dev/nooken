extends Node
## Draws package contributions and keeps their session-only placements and wearables.

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const Assets := preload("res://plugins/host/assets.gd")
const SharedObjects := preload("res://features/objects/shared_objects.gd")
const LiveModel := preload("res://plugins/host/live_model.gd")
const GROUPS := {"commands": ["Command", "play"], "models": ["Model", "group"],
    "characters": ["Character", "person"], "playable_characters": ["Playable character", "person"],
    "wearables": ["Wearable", "shirt"]}
const ACTIONS := {"commands": ["Run"], "models": ["Place nearby", "Remove"],
    "characters": ["Place nearby", "Remove"], "playable_characters": ["Preview"],
    "wearables": ["Wear", "Take off"]}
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


func setup(controller, manager) -> void:
    _app = controller
    _manager = manager
    _world.name = "AddonPlacements"
    _app.stage.add_child(_world)
    _app.db.changed.connect(_ground_changed)


func forget(plugin_id: String) -> void:
    var prefix := plugin_id + ":"
    for key: String in _placed.keys():
        if key.begins_with(prefix): _remove_model(key)
    for key: String in _equipped.keys():
        if key.begins_with(prefix): _remove_wearable(key)
    for key: String in _icons.keys():
        if key.begins_with(prefix): _icons.erase(key)


func area_changed(_previous: String, current: String) -> void:
    for entry: Dictionary in _placed.values():
        entry.node.visible = entry.area == current and not _app.stage.ground.streams.overlaps_water(entry.at, entry.radius)


func _ground_changed(_ids: Array, tiles: Array) -> void:
    if not tiles.is_empty(): area_changed(_app.db.area, _app.db.area)


func draw_actions(parent: Control, plugin: Dictionary) -> void:
    for group: String in GROUPS:
        for item: Dictionary in plugin[group]:
            _contribution(parent, plugin.id, group, item)


static func build_kind(id: String, model: String) -> String:
    return Package.BUILD_PREFIX + id + "." + model


static func prepare_build_objects(manifest: Dictionary, files: Dictionary) -> Dictionary:
    var entries := {}
    var models := {}
    for item: Dictionary in manifest.models:
        if not item.has("build"): continue
        if not models.has(item.asset):
            var packed := SharedObjects.pack_model(files[item.asset])
            if packed.has("error"): return {"error": "%s · %s" % [item.asset, packed.error]}
            models[item.asset] = packed
        var model: Dictionary = models[item.asset].duplicate()
        var size: Vector3 = model.bounds.size
        model.icon = Assets.icon(files.get(item.icon if item.icon else manifest.icon, PackedByteArray()))
        model.plugin = manifest.id
        if item.has("live"):
            model.live = item.live
            model.contribution = item.id
        model.command = item.build.command
        model.spec = {"name": Package.localized(manifest, item.name, 60), "section": item.build.section,
            "size": [maxf(size.x, SharedObjects.MIN_EDGE), maxf(size.z, SharedObjects.MIN_EDGE),
                maxf(size.y, SharedObjects.MIN_EDGE)]}
        entries[build_kind(manifest.id, item.id)] = model
    return {"entries": entries}


func _contribution(parent: Control, plugin: String, group: String, item: Dictionary) -> void:
    var key := _key(plugin, item.id)
    var palette := "plugins." + plugin + "."
    var row := U.row(parent, U.MD)
    var icon := _icon(plugin, item.icon)
    if icon: U.texture(row, icon, U.ICON_LG)
    else: U.glyph(row, GROUPS[group][1], U.ICON_LG, palette + "pine")
    var names := U.stretch(U.col(row, U.XXS))
    U.wrap(U.txt(names, item.name, U.BODY, palette + "ink", U.HEAVY))
    U.txt(names, L10n.text(GROUPS[group][0]), U.CAPTION, palette + "soft", U.REGULAR)
    var build: bool = item.has("build")
    var action := L10n.text("Build") if build else _action_label(group, key)
    var button := U.secondary(row, action, Callable(), "", U.COMPACT, plugin)
    var labels: Array[String] = []
    for word: String in (["Build"] if build else ACTIONS[group]): labels.append(L10n.text(word))
    U.reserve_labels(button, labels)
    button.name = "AddonAction_" + key.validate_node_name()
    button.accessibility_name = action + " " + item.name
    if build:
        button.pressed.connect(_app.open.bind("build", {"kind": build_kind(plugin, item.id)}))
    else:
        button.pressed.connect(_perform.bind(plugin, group, item, button))


func _action_label(group: String, key: String) -> String:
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
        _:
            if _placed.has(key): _remove_model(key)
            else: error = _place(plugin, key, item)
    if not error.is_empty(): _app.toast(error, "help")
    if group != "commands":
        button.text = _action_label(group, key)
        button.accessibility_name = button.text + " " + item.name


func _place(plugin: String, key: String, item: Dictionary) -> String:
    if _placed.size() >= MAX_PLACED: return L10n.text("Remove an add-on model before placing another.")
    var loaded := Assets.model(_manager.asset_bytes(plugin, item.asset))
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
    LiveModel.attach(scene, plugin, item.id, item.get("live", {}), bounds)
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
