extends Control
## Screen-space markings track the two picked positions in object space.
const U = preload("res://ui/paint.gd")
var points := PackedVector2Array()
var caption := ""

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    clip_contents = true
    U.fill(self)

func _draw() -> void:
    if points.is_empty():
        return
    if points.size() == 2:
        draw_line(points[0], points[1], U.DARK, 5.0, true)
        draw_dashed_line(points[0], points[1], U.SUN, 3.0, 8.0)
    for p in points:
        draw_circle(p, 9, U.DARK, true, -1.0, true)
        draw_circle(p, 6, U.WHITE, true, -1.0, true)
        draw_circle(p, 4, U.TANGERINE, true, -1.0, true)
    if not caption.is_empty() and points.size() == 2:
        var at := (points[0] + points[1]) * 0.5
        if points[0].distance_to(points[1]) < 160.0:
            at.y -= 32.0
        var width := U.font(910).get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 26.0
        var rect := Rect2(at - Vector2(width * 0.5, 17), Vector2(width, 34))
        draw_style_box(U.plate(U.DARK, 17, 0, 0, 2), rect)
        draw_string(U.font(910), rect.position + Vector2(0, 23), caption, HORIZONTAL_ALIGNMENT_CENTER,
            width, 18, U.WHITE)
