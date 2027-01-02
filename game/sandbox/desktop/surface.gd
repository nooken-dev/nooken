extends Control
## Preserve the client's aspect ratio during asynchronous resize. Input always
## uses the rectangle of the current buffer, including the host's client crop.
const Surface := preload("res://desktop/monitor_surface.gd")
const Status := preload("res://desktop/window_status.gd")
const RESIZE_SETTLE_MS := 80

var host
var slot: int
var source := Rect2i()
var display := Rect2()
var _image: Texture2D
var _buffer_size := Vector2i.ZERO
var _frame_scale := Vector2.ONE
var _calculator := false
var _buffer_dpi := 96.
var _status := Status.new()
var _requested := Vector2i.ZERO
var _target_size := Vector2i.ZERO
var _resize_after := 0
var _resize_held := false


func setup(controller, id: int) -> void:
    host = controller
    slot = id
    name = "Surface"
    mouse_filter = MOUSE_FILTER_STOP
    mouse_exited.connect(_leave)
    add_child(_status)
    resized.connect(_fit)


func update_client(info: Dictionary, texture: Texture2D, allow_resize := true) -> void:
    var pixels := Vector2i(texture.get_size()) if texture else Vector2i.ZERO
    var calculator: bool = info.get("calculator", false)
    var dpi := float(info.get("dpi", 96)) if calculator else 96.
    if _image != texture or _buffer_size != pixels or _calculator != calculator or _buffer_dpi != dpi:
        _image = texture
        _buffer_size = pixels
        _calculator = calculator
        _buffer_dpi = dpi
        source = Surface.source_rect(info, pixels) if _image else Rect2i()
        _fit()
    if not source.has_area():
        _status.present(L10n.text("Connecting…"))
        _requested = Vector2i.ZERO
        return
    _status.hide()
    if info.get("resizable", false): _update_size(allow_resize)


func _update_size(allow_resize: bool) -> void:
    # Keep the current buffer fitted to the moving frame. Asking Firefox
    # to reflow and upload intermediate sizes competes with the same drag.
    if not allow_resize:
        _resize_held = true
        return
    var density := Vector2(get_window().size) / get_viewport_rect().size
    var pixels := Vector2i((size * density).round())
    var now := Time.get_ticks_msec()
    if pixels != _target_size:
        _target_size = pixels
        _resize_after = now + RESIZE_SETTLE_MS
    if _resize_held:
        # Release or finish an expansion with the latest size. External
        # output resizes still get the quiet interval above to settle.
        _resize_held = false
        _resize_after = now
    if pixels == _requested or pixels.x <= 0 or pixels.y <= 0 or now < _resize_after: return
    _requested = pixels
    # Returning to the displayed size can still supersede an older
    # configure that the client has yet to commit.
    var pending: Variant = host.feeds.pending_resizes.get(slot, {}).get("pixels")
    if pending != pixels and (pixels != _buffer_size or pending != null):
        host.feeds.resize_client(slot, pixels)


func present_scale(stretch: Vector2) -> void:
    if _frame_scale == stretch: return
    _frame_scale = stretch.max(Vector2.ONE * .001)
    _fit()


func _fit() -> void:
    display = Rect2()
    if source.has_area():
        var native_size := Vector2(source.size)
        # Lock the aspect ratio in displayed pixels while the frame moves.
        var available := size * _frame_scale
        var extent := (native_size * minf(available.x / native_size.x, available.y / native_size.y)).round()
        display = Rect2(((available - extent) * .5).round() / _frame_scale, extent / _frame_scale)
    else:
        _status.fit(Rect2(Vector2.ZERO, size), 0.)
    queue_redraw()

func _draw() -> void:
    if _image and display.has_area():
        draw_texture_rect_region(_image, display, Rect2(source))


func pixel(point: Vector2) -> Vector2i:
    var relative := (point - display.position) / display.size.max(Vector2.ONE)
    return source.position + Vector2i((relative * Vector2(source.size)).floor())


func _leave() -> void:
    if host.feeds.cursor.slot == slot: host.feeds.cursor.leave()


func _gui_input(event: InputEvent) -> void:
    if not event is InputEventMouse and not event is InputEventPanGesture: return
    if not display.has_point(event.position):
        _leave()
        return
    var at := pixel(event.position)
    if event is InputEventPanGesture:
        host.feeds.scroll(slot, event, at, event.delta)
    elif event is InputEventMouseMotion and host.feeds.active != slot:
        host.feeds.cursor.hover(slot, at)
    else:
        host.pointer(slot, event, at, get_global_transform_with_canvas() * event.position)
