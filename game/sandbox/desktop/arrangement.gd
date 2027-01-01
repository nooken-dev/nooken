extends RefCounted
## Retain the original desktop's split tree and scrolling columns for each sandbox workspace.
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
    var floating: Dictionary[int, bool] = {}
    var order: Array[int] = []
    var snaps: Dictionary[int, Vector2] = {}

    func select(value: String) -> void:
        mode = value
        if mode == "floating": return
        last_tiled = mode
        floating.clear()
        if mode == "dwindle" and not splits and ClassDB.class_exists(&"NookenDwindle"):
            splits = Split.new()
            splits.root_ratio = ratio()
        if mode == "niri" and not strip and ClassDB.class_exists(&"NookenScrolling"):
            strip = Scroll.new()

    func project(area: Rect2, live: Array[int], shown: Array[int], focus: int, density: Vector2) -> Dictionary:
        var frames := {}
        match mode:
            "dwindle":
                if splits:
                    var hidden := live.filter(func(id: int): return id not in shown)
                    frames = splits.layout(area, live, focus, gap(), hidden)
                else:
                    frames = grid(area, shown)
            "niri":
                if strip:
                    frames = strip.layout(area, live, shown, focus, gap())
                else:
                    frames = grid(area, shown)
            "tiled":
                order.assign(order.filter(func(id: int): return id in live))
                for id: int in live:
                    if id not in order: order.append(id)
                var ordered: Array[int] = order.filter(func(id: int): return id in shown)
                frames = grid(area, ordered)
        for id: int in frames:
            var bounds: Rect2 = frames[id]
            frames[id] = Rect2(bounds.position / density, bounds.size / density)
        return frames

    func forget(id: int) -> void:
        floating.erase(id)
        snaps.erase(id)
        order.erase(id)
        if splits: splits.remove(id)
        if strip: strip.remove(id)

    func swap(first: int, second: int) -> void:
        if first == second: return
        match mode:
            "dwindle":
                if splits: splits.swap(first, second)
            "niri":
                if strip: strip.swap(first, second)
            "tiled":
                var a := order.find(first)
                var b := order.find(second)
                if a >= 0 and b >= 0:
                    order[a] = second
                    order[b] = first

    func neighbor(id: int, direction: Vector2, frames: Dictionary) -> int:
        if mode == "niri" and strip and strip.frames.has(id):
            return strip.neighbor(id, direction)
        if ClassDB.class_exists(&"NookenDwindle"):
            return ClassDB.class_call_static(&"NookenDwindle", &"neighbor_in", frames, id, direction)
        return -1


    static func gap() -> float:
        return Config.number("desktop.layout", "tile_gap_px", 12., 0., 48.)


    static func ratio() -> float:
        return Config.number("desktop.layout", "initial_split_fraction", .5, .2, .8)


    static func grid(area: Rect2, ids: Array[int]) -> Dictionary:
        if ids.is_empty(): return {}
        if ClassDB.class_exists(&"NookenGrid"):
            return Layout.tiles(area, ids, gap(), ratio())
        # Allow the scene to open for layout work without the native extension.
        var result := {}
        var columns := ceili(sqrt(ids.size()))
        var rows := ceili(float(ids.size()) / columns)
        var stride := (area.size + Vector2.ONE * gap()) / Vector2(columns, rows)
        for i in ids.size():
            var at := Vector2(i % columns, floori(float(i) / columns)) * stride
            result[ids[i]] = Rect2(area.position + at.ceil(), (stride - Vector2.ONE * gap()).floor())
        return result

var _desks: Dictionary[int, DeskLayout] = {}


func desk(workspace: int) -> DeskLayout:
    if not _desks.has(workspace): _desks[workspace] = DeskLayout.new()
    return _desks[workspace]


static func snap_preview(area: Rect2, point: Vector2, density: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true) or not ClassDB.class_exists(&"NookenGrid"):
        return Rect2()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    return _snap(area, point, density, distance)


static func snap_area(area: Rect2, edges: Vector2, density: Vector2) -> Rect2:
    if not ClassDB.class_exists(&"NookenGrid"): return Rect2()
    return _snap(area, area.get_center() + edges * area.size * .5, density, 2.)


static func _snap(area: Rect2, point: Vector2, density: Vector2, distance: float) -> Rect2:
    var rect := Layout.snap(Rect2(area.position * density, area.size * density), point * density, distance, DeskLayout.gap())
    return Rect2(rect.position / density, rect.size / density)
