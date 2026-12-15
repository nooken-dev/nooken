extends Control
## Same coordinate convention as the measurements, even with a Y-up OBJ.

const U = preload("res://ui/paint.gd")
const AXES = [Color("c95147"), Color("0d8070"), Color("436caa")]
var basis := Basis.IDENTITY

func _ready() -> void:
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
        var tint: Color = AXES[i]
        var endpoint := center + Vector2(ray.x, -ray.y) * 43.0
        draw_line(center, endpoint, Color(tint, 0.72), 3.8, true)
        draw_circle(endpoint, 14.0, Color(1, 1, 0.97, 0.85), true, -1.0, true)
        draw_circle(endpoint, 12.0, tint, true, -1.0, true)
        draw_string(U.font(950), endpoint + Vector2(-12, 5.2), "XYZ"[i],
            HORIZONTAL_ALIGNMENT_CENTER, 24, 15, U.WHITE)
