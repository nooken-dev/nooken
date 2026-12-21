extends Control
## Screen-space markings track the two picked positions in object space.
const U = preload("res://ui/paint.gd")
const Colors = preload("res://plugins/external/snapmaker/colors.gd")
var points := PackedVector2Array()
var caption := ""

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    clip_contents = true
    U.fill(self)
    U.watch_draw(self)

func _draw() -> void:
    if points.is_empty():
        return
    if points.size() == 2:
        draw_line(points[0], points[1], U.color(&"plugins.puffin.snapmaker.ruler_edge"), 5.0, true)
        draw_dashed_line(points[0], points[1], U.color(&"plugins.puffin.snapmaker.ruler_line"), 3.0, 8.0)
    for p in points:
        draw_circle(p, 9, U.color(&"plugins.puffin.snapmaker.ruler_edge"), true, -1.0, true)
        draw_circle(p, 6, U.color(&"plugins.puffin.snapmaker.ruler_point_border"), true, -1.0, true)
        draw_circle(p, 4, U.color(&"plugins.puffin.snapmaker.ruler_point"), true, -1.0, true)
    if not caption.is_empty() and points.size() == 2:
        var at := (points[0] + points[1]) * 0.5
        if points[0].distance_to(points[1]) < 160.0:
            at.y -= 32.0
        var px := U.px(U.BODY)
        var width := U.font(U.HEAVY).get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + U.px(U.MD) * 2.0
        var rect := Rect2(at - Vector2(width * 0.5, 17), Vector2(width, 34))
        draw_style_box(U.plate(&"plugins.puffin.snapmaker.ruler_label_background",U.R_CONTROL,0,0,2,Colors.CLEAR,0,false),rect)
        draw_string(U.font(U.HEAVY), rect.position + Vector2(0, 23), caption, HORIZONTAL_ALIGNMENT_CENTER,
            width, px, U.foreground(&"plugins.puffin.snapmaker.ruler_label"))
