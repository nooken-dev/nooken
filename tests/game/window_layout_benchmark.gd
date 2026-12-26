extends SceneTree
## Headless public-adapter benchmark. The Linux runner checks output parity before timing.
const Grid = preload("res://desktop/window_layout.gd")
const Dwindle = preload("res://desktop/dwindle.gd")
const Scrolling = preload("res://desktop/scrolling_tiles.gd")
const ROOM := Rect2(10., 10., 1900., 1060.)
const GAP := 10.
const WARMUP := 100
const NATIVE_CLASSES := ["LandsideGrid", "LandsideDwindle", "LandsideScrolling"]

var slots: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
var hidden: Array[int] = []
var tree := Dwindle.new()
var strip := Scrolling.new()


func _initialize() -> void:
    var arguments := OS.get_cmdline_user_args()
    if arguments.size() != 2 or not arguments[0].is_valid_int() or not arguments[1].is_absolute_path():
        push_error("Expected a reflow count and an absolute output path")
        quit(1)
        return
    var count := arguments[0].to_int()
    if count < 0 or count % slots.size() != 0:
        push_error("Reflows must cover whole focus cycles")
        quit(1)
        return
    var available := []
    for component: String in NATIVE_CLASSES:
        if ClassDB.class_exists(component): available.append(component)
    var minimum := Grid.tile_size()
    var report := {
        "engine": Engine.get_version_info().string,
        "native_classes": available,
        "room": _rectangle(ROOM), "gap": GAP, "minimum": [minimum.x, minimum.y],
        "iterations": count, "warmup": WARMUP,
    }
    # Populate the retained tree and strip once, then keep both alive for every focus cycle.
    if _measure(WARMUP).is_empty():
        quit(1)
        return
    if count:
        report.elapsed_us = _measure(count)
        if report.elapsed_us.is_empty():
            quit(1)
            return
    report.geometry = _geometry()
    var output := FileAccess.open(arguments[1], FileAccess.WRITE)
    if not output:
        push_error("Cannot open the layout benchmark output")
        quit(1)
        return
    output.store_string(JSON.stringify(report, "", true, true))
    output.close()
    print("Layout benchmark completed ", "%d reflows per layout" % count if count else "geometry verification")
    quit()


func _measure(count: int) -> Dictionary:
    var grid_frames := 0
    var tree_frames := 0
    var strip_frames := 0
    var dividers := 0
    var started := Time.get_ticks_usec()
    for iteration in count:
        grid_frames += Grid.tiles(ROOM, slots, GAP, .5).size()
    var grid := Time.get_ticks_usec() - started
    started = Time.get_ticks_usec()
    for iteration in count:
        tree_frames += tree.layout(ROOM, slots, iteration % slots.size(), GAP, hidden).size()
        dividers += tree.dividers.size()
    var dwindle := Time.get_ticks_usec() - started
    started = Time.get_ticks_usec()
    for iteration in count:
        strip_frames += strip.layout(ROOM, slots, slots, iteration % slots.size(), GAP).size()
    var scrolling := Time.get_ticks_usec() - started
    var expected := count * slots.size()
    if grid_frames != expected or tree_frames != expected or strip_frames != expected or dividers != expected - count:
        push_error("Layout lost a frame or divider during the measured batch")
        return {}
    return {"grid": grid, "dwindle": dwindle, "scrolling": scrolling}


# Explicit coordinates preserve negative origins, odd pixels and dictionary traversal order.
static func _rectangle(frame: Rect2) -> Array:
    return [frame.position.x, frame.position.y, frame.size.x, frame.size.y]


static func _frames(layout: Dictionary) -> Array:
    var frames := []
    for slot: int in layout: frames.append([slot, _rectangle(layout[slot])])
    return frames


func _geometry() -> Dictionary:
    var result := {"grid": _frames(Grid.tiles(ROOM, slots, GAP, .5)), "dwindle": [], "scrolling": []}
    for focused in slots:
        var tiles := tree.layout(ROOM, slots, focused, GAP, hidden)
        var handles := []
        for divider: Dictionary in tree.dividers:
            handles.append({
                "id": divider.id, "axis": divider.axis, "rect": _rectangle(divider.rect),
                "area": _rectangle(divider.area), "ratio": divider.ratio, "min": divider.min, "max": divider.max,
            })
        result.dwindle.append({"focus": focused, "frames": _frames(tiles), "dividers": handles})
        var columns := strip.layout(ROOM, slots, slots, focused, GAP)
        result.scrolling.append({
            "focus": focused, "frames": _frames(columns), "columns": strip.columns, "offset": strip.offset,
        })
    return result
