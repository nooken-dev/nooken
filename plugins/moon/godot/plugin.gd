extends Node
## The expedition, including the cabin, is created once in the current profile.
const ID := "puffin.moon"
const SPAWN := Vector2(0., 2.5)
const U := preload("res://ui/paint.gd")
const Items := preload("res://plugins/host/items.gd")
const Kit := preload("res://plugins/external/moon/kit.gd")
const Layout := preload("res://plugins/external/moon/layout.gd")
const Globe := preload("res://plugins/external/moon/globe.gd")
const Cabin := preload("res://plugins/external/moon/cabin.gd")
const Launch := preload("res://plugins/external/moon/launch.gd")
const Relay := preload("res://plugins/external/moon/relay.gd")
const GUIDE := "Walk around the Moon or orbit the camera to find Earth. Build within the marked belt around the equator."
var _app
var _landscape: Dictionary
var _trip: Launch
var _relay: Relay


func activate(app, manager) -> void:
    _app = app
    manager.add_hook(ID,&"warm_graphics",_warm_graphics)
    Items.register_kit(Kit)
    app.db.build_collections.Moon = {"locations":["moon"], "terms":"lunar moon space", "layouts":[]}
    var areas: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/external/moon/areas.json"))
    _landscape = areas["@moon"]
    var size: Array = _landscape.size
    _landscape.size = Vector2(size[0], size[1])
    app.locations.register(self, {"id":"moon", "name":"Moon", "icon":"moon",
        "badge_path":"res://assets/badges/dock_moon.svg",
        "ribbon":&"desktop.dock_moon", "edge":&"desktop.dock_moon_edge",
        "area":"@moon", "spawn":SPAWN}, areas)


func deactivate() -> void:
    if is_instance_valid(_trip): _trip.queue_free()
    _trip = null
    if is_instance_valid(_relay): _relay.queue_free()
    _relay = null
    _app.db.build_collections.erase("Moon")
    _app.locations.remove("moon")


func _warm_graphics(rack: Node3D) -> void:
    # Submit real meshes with the active renderer and MSAA preset under
    # the loading curtain. No expedition, save or stage change is needed.
    var samples := Node3D.new()
    rack.add_child(samples)
    samples.scale = Vector3.ONE*.005
    samples.position = Vector3(.12,-.02,0.)
    for i in Kit.IDS.size():
        var item := Kit.make(Kit.IDS[i])
        samples.add_child(item)
        item.position = Vector3(i*5.-20.,11.,0.)
    Globe.warm_graphics(samples,_landscape)
    # Keep the miniature under the disposable rack. A live launch rig
    # must never inherit the warm-up camera's transform or tiny scale.
    var preview := Launch.new()
    samples.add_child(preview)
    preview.warm_graphics()
    var gate := Relay.new()
    samples.add_child(gate)
    gate.warm_graphics()
    _relay = Relay.new()
    _app.stage.add_child(_relay)
    _trip = Launch.new()
    _app.stage.add_child(_trip)


func prepare() -> String:
    var db = _app.db
    if db.settings.get("moon_furnished", false): return ""
    if not db.objects.values().any(func(o): return o.area == "@moon"):
        var plan := Layout.seed(db)
        for item: Dictionary in plan.put:
            if db.objects.has(item.id): return L10n.text("An existing item already uses this lunar building ID.")
        plan.put.append_array(Cabin.furnish(db, "moon_home"))
        var problem: String = db.change(plan)
        if problem: return L10n.text("Couldn’t prepare the landing site. ") + problem
    db.settings.moon_furnished = true
    return ""


func build_interior(stage) -> void:
    var globe := Globe.new()
    stage.surface = globe
    stage.room_shell.add_child(globe)
    globe.build(stage, _landscape)


func build_room(stage) -> void:
    Cabin.build(stage)


func open_door(model: Node3D, amount: float) -> void:
    Kit.set_open(model, amount)


func decorate(node: Node3D, item: Dictionary) -> void:
    if item.kind == "moon_dish": _app.stage.surface.dishes.append(node)


func travel(land: Callable, destination: String) -> void:
    # Only an open-air route has room for the rocket. Keep the same
    # transport in both directions, including saved rooms and Office floors.
    var db = _app.db
    var saved: Array = db.settings.get("location_returns",{}).get(destination,[])
    var target: String = saved[0] if saved and saved[0] is String else ("bay" if destination=="island" else "@moon")
    if destination not in ["island","moon"] or not _outdoor(db.area) or not _outdoor(target):
        if not is_instance_valid(_relay):
            _relay = Relay.new()
            _app.stage.add_child(_relay)
        _relay.start(_app,land)
        await _relay.finished
        return
    if not is_instance_valid(_trip):
        _trip = Launch.new()
        _app.stage.add_child(_trip)
    _trip.start(_app,land)
    await _trip.finished


func _outdoor(area: String) -> bool:
    return area=="@moon" or _app.db.outdoors(area)


func draw_directory(root: Control) -> void:
    U.wrap(U.txt(root, GUIDE, U.BODY, U.SOFT))
    var row := U.row(U.sheet(root, U.WHITE, U.R_GROUP, U.LG, U.LG), U.MD)
    U.texture(row, U.Art.icon("moon_flag"), U.TILE_MD)
    var body := U.col(row, U.GAP)
    U.stretch(body)
    U.txt(body, L10n.text("Landing site"), U.LEAD, U.INK, U.HEAVY)
    U.button(body, L10n.text("Return to landing site"), _app.locations.choose.bind("moon", "@moon"),
        U.FACE, U.INK, "location", U.TOOL).name = "MoonLanding"
    U.button(root, L10n.text("Build on the Moon"), _app.open.bind("build_catalog", {"section":L10n.text("Moon")}),
        U.ACTIVE, U.ACTIVE_INK, "build").name = "MoonBuild"
