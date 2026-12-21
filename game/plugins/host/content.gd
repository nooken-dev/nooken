extends Node
## Owns session-only add-on previews and the phone page that places them.

const U := preload("res://ui/paint.gd")
const Package := preload("res://plugins/host/package.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Actor := preload("res://world/people/actor.gd")
const Place := preload("res://plugins/host/place.gd")
const KITT := "player"
const GROUPS := {"commands": ["Command", "play"], "models": ["Model", "group"],
    "characters": ["Character", "person"], "wearables": ["Wearable", "shirt"]}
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
var _place_root := Node.new()
var _scroll: ScrollContainer
var _list: VBoxContainer
var _visible_packages: Variant = null


func setup(controller, manager) -> void:
    _app = controller
    _manager = manager
    _world.name = "AddonPlacements"
    _app.stage.add_child(_world)
    _place_root.name = "AddonPlaces"
    _app.stage.add_child(_place_root)
    _app.pages["plugin_content"] = draw
    _manager.changed.connect(_refresh.bind(false), CONNECT_DEFERRED)
    _app.db.changed.connect(_ground_changed)


## Make a package's playable characters available to the walking player.
func register_characters(plugin_id: String, manifest: Dictionary) -> void:
    for item: Dictionary in manifest.characters:
        if item.get("playable", false):
            Actor.register_kind(_key(plugin_id, item.id), _build_character.bind(plugin_id, item.asset), item.get("scale", 1.))
    _apply_character.call_deferred()


## Add a package's places to Travel and the dock.
func register_places(plugin_id: String, manifest: Dictionary) -> void:
    for item: Dictionary in manifest.get("places", []):
        var key := _key(plugin_id, item.id)
        if _places.has(key): continue
        var place := Place.new()
        place.name = "Place_" + key.validate_node_name()
        _place_root.add_child(place)
        var problem := place.setup(_app, key, item, _manager.asset_bytes.bind(plugin_id, item.asset))
        if not problem.is_empty():
            place.free()
            _app.toast(problem, "help")
            continue
        _places[key] = place


func forget(plugin_id: String) -> void:
    if _visible_packages and _visible_packages.has(plugin_id): _visible_packages = null
    var prefix := plugin_id + ":"
    for kind: String in Actor.plugin_kinds():
        if kind.begins_with(prefix): Actor.unregister_kind(kind)
    if _app and _app.stage.player.kind.begins_with(prefix): _app.stage.features()
    for key: String in _placed.keys():
        if key.begins_with(prefix): _remove_model(key)
    for key: String in _equipped.keys():
        if key.begins_with(prefix): _remove_wearable(key)
    for key: String in _icons.keys():
        if key.begins_with(prefix): _icons.erase(key)
    for key: String in _places.keys():
        if key.begins_with(prefix):
            _places[key].teardown()
            _places[key].free()
            _places.erase(key)


func area_changed(_previous: String, current: String) -> void:
    for entry: Dictionary in _placed.values():
        entry.node.visible = entry.area == current and not _app.stage.ground.streams.overlaps_water(entry.at, entry.radius)


func _ground_changed(_ids: Array, tiles: Array) -> void:
    if not tiles.is_empty(): area_changed(_app.db.area, _app.db.area)


func draw(_args: Dictionary) -> void:
    var box: VBoxContainer = _app.modules.options._page("Plugin content", "Commands and items from enabled plugins.", "settings", U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT))
    _scroll = U.scroll(box)
    U.min_height(_scroll, U.TILE_XL)
    _list = U.stretch(U.col(_scroll)) as VBoxContainer
    _list.name = "AddonList"
    var footer := U.row(box, U.GAP)
    U.button(footer, "Manage plugins", _app.open.bind("plugins"), U.FACE, U.INK, "group", U.TOOL).name = "ManagePlugins"
    U.gap(footer)
    U.button(footer, "Done", _app.back, U.ACTIVE, U.ACTIVE_INK, "check", U.TOOL).name = "DoneAddons"
    _refresh()


func _refresh(force := true) -> void:
    if _app.mode != "plugin_content" or not is_instance_valid(_list) or not _list.is_inside_tree(): return
    var entries: Array[Dictionary] = _manager.content_plugins().filter(func(plugin): return _contributions(plugin) > 0)
    var packages := {}
    for plugin: Dictionary in entries:
        packages[plugin.id] = _manager.installed_package_digest(plugin.id)
    # Appearance changes already reach these bound controls through Paint.
    if not force and packages == _visible_packages: return
    _visible_packages = packages
    var owner := _list.get_viewport().gui_get_focus_owner()
    var focus_key: String = owner.get_meta(&"addon_key", "") if owner and _list.is_ancestor_of(owner) else ""
    var position := _scroll.scroll_vertical
    U.clear(_list)
    var focus: Button
    for plugin: Dictionary in entries:
        var section := _plugin(plugin)
        for group: String in GROUPS:
            for item: Dictionary in plugin[group]:
                var button := _contribution(section, plugin.id, group, item)
                if button.get_meta(&"addon_key") == focus_key: focus = button
    if entries.is_empty():
        var empty := U.col(U.sheet(_list, U.WHITE, U.R_CONTROL, U.LG, U.MD), U.XS)
        U.txt(empty, "No add-on commands or items", U.BODY, U.INK, U.HEAVY)
        U.wrap(U.txt(empty, "Install and enable an add-on in Plugins to use it here.", U.SMALL, U.SOFT, U.REGULAR))
    _scroll.set_deferred(&"scroll_vertical", position)
    if focus: focus.grab_focus.call_deferred()


