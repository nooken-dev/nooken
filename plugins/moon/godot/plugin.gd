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
const GUIDE := "Walk around the Moon or orbit the camera to find Earth. Build within the marked belt around the equator."
var _app
var _landscape: Dictionary
var _trip: Launch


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
        "badge_path":"res://plugins/external/moon/dock_moon.svg",
        "ribbon":&"desktop.dock_moon", "edge":&"desktop.dock_moon_edge",
        "area":"@moon", "spawn":SPAWN}, areas)


func deactivate() -> void:
    if is_instance_valid(_trip): _trip.queue_free()
    _trip = null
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
    _trip = Launch.new()
    _app.stage.add_child(_trip)
    _trip.warm_graphics(samples)


func prepare() -> String:
    var db = _app.db
    if db.settings.get("moon_furnished", false): return ""
    if not db.objects.values().any(func(o): return o.area == "@moon"):
        var plan := Layout.seed(db)
        for item: Dictionary in plan.put:
            if db.objects.has(item.id): return "An existing item already uses this lunar building ID."
        plan.put.append_array(Cabin.furnish(db, "moon_home"))
        var problem: String = db.change(plan)
        if problem: return "Couldn’t prepare the landing site. " + problem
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


func travel(land: Callable) -> void:
    if not is_instance_valid(_trip):
        _trip = Launch.new()
        _app.stage.add_child(_trip)
    _trip.start(_app,land)
    await _trip.finished


func draw_directory(root: Control) -> void:
    U.wrap(U.txt(root, GUIDE, U.BODY, U.SOFT))
    var row := U.row(U.sheet(root, U.WHITE, U.R_GROUP, U.LG, U.LG), U.MD)
    U.texture(row, U.Art.icon("moon_flag"), U.TILE_MD)
    var body := U.col(row, U.GAP)
    U.stretch(body)
    U.txt(body, "Landing site", U.LEAD, U.INK, U.HEAVY)
    U.button(body, "Return to landing site", _app.locations.choose.bind("moon", "@moon"),
        U.FACE, U.INK, "location", U.TOOL).name = "MoonLanding"
    U.button(root, "Build on the Moon", _app.open.bind("build_catalog", {"section":"Moon"}),
        U.ACTIVE, U.ACTIVE_INK, "build").name = "MoonBuild"
