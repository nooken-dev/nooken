extends RefCounted
## The native strip keeps columns, stacked rows and scroll targets per workspace.
## Frame coordinates are in work-area pixels before the animated viewport shift.
const Layout = preload("res://desktop/window_layout.gd")

var _strip = ClassDB.instantiate(&"LandsideScrolling")
var columns: Array[Dictionary]:
    get: return _strip.columns()
var frames: Dictionary:
    get: return _strip.frames()
var offset: float:
    get: return _strip.offset()
    set(value): _strip.set_offset(value)


func layout(room: Rect2, ids: Array[int], shown: Array[int], focused: int, gap: float) -> Dictionary:
    return _strip.layout(room, ids, shown, focused, gap, Layout.tile_size())


func visible_ids(at: float) -> Array[int]:
    return _strip.visible_ids(at)


func panning() -> bool:
    return _strip.panning()


func button(event: InputEventMouseButton, modified: bool, density: Vector2, displayed: float, selected: int) -> Dictionary:
    return _strip.button(event.button_index, event.pressed, modified, event.shift_pressed,
        event.position, density, displayed, selected)


func pan_to(x: float, density: float) -> float:
    return _strip.pan_to(x, density)


func cancel_pan(selected: int) -> bool:
    return _strip.cancel_pan(selected)


func fit_width(width: float) -> float:
    return _strip.fit_width(width)


func clamp_offset(value: float) -> float:
    return _strip.clamp_offset(value)


func reveal(id: int) -> float:
    return _strip.reveal(id)


func nearest_visible(id: int, candidates: Array[int] = []) -> int:
    return _strip.nearest_visible(id, candidates)


func remove(id: int) -> void:
    _strip.remove(id)


func neighbor(id: int, step: Vector2) -> int:
    return _strip.neighbor(id, step)


func move_column(id: int, other: int) -> void:
    _strip.move_column(id, other)


func swap(id: int, other: int) -> void:
    _strip.swap(id, other)


func toggle_stack(id: int) -> bool:
    return _strip.toggle_stack(id)


func resize(id: int, axis: int, amount: float) -> bool:
    return _strip.resize(id, axis, amount)
