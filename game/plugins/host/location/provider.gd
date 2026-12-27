extends Node
## Implements the same location contract for all installed gameplay packages.
const Kit := preload("res://plugins/host/location/waterfront/kit.gd")
const Interior := preload("res://plugins/host/location/waterfront/interior.gd")
const Teleport := preload("res://plugins/host/location/waterfront/teleport.gd")
const Items := preload("res://plugins/host/items.gd")
const Package := preload("res://plugins/host/package.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")

var _app
var _manifest: Dictionary
var _key: String
var _waterfront: bool
var _floors := {}
var _view: Node3D
var _teleport: Teleport


static func place_id(plugin: String, location: String) -> String:
    return "place_" + (plugin + "/" + location).sha256_text().left(24)


static func default_id(key: String) -> String:
    return ("default/" + key).sha256_text().left(32)


func activate(app, manifest: Dictionary) -> String:
    _app = app
    _manifest = manifest
    var place: Dictionary = manifest.location
    _key = place_id(manifest.id, place.id)
    _waterfront = place.environment == "waterfront"
    var areas := {}
    for index in place.floors.size():
        var floor: Dictionary = place.floors[index]
        var template := "@" + str(place.environment) + "_" + str(floor.id)
        var definition := {"name": _text(floor.name), "size": Vector2(floor.size[0], floor.size[1]),
            "prepare_furnishings": true, "catalog_location": "office" if _waterfront else "island",
            "spawn": Vector2(floor.spawn[0], floor.spawn[1])}
        areas[template] = definition
        _floors[template] = floor.merged(definition, true).merged({"number": index + 1}, true)
    if _waterfront:
        Items.register_kit(Kit)
        app.db.build_collections.Office = {"locations": ["office"], "terms": "office", "layouts": []}
        set_meta(&"keep_travel_hud", true)
        _teleport = Teleport.new()
        app.stage.add_child(_teleport)
    var entrance: String = "@" + str(place.environment) + "_" + str(place.entrance)
    app.locations.register(self, {"id": _key, "name": _text(place.name), "icon": "work",
        "badge": "dock_office", "ribbon": &"desktop.dock_office", "edge": &"desktop.dock_office_edge",
        "area": entrance, "spawn": areas[entrance].spawn, "default_instance": false}, areas)
    var saved: Dictionary = app.locations.ensure_instance(_key, _text(place.name), default_id(_key))
    if saved.has("error"):
        deactivate()
        return saved.error
    return ""


func deactivate() -> void:
    if is_instance_valid(_teleport):
        if _app.is_processing(): _teleport.finish()
        _teleport.queue_free()
    _app.locations.remove(_key)


func _text(source: String, limit := 60) -> String:
    return Package.localized(_manifest, source, limit)


func _floor(area: String) -> Dictionary:
    return _floors.get(_app.db.location_template(area), {})


func can_travel(origin: String, destination: String) -> bool:
    return _waterfront and ((origin == "island" and destination == _key) or (origin == _key and destination == "island"))


func travel(land: Callable, _destination: String) -> void:
    _teleport.start(_app.stage, land)
    await _teleport.finished


func starter_layout(areas: Dictionary) -> Dictionary:
    var items := []
    for template: String in areas:
        var floor: Dictionary = _floors[template]
        var area: String = areas[template]
        var prefix: String = area.sha256_text().left(24) + "_"
        for piece: Dictionary in floor.get("furnishings", []):
            var point: Array = piece.position
            var item: Dictionary = _app.db.create(piece.kind, prefix + piece.id, Vector2(point[0], point[2]),
                piece.get("yaw", 0.), int(piece.get("style", 0)), area)
            item.y = point[1]
            item.name = _text(piece.get("name", ""))
            item.open = piece.get("open", false)
            if piece.get("on") is String: item.on = prefix + piece.on
            if piece.get("computer") is String: item.computer = prefix + piece.computer
            if piece.kind in ["computer", "board"]: item.project = piece.get("project", "studio")
            if piece.has("routes"):
                item.routes = {}
                for kind: String in piece.routes: item.routes[kind] = prefix + piece.routes[kind]
                item.automatic = true
            items.append(item)
    return {"put": items}


func warm_graphics(rack: Node3D) -> void:
    if not _waterfront: return
    _teleport.warm_graphics(rack)
    if _app.db.location_of(_app.db.area) == _key: return
    var furnishings := {}
    for floor: Dictionary in _floors.values():
        for item: Dictionary in floor.get("furnishings", []):
            if item.kind not in Kit.IDS:
                furnishings.get_or_add(item.kind, item.get("style", 0))
    Interior.warm_graphics(rack, _app.stage.light, furnishings)


func prepare_interior(shell: Node3D, area: String, light) -> void:
    if _waterfront:
        Interior.build(shell, _floor(area).number > 1, light.cinematic_supported)


func build_interior(stage) -> void:
    if not _waterfront:
        stage.build_package_room()
        return
    var shell: Node3D = stage.room_shell
    _view = shell.get_node_or_null("OfficeSlab/OfficeView")
    if not _view:
        _view = Interior.build(shell, _floor(_app.db.area).number > 1, stage.light.cinematic_supported)
    _view.setup(stage, _app)
    _view.set_curtains(_curtains_open(_app.db.area), false)


