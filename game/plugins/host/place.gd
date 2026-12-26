extends Node
## A place from a plugin package. Its scenery is the package's GLB. A buildable
## place keeps its saved objects while the package is off; they return with it.
const Assets := preload("res://plugins/host/assets.gd")
const U := preload("res://ui/paint.gd")
const Panorama := preload("res://plugins/host/panorama.gd")
# A panorama painting may be this wide and tall at most, in pixels.
const PANORAMA_MAX := Vector2i(4096, 2048)

var id: String
var area: String
var _app
var _bytes: Callable
var _scenery: Node3D
# Roofs, canopies and ceilings of the scenery, for the camera to stay beneath.
var _ceilings: TriangleMesh
var _ceilings_built := false
## Faces this high or higher, and this close to level, count as a roof the camera stays under.
const ROOF_LOW := 1.9
const ROOF_LEVEL := .7
var _environment: Dictionary
var _buildable := false
var _layout: Array = []
var _half := Vector2.ONE
var _drive_bytes: Callable
var _drive: Image
const DRIVE_MAP_MAX := 1024
var _panorama_spec: Dictionary
var _panorama_bytes: Callable
var _painting: Image
var _panorama: Node3D
var _walk_bytes: Callable
var _walk: Image


## Register the place with walking and Travel. Returns a problem, or "" once it is ready.
func setup(app, key: String, item: Dictionary, bytes: Callable, drive_map := Callable(), panorama := Callable(), walk_map := Callable()) -> String:
    _app = app
    _bytes = bytes
    _drive_bytes = drive_map
    _panorama_spec = item.get("panorama", {})
    _panorama_bytes = panorama
    _walk_bytes = walk_map
    _environment = item.get("environment", {})
    id = key
    area = "@" + key.replace(".", "_").replace(":", "_").replace("-", "_")
    var half := Vector2(item.size[0], item.size[1]) / 2.
    _half = half
    _buildable = item.get("buildable", false)
    _layout = item.get("layout", [])
    var problem: String = app.db.native.add_place(area, half, _buildable)
    if not problem.is_empty(): return problem
    app.locations.register(self, {"id": id, "name": item.name, "icon": "location", "badge": "travel", "area": area,
        "spawn": Vector2(item.spawn[0], item.spawn[1]) if item.has("spawn") else Vector2(0., maxf(0., half.y - 1.5))}, {area: {"name": item.name, "size": half, "buildable": _buildable}})
    return ""


func teardown(keep_player := false) -> void:
    _app.locations.remove(id, keep_player)
    _app.db.native.remove_place(area)
    if _scenery: _scenery.free()
    _ceilings = null
    _ceilings_built = false


func prepare() -> String:
    if not _template(): return L10n.text("Couldn’t load this place.")
    ceilings()
    seed_layout()
    return ""


## Build the place's starting pieces once per profile. A piece the player removes stays
## removed. A piece whose kind is missing, such as an uninstalled collection, waits for a later visit.
func seed_layout() -> Array[String]:
    var placed: Array[String] = []
    if not _buildable or _layout.is_empty(): return placed
    var db = _app.db
    var seeded: Dictionary = db.settings.get("place_layouts", {})
    var done: Array = seeded.get(id, [])
    for piece: Dictionary in _layout:
        if piece.id in done or not db.catalog.has(piece.kind) or not db.build_kind_enabled(piece.kind, area): continue
        var item: Dictionary = db.create(piece.kind, "", Vector2(piece.x, piece.z), piece.yaw, 0, area)
        item.y = piece.y
        if item.has("shared_size") and piece.scale != 1.:
            var limit := [6., 6., 4.]
            for axis in 3: item.shared_size[axis] = clampf(item.shared_size[axis] * piece.scale, .02, limit[axis])
        # One piece at a time, so a player's own build in the way only skips that piece.
        if db.change({"put": [item]}).is_empty():
            done.append(piece.id)
            placed.append(item.id)
    if placed:
        seeded[id] = done
        db.settings.place_layouts = seeded
        db.persist("settings", db.settings)
    return placed


