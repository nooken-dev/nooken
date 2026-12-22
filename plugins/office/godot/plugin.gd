extends Node
## The two floors live in the player's existing save. Only their shell is
## procedural. Doors, workstations and every partition use normal Builder IDs.
const ID := "puffin.office"
const Kit := preload("res://plugins/external/office/kit.gd")
const Layout := preload("res://plugins/external/office/layout.gd")
const Interior := preload("res://plugins/external/office/interior.gd")
const Ferry := preload("res://plugins/external/office/ferry.gd")
const Items := preload("res://plugins/host/items.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const DIRECTORY := {
    "@office":["1 · Reception", "Open desks, Tide and Cove offices, boardroom, copy centre, kitchen and washrooms.", "office_reception"],
    "@office_annex":["2 · Studio", "Project gallery, maker lab, screening room, library, lounge and washrooms.", "office_desk"],
}
const LOBBY := Vector2(0, 9)
const FLOORS := {
    "@office":{"name":"Office · 1 · Reception", "size":Vector2(16, 12)},
    "@office_annex":{"name":"Office · 2 · Studio", "size":Vector2(16, 12)},
}
var _app
var _view: Node3D
var _ferry: Ferry


func activate(app, manager) -> void:
    _app = app
    Items.register_kit(Kit)
    app.db.build_collections.Office = {
        "locations":["office"], "terms":"office", "layouts":[],
    }
    app.locations.register(self, {"id":"office", "name":"Office", "icon":"work",
        "badge":"dock_office", "ribbon":&"desktop.dock_office", "edge":&"desktop.dock_office_edge",
        "area":"@office", "spawn":LOBBY}, FLOORS)
    _ferry = Ferry.new()
    app.ui.screen.add_child(_ferry)
    U.fill(_ferry)
    manager.own(ID, _ferry)
    manager.add_hook(ID, &"object_action", _action)
    manager.add_hook(ID, &"warm_graphics", _warm_graphics)


func _warm_graphics(rack: Node3D) -> void:
    _ferry.warm_graphics()
    var db = _app.db
    if db.area in FLOORS: return
    # Shared furnishings can load imported meshes or generate geometry on
    # their first use. Warm the stock floors without committing a layout.
    var furnishings := {}
    if not db.settings.get("office_furnished", false):
        for area: String in FLOORS:
            for item: Dictionary in Layout.seed(db, area).put:
                if item.kind not in Kit.IDS:
                    furnishings.get_or_add(item.kind, item.style)
    Interior.warm_graphics(rack, _app.stage.light, furnishings)


func can_travel(origin: String, destination: String) -> bool:
    return (origin == "island" and destination == "office") or (origin == "office" and destination == "island")


func travel(land: Callable, destination: String) -> void:
    _ferry.start(_app.stage, land, destination == "office")
    if _app.feeds.nested: _app.monitors.workspace.refresh_dock()
    await _ferry.finished


func deactivate() -> void:
    if _app.is_processing(): _ferry.finish()
    _app.db.build_collections.erase("Office")
    _app.locations.remove("office")


func prepare() -> String:
    var db = _app.db
    if db.settings.get("office_furnished", false): return ""
    # A power loss can leave the committed layout ahead of preferences.
    # Never reseed a customized floor or overwrite an unrelated saved ID.
    if not db.objects.values().any(func(o): return FLOORS.has(o.area)):
        var items := []
        for area: String in FLOORS: items.append_array(Layout.seed(db, area).put)
        for item: Dictionary in items:
            if db.objects.has(item.id): return "An existing item already uses this office ID."
        var problem: String = db.change({"put":items})
        if problem: return "Couldn’t furnish the office. " + problem
    db.settings.office_furnished = true
    return ""


func build_interior(stage) -> void:
    _view = Interior.build(stage, _app)
    _view.set_curtains(_curtains_open(_app.db.area), false)


func _curtains_open(area: String) -> bool:
    return _app.db.settings.get("office_curtains", {}).get(area, true)


func _switch_curtains(area: String, toggle: Button) -> void:
    var opened := not _curtains_open(area)
    var db = _app.db
    db.settings.get_or_add("office_curtains", {})[area] = opened
    db.remember(true)
    U.set_toggle(toggle, opened)
    if db.area == area and is_instance_valid(_view):
        _view.set_curtains(opened, not U.reduced_motion)


func draw_directory(root: Control) -> void:
    U.wrap(U.txt(root, "Choose a floor or use the elevators beside the lobby compass.", U.BODY, U.SOFT))
    for area: String in DIRECTORY:
        var floor_info: Array = DIRECTORY[area]
        var line := U.row(U.sheet(root, U.WHITE, U.R_GROUP, U.LG, U.LG), U.MD)
        U.texture(line, U.Art.icon(floor_info[2]), U.TILE_MD)
        var body := U.col(line, U.GAP)
        U.stretch(body)
        var title := U.row(body, U.SM)
        U.txt(title, floor_info[0], U.LEAD, U.INK, U.HEAVY)
        if area == _app.db.area: U.badge(title, "You’re here")
        U.wrap(U.txt(body, floor_info[1], U.SMALL, U.SOFT, U.REGULAR))
        var actions := U.row(body, U.MD)
        var visit := U.button(actions, "Go to lobby", _app.locations.choose.bind("office", area),
            U.FACE, U.INK, "location", U.TOOL)
        U.stretch(visit)
        visit.name = "OfficeLobby" + str(DIRECTORY.keys().find(area) + 1)
        visit.accessibility_name = "Go to lobby · " + floor_info[0]
        U.wrap(U.txt(actions, "Curtains open", U.BODY, U.INK, U.HEAVY))
        var toggle := U.toggle(actions, "Curtains open · " + floor_info[0], _curtains_open(area), Callable())
        toggle.name = "OfficeCurtains" + str(DIRECTORY.keys().find(area) + 1)
        toggle.pressed.connect(_switch_curtains.bind(area, toggle))
    U.button(root, "Build in Office", _app.open.bind("build_catalog", {"section":"Office"}),
        U.ACTIVE, U.ACTIVE_INK, "build").name = "OfficeBuild"


func decorate(node: Node3D, item: Dictionary) -> void:
    if item.kind == "office_elevator":
        Kit.set_floor(node, 1 if item.area == "@office" else 2)
    Interior.decorate(node, item)


func _action(id: String) -> Dictionary:
    var item: Dictionary = _app.db.objects.get(id, {})
    if item.get("kind") != "office_elevator" or not _app.stage.nodes.has(id): return {}
    var upstairs: bool = item.area == "@office"
    return {"world_label":"Elevator to 2 · Studio" if upstairs else "Elevator to 1 · Reception",
        "use":_ride.bind(item, "@office_annex" if upstairs else "@office")}


# Matching shafts can be moved in Builder. Find the closest working lift at
# the destination, falling back to the lobby if the player removed them all.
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
    var spot := LOBBY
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
