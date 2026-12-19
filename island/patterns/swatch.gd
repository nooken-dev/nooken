extends BaseButton
## Slightly convex skeins with a contrasting ring and tick.
const U := preload("res://ui/paint.gd")
var dye := Color.WHITE
var selected := false
signal double_tapped


func _ready() -> void:
    U.watch_draw(self)


func setup(diameter: float, action: Callable) -> void:
    custom_minimum_size = Vector2.ONE*diameter
    U.connect_click(self, action)
    mouse_entered.connect(queue_redraw)
    mouse_exited.connect(queue_redraw)
    button_down.connect(queue_redraw)
    button_up.connect(queue_redraw)


func update(color: Color, active: bool, tip: String) -> void:
    dye = color
    selected = active
    tooltip_text = tip
    queue_redraw()


func _gui_input(e: InputEvent) -> void:
    if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.double_click:
        double_tapped.emit()


func _draw() -> void:
    var center := size*.5
    var active := selected or is_hovered()
    var r := minf(center.x,center.y)
    var offset := Vector2.DOWN * (2. if is_pressed() else (-1. if is_hovered() else .0))
    var c := center+offset
    var p := r*(.785 if active else .756)
    if active:
        draw_circle(c,r-.9,U.color(&"patterns.swatch_selected_border" if selected else &"patterns.swatch_hover_border"),true,-1.,true)
        draw_circle(c,r-3.5,U.color(&"patterns.swatch_ring"),true,-1.,true)
    draw_circle(c+Vector2(0.,1.1),p+.6,U.color(&"patterns.swatch_shadow"),true,-1.,true)
    draw_circle(c,p,dye.darkened(.195),true,-1.,true)
    var face := c - Vector2(0.,1.4)
    draw_circle(face,p-.81,dye,true,-1.,true)
    draw_arc(face,p-3.,-2.401,-1.219,12,U.color(&"patterns.swatch_shine"),2.,true)
    if selected:
        var mark := U.color(&"patterns.swatch_check_on_light" if dye.srgb_to_linear().get_luminance() > .38 else &"patterns.swatch_check_on_dark")
        var ticks := PackedVector2Array([face+Vector2(-.411,.0)*p,face+Vector2(-.133,.285)*p,face+Vector2(.405,-.295)*p])
        draw_polyline(ticks,mark,2.75,true)