func build_interior(stage) -> void:
    var scenery := _template()
    if not scenery: return
    var copy := scenery.duplicate()
    stage.room_shell.add_child(copy)
    var painting := _panorama_image()
    if painting:
        _panorama = Panorama.new()
        _panorama.setup(_panorama_spec, painting)
        copy.add_child(_panorama)
        _panorama.set_time(shown_time(stage.night))


## A place with an environment is lit like the open air.
func open_air() -> bool:
    return not _environment.is_empty()


## The time of day the place shows. Daylight holds noon whatever the island's time.
func shown_time(night: float) -> float:
    return 0. if _environment.get("daylight", false) else night


func relight(light) -> void:
    var env: Environment = light.env
    # The place's own settings are its noon; they dim, warm and cool with the island's clock.
    var evening: float = light.evening
    var sweet := sin(evening * PI)
    if _environment.has("fog"):
        env.fog_depth_begin = _environment.fog[0]
        env.fog_depth_end = _environment.fog[1]
    if _environment.has("fog_color"):
        env.fog_light_color = Color(_environment.fog_color).lerp(Color("f9c595"), sweet * .64).lerp(Color("556eac"), evening * evening)
    if _environment.has("ambient"): env.ambient_light_energy = _environment.ambient * (1. - evening * .33)
    # An open-air place's sunset is warm all over, as in the Atrium, not only where the sun falls.
    if not _environment.is_empty():
        var night := smoothstep(.6, 1., evening)
        # A place may bring its own sky light and night light, as the Atrium's warm hemisphere light.
        var sky := Color(_environment.get("ambient_color", "#c9e3ff"))
        env.ambient_light_color = sky.lerp(Color("ffd5c0"), sweet * .9).lerp(Color(_environment.get("night_color", "#8089d6")), night)
        # The Atrium's warm sky light fills the shade at sunset, so shadowed streets stay warm, not blue.
        env.ambient_light_energy *= lerpf(1., 1.6, sweet * (1. - night))
    if _environment.has("exposure"): env.tonemap_exposure = _environment.exposure + evening * .125
    if _environment.has("sun_color"):
        light.daylight.light_color = Color(_environment.sun_color).lerp(Color("ffbb6e"), sweet * .84).lerp(Color("b4caff"), evening * evening)
    if _environment.has("sun"): light.daylight.light_energy = _environment.sun * (1. - evening * .832)
    # The Atrium's sunset sun is low, orange and strong; at night it fades out.
    if not _environment.is_empty():
        light.daylight.light_color = light.daylight.light_color.lerp(Color("ffaa5e"), sweet * .85)
        light.daylight.light_energy *= lerpf(1., 1.4, sweet) * (1. - evening * evening * .5)
    if is_instance_valid(_panorama): _panorama.set_time(evening)


## The panorama painting, loaded once. Null when the place has none or it can't be read.
func _panorama_image() -> Image:
    if _painting or not _panorama_bytes.is_valid(): return _painting
    var bytes: PackedByteArray = _panorama_bytes.call()
    _panorama_bytes = Callable()
    var image := Image.new()
    if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK: return null
    if image.get_width() > PANORAMA_MAX.x or image.get_height() > PANORAMA_MAX.y or image.get_width() < 256 or image.get_height() < 64:
        return null
    image.convert(Image.FORMAT_RGB8)
    image.generate_mipmaps()
    _painting = image
    return _painting


func decorate(_node: Node3D, _item: Dictionary) -> void:
    pass


func draw_directory(root: Control) -> void:
    U.wrap(U.txt(root, L10n.text("Walk around, play and build here.") if _buildable else L10n.text("Walk around and play here. Building stays on the island."), U.BODY, U.SOFT))
    U.button(root, L10n.text("Return to the start"), _app.locations.choose.bind(id, area), U.FACE, U.INK, "location", U.TOOL).name = "PlaceStart"


