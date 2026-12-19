extends Control
## The framing handle is the image itself. Drag, turn the wheel, or use the
## buttons for the exact same crop. The original image remains untouched.
const Photo := preload("res://patterns/photo.gd")
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const SECTION := "photo.fabric_crop"
signal reframed
var source: Image
var _texture: ImageTexture
var window: Rect2i
var zoom := 1.
var dragging := false


func _ready() -> void:
    U.watch_draw(self)
    Config.watch(self,[SECTION],_apply_zoom_bounds)


func setup(photo: Image) -> void:
    source = photo
    _texture = ImageTexture.create_from_image(photo)
    mouse_default_cursor_shape = CURSOR_DRAG
    custom_minimum_size = Vector2.ONE*317
    reset()


func reset() -> void:
    zoom = _clamp_zoom(1.)
    window = Photo.crop(source.get_size(), Vector2.ZERO, zoom)
    queue_redraw()
    reframed.emit()


func magnify(inward: bool) -> void:
    var step := Config.number(SECTION,"zoom_step",.25,.01,2.)
    _set_zoom(zoom + step if inward else zoom - step)


func _clamp_zoom(scale: float) -> float:
    var minimum := Config.number(SECTION,"min_zoom",1.,1.,12.)
    var maximum := Config.number(SECTION,"max_zoom",4.,1.,12.)
    return clampf(scale,minimum,maximum) if minimum <= maximum else clampf(scale,1.,4.)


func _apply_zoom_bounds() -> void:
    if source and not dragging: _set_zoom(zoom)


func _set_zoom(target: float) -> void:
    var next := _clamp_zoom(target)
    if next == zoom:
        return
    zoom = next
    var center := Vector2(window.position) + Vector2(window.size)*.5
    var side := Photo.crop(source.get_size(), Vector2.ZERO, zoom).size
    var at := Vector2i((center-Vector2(side)*.5).round()).clamp(Vector2i.ZERO, source.get_size()-side)
    window = Rect2i(at,side)
    queue_redraw()
    reframed.emit()


func _draw() -> void:
    draw_texture_rect_region(_texture, Rect2(Vector2.ZERO,size), Rect2(window))
    var bar := minf(size.x,size.y)*.105
    for x in [0,1]:
        for y in [0,1]:
            var a := size*Vector2(x,y)
            draw_line(a,a+Vector2((1-2*x)*bar,0.),U.color(&"patterns.crop_corner"),4.)
            draw_line(a,a+Vector2(0.,(1-2*y)*bar),U.color(&"patterns.crop_corner"),4.)


func _gui_input(e: InputEvent) -> void:
    if e is InputEventMouseButton:
        if e.button_index == MOUSE_BUTTON_LEFT:
            dragging = e.pressed
            if not dragging: _apply_zoom_bounds()
        if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            magnify(e.button_index == MOUSE_BUTTON_WHEEL_UP)
        accept_event()
    if e is InputEventMouseMotion and dragging:
        if not e.button_mask & MOUSE_BUTTON_MASK_LEFT:
            dragging = false
            _apply_zoom_bounds()
            return
        var limit := source.get_size()-window.size
        var step := Vector2i((e.relative/size*Vector2(window.size)).round())
        var next := (window.position-step).clamp(Vector2i.ZERO,limit)
        if window.position != next:
            window.position = next
            queue_redraw()
            reframed.emit()
        accept_event()