func _contributions(plugin: Dictionary) -> int:
    var count := 0
    for group: String in GROUPS: count += plugin[group].size()
    return count


func _plugin(plugin: Dictionary) -> VBoxContainer:
    var group: String = "plugins." + plugin.id + "."
    var section := U.col(U.sheet(_list, group + "white", U.R_CARD, U.MD, U.MD), U.SNUG)
    var title := U.row(section, U.GAP)
    var icon := _icon(plugin.id, plugin.icon)
    if icon: U.texture(title, icon, U.ICON_XL)
    else: U.glyph(title, "group", U.ICON, group + "pine")
    U.trim(U.txt(title, plugin.name, U.LEAD, group + "ink", U.HEAVY))
    return section


func _contribution(parent: Control, plugin: String, group: String, item: Dictionary) -> Button:
    var key := _key(plugin, item.id)
    var palette := "plugins." + plugin + "."
    var row := U.row(U.sheet(parent, palette + "fog", U.R_SMALL, U.GAP, U.XS), U.SM)
    var icon := _icon(plugin, item.icon)
    if icon: U.texture(row, icon, U.ICON_LG)
    else: U.glyph(row, GROUPS[group][1], U.ICON_MD, palette + "pine")
    var names := U.stretch(U.col(row, U.HAIR))
    U.trim(U.txt(names, item.name, U.SMALL, palette + "ink"))
    var label: String = "Playable character" if item.get("playable", false) else GROUPS[group][0]
    U.txt(names, label, U.CAPTION, palette + "soft", U.REGULAR)
    var action := "Run"
    if group == "characters" and item.get("playable", false):
        action = "Stop playing" if _playing(key) else "Play as"
    elif group == "wearables":
        action = "Take off" if _wearing(key) else "Wear"
    elif group != "commands":
        action = "Remove" if _placed.has(key) else "Place nearby"
    var button := U.button(row, action, _perform.bind(plugin, group, item), palette + "mint", palette + "pine", "", U.COMPACT)
    button.name = "AddonAction_" + key.validate_node_name()
    button.accessibility_name = action + " " + item.name
    button.set_meta(&"addon_key", key)
    return button


func _key(plugin: String, contribution: String) -> String:
    return plugin + ":" + contribution


func _icon(plugin: String, path: String) -> Texture2D:
    if path.is_empty(): return null
    var key := _key(plugin, path)
    if not _icons.has(key):
        if _icons.size() >= MAX_ICONS: _icons.erase(_icons.keys()[0])
        _icons[key] = Assets.icon(_manager.asset_bytes(plugin, path))
    return _icons[key]


func _perform(plugin: String, group: String, item: Dictionary) -> void:
    var key := _key(plugin, item.id)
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
    if group != "commands": _refresh()


func _build_character(plugin: String, asset: String) -> Node3D:
    if not _manager: return null
    var loaded := Assets.model(_manager.asset_bytes(plugin, asset), Assets.RIG)
    return loaded.get("scene")


func _playing(key: String) -> bool:
    return _app.stage.player.kind == key


func _play(kind: String) -> String:
    if not Actor.has_kind(kind): return "Enable this plugin before playing as its character."
    if _app.stage.flight.active: return "Wait until you land, then try again."
    var previous: Variant = _app.db.settings.get("character")
    _app.db.settings.character = kind
    _app.stage.features()
    if _app.stage.player.kind != kind:
        if previous == null: _app.db.settings.erase("character")
        else: _app.db.settings.character = previous
        return "Couldn’t load this character."
    _app.db.remember()
    return ""


## Apply the saved character once a package that may provide it is ready.
func _apply_character() -> void:
    if _app: _app.stage.features()


func _place(plugin: String, key: String, asset: String) -> String:
    if _placed.size() >= MAX_PLACED: return "Remove an add-on model before placing another."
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
        return "Move somewhere with more open ground and try again."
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
    if item.socket in _equipped.values(): return "Take off the add-on already using that attachment point."
    var loaded := Assets.model(_manager.asset_bytes(plugin, item.asset))
    if loaded.has("error"): return loaded.error
    var scene: Node3D = loaded.scene
    var bounds: AABB = loaded.bounds
    var edge := bounds.position.abs().max(bounds.end.abs())
    var limit := .62 if item.socket == "head" else .34
    if edge.length() > limit:
        scene.free()
        return "This wearable is too large or too far from its attachment origin."
    if not _app.stage.player.attach_accessory(StringName(key), Package.SOCKETS[item.socket], scene):
        scene.free()
        return "The player has no usable attachment point for this wearable."
    _equipped[key] = item.socket
    return ""


func _remove_wearable(key: String) -> void:
    _equipped.erase(key)
    _app.stage.player.detach_accessory(StringName(key))
