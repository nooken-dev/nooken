extends Node
## A walk-only place from a plugin package. Its scenery is the package's GLB.
## Nothing can be built there, so a save never depends on the package.
const Assets := preload("res://plugins/host/assets.gd")
const U := preload("res://ui/paint.gd")

var id: String
var area: String
var _app
var _bytes: Callable
var _scenery: Node3D


## Register the place with walking and Travel. Returns a problem, or "" once it is ready.
func setup(app, key: String, item: Dictionary, bytes: Callable) -> String:
    _app = app
    _bytes = bytes
    id = key
    area = "@" + key.replace(".", "_").replace(":", "_").replace("-", "_")
    var half := Vector2(item.size[0], item.size[1]) / 2.
    var problem: String = app.db.native.add_place(area, half)
    if not problem.is_empty(): return problem
    app.locations.register(self, {"id": id, "name": item.name, "icon": "location", "area": area,
        "spawn": Vector2(0., maxf(0., half.y - 1.5))}, {area: {"name": item.name, "size": half}})
    return ""


func teardown() -> void:
    _app.locations.remove(id)
    _app.db.native.remove_place(area)
    if _scenery: _scenery.free()


func prepare() -> String:
    return "" if _template() else "Couldn’t load this place."


func build_interior(stage) -> void:
    var scenery := _template()
    if scenery: stage.room_shell.add_child(scenery.duplicate())


func decorate(_node: Node3D, _item: Dictionary) -> void:
    pass


func draw_directory(root: Control) -> void:
    U.wrap(U.txt(root, "Walk around and play here. Building stays on the island.", U.BODY, U.SOFT))
    U.button(root, "Return to the start", _app.locations.choose.bind(id, area), U.FACE, U.INK, "location", U.TOOL).name = "PlaceStart"


# Import the GLB once and copy it for each visit.
func _template() -> Node3D:
    if not _scenery:
        var loaded := Assets.model(_bytes.call(), Assets.PLACE)
        _scenery = loaded.get("scene")
    return _scenery
