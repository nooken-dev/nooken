extends Control
## Preserve the client's aspect ratio during asynchronous resize. Input always
## uses the rectangle of the current buffer, including the host's client crop.
const Surface := preload("res://desktop/monitor_surface.gd")
const Status := preload("res://desktop/window_status.gd")

var host
var slot: int
var source := Rect2i()
var display := Rect2()
var _image: Texture2D
var _status := Status.new()
var _requested := Vector2i.ZERO
var _resize_after := 0


func setup(controller, id: int) -> void:
    host = controller
    slot = id
    name = "Surface"
    mouse_filter = MOUSE_FILTER_STOP
    mouse_exited.connect(_leave)
    add_child(_status)
    resized.connect(_fit)


func update_client(info: Dictionary, texture: Texture2D) -> void:
    if _image != texture:
        _image = texture
        _fit()
    if not _image:
        var paused: bool = info.get("state") in ["paused", "minimized"]
        _status.present(L10n.text("Restore the app on your desktop to resume.") if paused else L10n.text("Connecting…"))
        return
    _status.hide()
    if not info.get("resizable", false): return
    var scale_factor := Vector2(get_window().size) / get_viewport_rect().size
    var pixels := Vector2i((size * scale_factor).round())
    if pixels == _requested or pixels.x <= 0 or pixels.y <= 0: return
    # Attaching an existing desktop window is a request to view it. Keep
    # its original placement until a resize, tile or maximize action.
    if not host.feeds.nested and not _requested and not host.tiled:
        _requested = pixels
        return
    var now := Time.get_ticks_msec()
    if now < _resize_after: return
    _resize_after = now + 80
    _requested = pixels
    if pixels != Vector2i(_image.get_size()): host.feeds.resize_client(slot, pixels)


func _fit() -> void:
    _status.fit(Rect2(Vector2.ZERO, size), 0.)
    display = Rect2()
    if _image:
        source = Surface.source_rect(host.feeds.info(slot), Vector2i(_image.get_size()))
        var native_size := Vector2(source.size).max(Vector2.ONE)
        var extent := (native_size * minf(size.x / native_size.x, size.y / native_size.y)).round()
        display = Rect2(((size - extent) * .5).round(), extent)
    queue_redraw()


func _draw() -> void:
    if _image and display.has_area():
        draw_texture_rect_region(_image, display, Rect2(source))


func pixel(point: Vector2) -> Vector2i:
    var relative := (point - display.position) / display.size.max(Vector2.ONE)
    return source.position + Vector2i((relative * Vector2(source.size)).floor())


func _leave() -> void:
    if host.feeds.cursor.slot == slot: host.feeds.cursor.leave()
    if OS.get_name() == "macOS" and host.feeds.active == slot:
        host.feeds._call("leave_pointer", slot)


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
        host.pointer(slot, event, at, global_position + event.position)
