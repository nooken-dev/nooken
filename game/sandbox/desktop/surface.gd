extends Control
## Draw the latest complete client buffer. Input uses the same destination
## and native crop as the texture, including while new pixels are in flight.
const Surface := preload("res://desktop/monitor_surface.gd")
const Status := preload("res://desktop/window_status.gd")
# Match the shared desktop's live Wayland resize cadence.
const LIVE_RESIZE_MS := 33
const RESIZE_STALL_MS := LIVE_RESIZE_MS * 3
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
var _resizable := false
var _requested := Vector2i.ZERO
var _target_size := Vector2i.ZERO
var _resize_after := 0
var _last_resize_at := -RESIZE_STALL_MS
var _attempted := false
var _resizing := false
var _deferred_resize := false


func setup(controller, id: int) -> void:
    host = controller
    slot = id
    name = "Surface"
    mouse_filter = MOUSE_FILTER_STOP
    focus_mode = FOCUS_CLICK
    mouse_exited.connect(_leave)
    add_child(_status)
    resized.connect(_fit)


func update_client(info: Dictionary, texture: Texture2D, live_resize := false,
        transitioning := false, moving_room := false) -> void:
    var pixels := Vector2i(texture.get_size()) if texture else Vector2i.ZERO
    var calculator: bool = info.get("calculator", false)
    var dpi := float(info.get("dpi", 96)) if calculator else 96.
    var resizable: bool = info.get("resizable", false)
    if _image != texture or _buffer_size != pixels or _calculator != calculator or _buffer_dpi != dpi \
            or _resizable != resizable:
        _image = texture
        _buffer_size = pixels
        _calculator = calculator
        _buffer_dpi = dpi
        _resizable = resizable
        source = Surface.source_rect(info, pixels) if _image else Rect2i()
        _fit()
    if not source.has_area():
        _status.present(L10n.text("Connecting…"))
    else:
        _status.hide()
    if _resizable and source.has_area():
        _update_size(live_resize, transitioning, moving_room)
    else:
        _requested = Vector2i.ZERO
        _target_size = Vector2i.ZERO
        _resizing = false
        _deferred_resize = false


func defer_work_area_resize() -> void:
    _deferred_resize = true


func _update_size(live_resize: bool, transitioning: bool, moving_room: bool) -> void:
    if moving_room and not live_resize:
        _deferred_resize = true
        return
    var density := Vector2(get_window().size) / get_viewport_rect().size
    var extent := Vector2i((size * density).round())
    if extent.x <= 0 or extent.y <= 0: return
    var pixels := extent + _buffer_size - source.size
    var now := Time.get_ticks_msec()
    var released := not live_resize and (_resizing or (_deferred_resize and pixels != _target_size))
    _resizing = live_resize
    _deferred_resize = false
    if pixels != _target_size:
        _target_size = pixels
        _attempted = false
        _resize_after = now + RESIZE_SETTLE_MS
    if released:
        _attempted = false
        _resize_after = now
    if _attempted or pixels == _requested: return

    # The feed acknowledges a request only when it publishes that size.
    # An outstanding different size can still undo the currently shown size.
    var pending: Vector2i = host.feeds.pending_resizes.get(slot, {}).get("pixels", Vector2i.ZERO)
    if pixels == pending or (pending == Vector2i.ZERO and pixels == _buffer_size):
        _requested = pixels
        return

    if live_resize:
        # Move on after a short wait when a slow or constrained client never
        # publishes the exact size. Each request uses the newest geometry.
        var interval := LIVE_RESIZE_MS if pending == Vector2i.ZERO else RESIZE_STALL_MS
        if now < _last_resize_at + interval: return
    elif not transitioning and now < _resize_after:
        return

    _attempted = true
    _last_resize_at = now
    var reply: Dictionary = host.feeds.resize_client(slot, pixels)
    if reply.get("requested", false): _requested = pixels


func present_scale(stretch: Vector2) -> void:
    if _frame_scale == stretch: return
    _frame_scale = stretch.max(Vector2.ONE * .001)
    if not _resizable and source.has_area(): _fit()


func _fit() -> void:
    display = Rect2()
    if source.has_area():
        if _resizable:
            display = Rect2(Vector2.ZERO, size)
        else:
            # Lock fixed-size content to its aspect ratio as the frame moves.
            var native_size := Vector2(source.size)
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
    # Give secondary client presses the same keyboard focus as a primary press.
    if event is InputEventMouseButton and event.pressed and event.button_index in [
            MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
        grab_focus()
    if event is InputEventPanGesture:
        host.feeds.scroll(slot, event, at, event.delta)
    elif event is InputEventMouseMotion and host.feeds.active != slot:
        host.feeds.cursor.hover(slot, at)
    else:
        host.pointer(slot, event, at, get_global_transform_with_canvas() * event.position)
