extends Control
## Saturation/value field with a continuous hue ribbon and HSV handles.
signal picked(value: Color)
const U := preload("res://ui/paint.gd")
var _h := 0.
var _s := 0.
var _v := 0.
var _area := Rect2()
var _band := Rect2()
var _drag := 0
var _tint: GradientTexture2D
var _shade: GradientTexture2D
var _rainbow: GradientTexture2D


func _gradient(colors: PackedColorArray, horizontal: bool) -> GradientTexture2D:
    var t := GradientTexture2D.new()
    t.width = 256 if horizontal else 1
    t.height = 1 if horizontal else 180
    t.gradient = Gradient.new()
    var offsets := PackedFloat32Array()
    for i in colors.size():
        offsets.append(float(i)/(colors.size()-1))
    t.gradient.offsets = offsets
    t.gradient.colors = colors
    t.fill_to = Vector2.RIGHT if horizontal else Vector2.DOWN
    return t


func _ready() -> void:
    U.watch_draw(self)


func setup(value: Color) -> void:
    custom_minimum_size = Vector2(284,226)
    mouse_default_cursor_shape = CURSOR_CROSS
    _tint = _gradient([Color.WHITE,Color.RED],true)
    _shade = _gradient([Color(0.,0.,0.,0.),Color.BLACK],false)
    var hues := PackedColorArray()
    for i in 7:
        hues.append(Color.from_hsv(i/6.,1.,1.))
    _rainbow = _gradient(hues,true)
    choose(value)


func choose(value: Color) -> void:
    if value.s > .0:
        _h = value.h
    _s = value.s
    _v = value.v
    _tint.gradient.set_color(1,Color.from_hsv(_h,1.,1.))
    queue_redraw()


func color() -> Color:
    return Color.from_hsv(_h,_s,_v)


func _handle(at: Vector2, tint: Color) -> void:
    draw_circle(at,10.,U.color(&"patterns.mixer_handle_outer"),true,-1.,true)
    draw_circle(at,8.5,U.color(&"patterns.mixer_handle_inner"),true,-1.,true)
    draw_circle(at,5.7,tint,true,-1.,true)


func _draw() -> void:
    _area = Rect2(6.,7.,size.x-12.,size.y-58.)
    _band = Rect2(6.,size.y-33.,size.x-12.,24.)
    for item in [_area,_band]:
        draw_rect(item.grow(1.),U.color(&"patterns.mixer_panel_border"))
    draw_texture_rect(_tint,_area,false)
    draw_texture_rect(_shade,_area,false)
    draw_texture_rect(_rainbow,_band,false)
    _handle(_area.position+_area.size*Vector2(_s,1.-_v),color())
    _handle(_band.position+_band.size*Vector2(_h,.5),Color.from_hsv(_h,1.,1.))


func _gui_input(e: InputEvent) -> void:
    if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
        _drag = 0
        if e.pressed:
            if _area.grow(7.).has_point(e.position):
                _drag = 1
            elif _band.grow(7.).has_point(e.position):
                _drag = 2
    elif not e is InputEventMouseMotion:
        return
    if not _drag:
        return
    var ratio: Vector2 = ((e.position-_area.position)/_area.size).clamp(Vector2.ZERO,Vector2.ONE)
    if _drag == 1:
        _s = ratio.x
        _v = 1.-ratio.y
    else:
        _h = ratio.x
        _tint.gradient.set_color(1, Color.from_hsv(_h,1.,1.))
    picked.emit(color())
    queue_redraw()
