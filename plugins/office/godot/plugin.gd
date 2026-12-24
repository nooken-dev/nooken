extends Node
## The two floors live in the player's existing save. Only their shell is
## procedural. Doors, workstations and every partition use normal Builder IDs.
const ID := "puffin.office"
const Kit := preload("res://plugins/external/office/kit.gd")
const Layout := preload("res://plugins/external/office/layout.gd")
const Interior := preload("res://plugins/external/office/interior.gd")
const Teleport := preload("res://plugins/external/office/teleport.gd")
const Items := preload("res://plugins/host/items.gd")
const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const DIRECTORY := {
    "@office":["1 · Reception", "Open desks, Tide and Cove offices, boardroom, copy centre, kitchen and washrooms.", "office_reception"],
    "@office_annex":["2 · Studio", "Project gallery, maker lab, screening room, library, lounge and washrooms.", "office_desk"],
}
const LOBBY := Vector2(0, 9)
const FLOORS := {
    "@office":{"name":"Office · 1 · Reception", "size":Vector2(16, 12), "prepare_furnishings":true},
    "@office_annex":{"name":"Office · 2 · Studio", "size":Vector2(16, 12), "prepare_furnishings":true},
}
var _app
var _view: Node3D
var _teleport: Teleport


func activate(app, manager) -> void:
    _app = app
    set_meta(&"keep_travel_hud", true)
    Items.register_kit(Kit)
    app.db.build_collections.Office = {
        "locations":["office"], "terms":"office", "layouts":[],
    }
    app.locations.register(self, {"id":"office", "name":"Office", "icon":"work",
        "badge":"dock_office", "ribbon":&"desktop.dock_office", "edge":&"desktop.dock_office_edge",
        "area":"@office", "spawn":LOBBY}, FLOORS)
    _teleport = Teleport.new()
    app.stage.add_child(_teleport)
    manager.own(ID, _teleport)
    manager.add_hook(ID, &"object_action", _action)
    manager.add_hook(ID, &"warm_graphics", _warm_graphics)


func _warm_graphics(rack: Node3D) -> void:
    _teleport.warm_graphics(rack)
    var db = _app.db
    if db.location_of(db.area) == "office": return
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


func travel(land: Callable, _destination: String) -> void:
    _teleport.start(_app.stage, land)
    await _teleport.finished


func deactivate() -> void:
    if _app.is_processing(): _teleport.finish()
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
            if db.objects.has(item.id): return L10n.text("An existing item already uses this office ID.")
        var problem: String = db.change({"put":items})
        if problem: return L10n.text("Couldn’t furnish the office. ") + problem
    db.settings.office_furnished = true
    return ""

func starter_layout(areas: Dictionary) -> Dictionary:
    var items := []
    for template: String in FLOORS:
        items.append_array(Layout.seed(_app.db, areas[template]).put)
    return {"put":items}


func prepare_interior(shell: Node3D, area: String, light) -> void:
    Interior.build(shell, _app.db.location_template(area) == "@office_annex", light.cinematic_supported)


func build_interior(stage) -> void:
    var shell: Node3D = stage.room_shell
    _view = shell.get_node_or_null("OfficeSlab/OfficeView")
    if not _view:
        _view = Interior.build(shell, _app.db.location_template(_app.db.area) == "@office_annex", stage.light.cinematic_supported)
    _view.setup(stage, _app)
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
    U.wrap(U.txt(root, L10n.text("Choose a floor or use the elevators beside the lobby compass."), U.BODY, U.SOFT))
    var instance: String = _app.locations.current_instance()
    for template: String in DIRECTORY:
        var area: String = _app.locations.instance_area(instance, template)
        var floor_info: Array = DIRECTORY[template]
        var line := U.row(U.sheet(root, U.WHITE, U.R_GROUP, U.LG, U.LG), U.MD)
        U.texture(line, U.Art.icon(floor_info[2]), U.TILE_MD)
        var body := U.col(line, U.GAP)
        U.stretch(body)
        var title := U.row(body, U.SM)
        U.txt(title, floor_info[0], U.LEAD, U.INK, U.HEAVY)
        if area == _app.db.area: U.badge(title, L10n.text("You’re here"))
        U.wrap(U.txt(body, floor_info[1], U.SMALL, U.SOFT, U.REGULAR))
        var actions := U.row(body, U.MD)
        var visit := U.button(actions, L10n.text("Go to lobby"), _app.locations.choose_instance.bind(instance, area),
            U.FACE, U.INK, "location", U.TOOL)
        U.stretch(visit)
        visit.name = "OfficeLobby" + str(DIRECTORY.keys().find(template) + 1)
        visit.accessibility_name = L10n.text("Go to lobby · ") + floor_info[0]
        U.wrap(U.txt(actions, L10n.text("Curtains open"), U.BODY, U.INK, U.HEAVY))
        var toggle := U.toggle(actions, L10n.text("Curtains open · ") + floor_info[0], _curtains_open(area), Callable())
        toggle.name = "OfficeCurtains" + str(DIRECTORY.keys().find(template) + 1)
        toggle.pressed.connect(_switch_curtains.bind(area, toggle))
    U.button(root, L10n.text("Build in Office"), _app.open.bind("build_catalog", {"section":L10n.text("Office")}),
        U.ACTIVE, U.ACTIVE_INK, "build").name = "OfficeBuild"


func decorate(node: Node3D, item: Dictionary) -> void:
    if item.kind == "office_elevator":
        Kit.set_floor(node, 1 if _app.db.location_template(item.area) == "@office" else 2)
    Interior.decorate(node, item)


func _action(id: String) -> Dictionary:
    var item: Dictionary = _app.db.objects.get(id, {})
    if item.get("kind") != "office_elevator" or not _app.stage.nodes.has(id): return {}
    var upstairs: bool = _app.db.location_template(item.area) == "@office"
    var other: String = _app.locations.instance_area(_app.db.location_instance_of(item.area),
        "@office_annex" if upstairs else "@office")
    return {"world_label":"Elevator to 2 · Studio" if upstairs else "Elevator to 1 · Reception",
        "use":_ride.bind(item, other)}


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
