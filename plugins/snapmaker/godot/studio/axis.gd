extends Control
## Same coordinate convention as the measurements, even with a Y-up OBJ.

const U = preload("res://ui/paint.gd")
const Colors = preload("res://plugins/external/snapmaker/colors.gd")
const AXES = [&"plugins.puffin.snapmaker.axis_x", &"plugins.puffin.snapmaker.axis_y", &"plugins.puffin.snapmaker.axis_z"]
var basis := Basis.IDENTITY

func _ready() -> void:
    U.watch_draw(self)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    custom_minimum_size = Vector2(122, 122)

func _draw() -> void:
    var order := [0, 1, 2]
    order.sort_custom(func(a, b): return basis[a].z < basis[b].z)
    var center := size * 0.5
    for i in order:
        var ray: Vector3 = basis[i]
        if ray.z < -0.999:
            continue
        var tint := U.color(AXES[i])
        var endpoint := center + Vector2(ray.x, -ray.y) * 43.0
        draw_line(center, endpoint, Color(tint, 0.72), 3.8, true)
        draw_circle(endpoint, 14.0, U.color(&"plugins.puffin.snapmaker.axis_outline"), true, -1.0, true)
        draw_circle(endpoint, 12.0, tint, true, -1.0, true)
        draw_string(U.font(U.HEAVY), endpoint + Vector2(-12, 5.2), L10n.text("XYZ")[i],
            HORIZONTAL_ALIGNMENT_CENTER, 24, U.px(U.CAPTION), U.foreground(&"plugins.puffin.snapmaker.axis_letter"))
