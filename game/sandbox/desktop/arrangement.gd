extends RefCounted
## Keep the island's native split tree and scrolling strip for each workspace.
## The same tile policy coordinates their projections and window commands.
const Layout := preload("res://desktop/window_layout.gd")
const Config := preload("res://config/game_config.gd")
const Split := preload("res://desktop/dwindle.gd")
const Scroll := preload("res://desktop/scrolling_tiles.gd")
const MODES := ["floating", "dwindle", "niri", "tiled"]


class DeskLayout:
    var mode := "floating"
    var last_tiled := "tiled"
    var splits: Split
    var strip: Scroll
    var ratio: float
    var bars: Array[Dictionary] = []
    var frames: Dictionary = {}
    var snaps: Dictionary[int, Vector2] = {}

    func _init(native: bool, initial_ratio: float) -> void:
        ratio = initial_ratio
        if not native: return
        splits = Split.new()
        splits.root_ratio = ratio
        strip = Scroll.new()

    func select(value: String) -> void:
        mode = value
        if mode != "floating": last_tiled = mode
        if mode == "dwindle" and splits: ratio = splits.root_ratio

    func unplace(id: int) -> void:
        snaps.erase(id)
        if splits: splits.remove(id)
        if strip: strip.remove(id)


var policy = ClassDB.instantiate(&"NookenTiles") if ClassDB.class_exists(&"NookenTiles") else null
var order: Array[int] = []
var _desks: Dictionary[int, DeskLayout] = {}
var _selected: DeskLayout


func desk(workspace: int) -> DeskLayout:
    if not _desks.has(workspace):
        var ratio := Config.number("desktop.layout", "initial_split_fraction", .5, .2, .8)
        _desks[workspace] = DeskLayout.new(policy != null, ratio)
    return _desks[workspace]


func add(id: int, transient := false) -> void:
    order.append(id)
    if policy and transient: policy.set_floating(id, true)


func forget(workspace: int, id: int) -> void:
    desk(workspace).unplace(id)
    order.erase(id)
    if policy: policy.remove(id)


func is_tile(id: int, tiled: bool) -> bool:
    return policy != null and policy.is_tile(id, tiled)


func project(workspace: int, room: Rect2, live: Array[int], shown: Array[int], selected: int,
        density: Vector2) -> Dictionary:
    if not policy: return {}
    var current := desk(workspace)
    if _selected != current:
        _selected = current
        policy.select(current.splits._tree, current.strip._strip)
    var layout: Dictionary = policy.calculate(current.mode, scale_rect(room, density), live, shown,
        selected, gap(), Layout.tile_size(), current.ratio)
    current.bars = layout.bars
    current.ratio = layout.ratio
    current.frames = _scale_frames(layout.frames, density)
    return current.frames


func resize_preview(point: Vector2, density: Vector2, offset: float) -> Dictionary:
    var preview: Dictionary = policy.resize_preview(point * density, offset)
    if preview: _scale_frames(preview.frames, density)
    return preview


static func _scale_frames(frames: Dictionary, density: Vector2) -> Dictionary:
    var scale := Vector2.ONE / density
    for id: int in frames:
        frames[id] = scale_rect(frames[id], scale)
    return frames


static func gap() -> float:
    return Config.number("desktop.layout", "tile_gap_px", 12., 0., 48.)


static func scale_rect(area: Rect2, density: Vector2) -> Rect2:
    return Rect2(area.position * density, area.size * density)


static func snap_preview(area: Rect2, point: Vector2, density: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true) or not ClassDB.class_exists(&"NookenGrid"):
        return Rect2()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    return _snap(area, point, density, distance)


static func snap_area(area: Rect2, edges: Vector2, density: Vector2) -> Rect2:
    if not ClassDB.class_exists(&"NookenGrid"): return Rect2()
    return _snap(area, area.get_center() + edges * area.size * .5, density, 2.)


static func _snap(area: Rect2, point: Vector2, density: Vector2, distance: float) -> Rect2:
    var rect := Layout.snap(scale_rect(area, density), point * density, distance, gap())
    return scale_rect(rect, Vector2.ONE / density)