# Import the GLB once and copy it for each visit.
## Where vehicles may drive, from the package's drive map: a top-down PNG covering the place,
## light where the ground is open and dark at buildings, rocks and water. Without one, anywhere.
func drivable(at: Vector2, radius := 0.) -> bool:
    return _open_on(_drive_map(), at, radius)


## Where people may walk, from the package's walk map: the same kind of PNG, light at floors,
## paths and doorways and dark at walls, glass, rails, big furniture and water. Without one, anywhere.
func walkable(at: Vector2, radius := 0.) -> bool:
    return _open_on(_walk_map(), at, radius)


func has_walk_map() -> bool:
    return _walk_map() != null


## The walk map itself (L8, light where people may walk), for route planning. Null without one.
func walk_map_image() -> Image:
    return _walk_map()


## Half the place's size in metres: the walk map covers -walk_half() to walk_half().
func walk_half() -> Vector2:
    return _half


func _open_on(map: Image, at: Vector2, radius: float) -> bool:
    if not map: return true
    for offset: Vector2 in [Vector2.ZERO, Vector2(radius, 0.), Vector2(-radius, 0.), Vector2(0., radius), Vector2(0., -radius)]:
        var point := at + offset
        var u := (point.x + _half.x) / (_half.x * 2.)
        var v := (point.y + _half.y) / (_half.y * 2.)
        if u < 0. or u >= 1. or v < 0. or v >= 1.: return false
        if map.get_pixel(int(u * map.get_width()), int(v * map.get_height())).r < .5: return false
    return true


func has_drive_map() -> bool:
    return _drive_map() != null


func _drive_map() -> Image:
    if _drive or not _drive_bytes.is_valid(): return _drive
    _drive = _load_map(_drive_bytes.call())
    _drive_bytes = Callable()
    return _drive


func _walk_map() -> Image:
    if _walk or not _walk_bytes.is_valid(): return _walk
    _walk = _load_map(_walk_bytes.call())
    _walk_bytes = Callable()
    return _walk


# A map is a PNG from 2 to 1024 pixels a side; anything else is ignored.
static func _load_map(bytes: PackedByteArray) -> Image:
    var image := Image.new()
    if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK: return null
    if image.get_width() > DRIVE_MAP_MAX or image.get_height() > DRIVE_MAP_MAX or image.get_width() < 2 or image.get_height() < 2:
        return null
    image.convert(Image.FORMAT_L8)
    return image


## The scenery's roofs, canopies and ceilings: faces close to level, at least ROOF_LOW
## above the ground, in the place's own frame. Built once, while the place loads.
func ceilings() -> TriangleMesh:
    if _ceilings_built: return _ceilings
    _ceilings_built = true
    var scenery := _template()
    if not scenery: return null
    var faces := PackedVector3Array()
    var pending: Array = [[scenery, Transform3D.IDENTITY]]
    while not pending.is_empty():
        var entry: Array = pending.pop_back()
        var node: Node = entry[0]
        var frame: Transform3D = entry[1]
        if node is Node3D: frame = frame * node.transform
        if node is MeshInstance3D and node.mesh:
            var raw: PackedVector3Array = node.mesh.get_faces()
            for i in range(0, raw.size() - 2, 3):
                var a: Vector3 = frame * raw[i]
                var b: Vector3 = frame * raw[i + 1]
                var c: Vector3 = frame * raw[i + 2]
                if minf(a.y, minf(b.y, c.y)) < ROOF_LOW: continue
                var normal := (b - a).cross(c - a)
                if normal.length_squared() < 1e-10 or absf(normal.normalized().y) < ROOF_LEVEL: continue
                faces.append(a)
                faces.append(b)
                faces.append(c)
        for child: Node in node.get_children(): pending.append([child, frame])
    if faces.is_empty(): return null
    _ceilings = TriangleMesh.new()
    if not _ceilings.create_from_faces(faces): _ceilings = null
    return _ceilings


func _template() -> Node3D:
    if not _scenery:
        var loaded := Assets.model(_bytes.call(), Assets.PLACE)
        _scenery = loaded.get("scene")
    return _scenery
