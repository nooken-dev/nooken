extends Node

const ID := "puffin.star_chime"
const MANIFEST := {"id": ID, "name": "Star Chime", "version": "1.0.0",
    "description": "Hold the left mouse button on open ground and draw a five-point star in one stroke. Release to hear a chime.",
    "permissions": []}

const MIN_SPAN_PIXELS := 32.
const CLOSE_RATIO := .21
const CORNER_RATIO := .065


func activate(app, manager) -> void:
    manager.add_hook(ID, &"walking_path_drawn", _on_stroke.bind(app.sound))


func deactivate() -> void:
    pass


func _on_stroke(points: PackedVector2Array, sound: Node) -> void:
    if is_star(points):
        sound.cue("star_chime")


static func is_star(points: PackedVector2Array) -> bool:
    if points.size() < 6: return false
    var bounds := Rect2(points[0], Vector2.ZERO)
    for point: Vector2 in points:
        bounds = bounds.expand(point)
    var span := maxf(bounds.size.x, bounds.size.y)
    if span < MIN_SPAN_PIXELS or minf(bounds.size.x, bounds.size.y) < span * .44:
        return false
    if points[0].distance_to(points[-1]) > span * CLOSE_RATIO:
        return false

    # Close a small gap before simplifying the edges to their main corners.
    var closed := points.duplicate()
    closed[-1] = closed[0]
    var corners := PackedVector2Array()
    var tolerance := span * CORNER_RATIO
    _corners(closed, 0, closed.size() - 1, tolerance * tolerance, corners)
    if corners.size() < 5: return false
    # The press can be halfway along an edge instead of at a corner.
    var seam := Geometry2D.get_closest_point_to_segment(corners[0], corners[-1], corners[1])
    if seam.distance_to(corners[0]) <= tolerance:
        corners.remove_at(0)
    if corners.size() == 5:
        return _pentagram(corners)
    return corners.size() == 10 and _outline(corners)


static func _corners(points: PackedVector2Array, first: int, last: int,
        tolerance_squared: float, corners: PackedVector2Array) -> void:
    var farthest := -1
    var error := tolerance_squared
    for i in range(first + 1, last):
        var on_edge := Geometry2D.get_closest_point_to_segment(points[i], points[first], points[last])
        var distance := points[i].distance_squared_to(on_edge)
        if distance > error:
            farthest = i
            error = distance
    if farthest == -1:
        corners.append(points[first])
        return
    _corners(points, first, farthest, tolerance_squared, corners)
    _corners(points, farthest, last, tolerance_squared, corners)


static func _pentagram(corners: PackedVector2Array) -> bool:
    # Every pair of non-neighboring edges crosses in a five-point star.
    for i in 5:
        if Geometry2D.segment_intersects_segment(corners[i], corners[(i + 1) % 5],
                corners[(i + 2) % 5], corners[(i + 3) % 5]) == null:
            return false
    return true


static func _outline(corners: PackedVector2Array) -> bool:
    var center := Vector2.ZERO
    for point: Vector2 in corners:
        center += point
    center /= corners.size()
    var first := corners[0] - center
    var next := corners[1] - center
    var direction := signf(first.cross(next))
    var outer_parity := 0 if first.length_squared() > next.length_squared() else 1
    var shortest_tip := INF
    var farthest_valley := 0.
    for i in corners.size():
        var arm := corners[i] - center
        var turn := arm.angle_to(corners[(i + 1) % corners.size()] - center) * direction
        if turn < .14 or turn > 1.18: return false
        if i % 2 == outer_parity:
            shortest_tip = minf(shortest_tip, arm.length())
        else:
            farthest_valley = maxf(farthest_valley, arm.length())
    return farthest_valley < shortest_tip * .85
