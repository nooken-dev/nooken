extends RefCounted
## Read live preferences once per layout. The native grid uses whole physical
## pixels for the desktop, the settings preview and snap hit tests.
const Config = preload("res://config/game_config.gd")
const MIN_FRAME := Vector2(208, 134)


static func margin() -> float:
    return Config.number("desktop.layout", "margin_px", 10., 0., 64.)


static func tile_size() -> Vector2:
    return Config.vector2("desktop.layout", "preferred_tile_size_px", MIN_FRAME).clamp(Vector2(160, 96), Vector2(640, 480))


static func split_axis(room: Rect2, count: int) -> int:
    return ClassDB.class_call_static(&"LandsideGrid", &"split_axis", room, count)


static func split_ratio(room: Rect2, count: int, point: Vector2, gap: float = 10.) -> float:
    return ClassDB.class_call_static(&"LandsideGrid", &"split_ratio", room, count, point, gap, tile_size())


static func tiles(room: Rect2, ids: Array[int], gap: float = 10., ratio: float = .5) -> Dictionary:
    return ClassDB.class_call_static(&"LandsideGrid", &"tiles", room, ids, gap, ratio, tile_size())


static func snap(room: Rect2, point: Vector2, distance: float = 24., gap: float = 10.) -> Rect2:
    return ClassDB.class_call_static(&"LandsideGrid", &"snap", room, point, distance, gap, tile_size())