func _curtains_open(area: String) -> bool:
    return _app.db.settings.get("location_curtains", {}).get(area, true)


func _switch_curtains(area: String, toggle: Button) -> void:
    var opened := not _curtains_open(area)
    var db = _app.db
    db.settings.get_or_add("location_curtains", {})[area] = opened
    db.remember(true)
    U.set_toggle(toggle, opened)
    if db.area == area and is_instance_valid(_view):
        _view.set_curtains(opened, not U.reduced_motion)


func draw_directory(root: Control) -> void:
    var instance: String = _app.locations.current_instance()
    for template: String in _floors:
        var area: String = _app.locations.instance_area(instance, template)
        var floor: Dictionary = _floors[template]
        var line := U.row(U.sheet(root, U.WHITE, U.R_GROUP, U.LG, U.LG), U.MD)
        U.texture(line, U.Art.icon("office_reception" if floor.number == 1 else "office_desk"), U.TILE_MD)
        var body := U.col(line, U.GAP)
        U.stretch(body)
        var title := U.row(body, U.SM)
        U.txt(title, floor.name, U.LEAD, U.INK, U.HEAVY)
        if area == _app.db.area: U.badge(title, L10n.text("You’re here"))
        if floor.get("description", ""):
            U.wrap(U.txt(body, _text(floor.description, 240), U.SMALL, U.SOFT, U.REGULAR))
        var actions := U.row(body, U.MD)
        var visit := U.button(actions, L10n.text("Go to lobby"), _app.locations.choose_instance.bind(instance, area),
            U.FACE, U.INK, "location", U.TOOL)
        U.stretch(visit)
        visit.name = "OfficeLobby" + str(floor.number)
        visit.accessibility_name = L10n.text("Go to lobby · ") + floor.name
        if _waterfront:
            U.wrap(U.txt(actions, L10n.text("Curtains open"), U.BODY, U.INK, U.HEAVY))
            var toggle := U.toggle(actions, L10n.text("Curtains open · ") + floor.name, _curtains_open(area), Callable())
            toggle.name = "OfficeCurtains" + str(floor.number)
            toggle.pressed.connect(_switch_curtains.bind(area, toggle))
    if _waterfront:
        U.button(root, L10n.text("Build in Office"), _app.open.bind("build_catalog", {"section": L10n.text("Office")}),
            U.ACTIVE, U.ACTIVE_INK, "build").name = "OfficeBuild"


func decorate(node: Node3D, item: Dictionary) -> void:
    if not _waterfront: return
    var number: int = _floor(item.area).number
    if item.kind == "office_elevator":
        Kit.set_floor(node, number)
    Interior.decorate(node, item, number)


func object_action(id: String) -> Dictionary:
    var item: Dictionary = _app.db.objects.get(id, {})
    if not _waterfront or item.get("kind") != "office_elevator" or not _app.stage.nodes.has(id): return {}
    var floor := _floor(item.area)
    var destination: Variant = floor.get("elevator_to")
    if not destination is String or destination.is_empty(): return {}
    var template: String = "@waterfront_" + destination
    var other: String = _app.locations.instance_area(_app.db.location_instance_of(item.area), template)
    if not _app.db.location_areas.has(other): return {}
    return {"world_label": L10n.text("Elevator to %s") % _floors[template].name, "use": _ride.bind(item, other)}


func _nearest_lift(from: Dictionary, area: String) -> Dictionary:
    var best := {}
    var distance := INF
    for item: Dictionary in _app.db.objects.values():
        if item.kind != "office_elevator" or item.area != area or item.holder or item.get("packed", false): continue
        var d := Vector2(from.x, from.z).distance_squared_to(Vector2(item.x, item.z))
        if d < distance:
            distance = d
            best = item
    return best


func _ride(lift: Dictionary, area: String) -> void:
    var stage = _app.stage
    if _app.busy or not stage.nodes.has(lift.id): return
    if _app.mode: _app.close_all()
    _app.busy = true
    var fade: Control = _app.ui.fade
    var duration := Config.number("world.animation", "door_seconds", .32, .05, 3.)
    var reduced: bool = Config.preferred(_app.db.settings, "preferences.display", "reduced_motion", false)
    var cab: Node3D = stage.nodes[lift.id]
    _app.sound.cue("door")
    if not reduced:
        await create_tween().set_trans(Tween.TRANS_SINE).tween_method(
            func(t): Kit.set_open(cab, t), 0., 1., duration).finished
    await create_tween().tween_property(fade, "modulate:a", 1., .2).finished
    var other := _nearest_lift(lift, area)
    var spot: Vector2 = _floor(area).spawn
    var yaw := PI
    if other:
        yaw = other.yaw
        spot = Vector2(other.x, other.z) + Vector2(0., 1.9).rotated(-yaw)
    stage.arrive(area, spot, yaw)
    cab = stage.nodes.get(other.get("id", ""))
    if cab and not reduced: Kit.set_open(cab, 1.)
    _app.sound.cue("switch")
    await create_tween().tween_property(fade, "modulate:a", 0., .24).finished
    if is_instance_valid(cab) and not reduced:
        await create_tween().set_trans(Tween.TRANS_SINE).tween_method(
            func(t): Kit.set_open(cab, t), 1., 0., duration).finished
    _app.busy = false
    _app.toast(_app.db.title(area), "work")
