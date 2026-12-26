extends RefCounted
## One native split tree per workspace. Godot reads snapshots after layout
## and forwards pointer, keyboard and saved preference changes in physical pixels.
const Layout = preload("res://desktop/window_layout.gd")

var _tree = ClassDB.instantiate(&"LandsideDwindle")
var dividers: Array[Dictionary]:
    get: return _tree.dividers()
var next_axis: int:
    get: return _tree.next_axis()
    set(value): _tree.set_next_axis(value)
var root_ratio: float:
    get: return _tree.root_ratio()
    set(value): _tree.set_root_ratio(value)


func clear() -> void:
    _tree.clear()


func focus(slot: int) -> void:
    _tree.focus(slot)


func remove(slot: int) -> bool:
    return _tree.remove(slot)


func layout(room: Rect2, ids: Array, focused: int = -1, gap: float = 10., hidden: Array = []) -> Dictionary:
    return _tree.layout(room, ids, focused, gap, hidden, Layout.tile_size())


func drag(id: int, point: Vector2) -> bool:
    return _tree.drag(id, point)


func reset(id: int) -> bool:
    return _tree.reset(id)


func toggle_split(slot: int) -> bool:
    return _tree.toggle_split(slot)


func resize(slot: int, direction: Vector2, pixels: float) -> bool:
    return _tree.resize(slot, direction, pixels)


func resize_by(slot: int, axis: int, pixels: float) -> bool:
    return _tree.resize_by(slot, axis, pixels)


func swap(first: int, second: int) -> bool:
    return _tree.swap(first, second)


func swap_direction(slot: int, direction: Vector2) -> bool:
    return _tree.swap_direction(slot, direction)


func neighbor(slot: int, direction: Vector2) -> int:
    return _tree.neighbor(slot, direction)


func neighbor_in(frames: Dictionary, slot: int, direction: Vector2) -> int:
    return ClassDB.class_call_static(&"LandsideDwindle", &"neighbor_in", frames, slot, direction)
