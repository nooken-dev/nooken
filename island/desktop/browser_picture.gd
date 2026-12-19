extends Window
## Keep the browser's separate PiP toplevel in the game viewport. The same
## client still owns playback, its controls and the video or document pixels.
const U = preload("res://ui/paint.gd")
const MARGIN := Vector2i(8, 8)
const DRAG_THRESHOLD := 6.0
const RESIZE_CORNER := 14.0

var _feeds
var _slot: int
var _main: Window
var _view: TextureRect
var _resize := Timer.new()
var _press: InputEventMouseButton
var _press_bounds: Rect2i
var _dragging := false


func setup(space, slot: int, info: Dictionary, order: int) -> void:
    _feeds = space.feeds
    _slot = slot
    _main = space.get_window()
    hide()
    name = "BrowserPicture%d" % slot
    title = info.get("title", "Picture in picture")
    borderless = true
    transparent_bg = true
    always_on_top = true
    unfocusable = true
    disable_3d = true
    min_size = Vector2i(240, 130)
    var pixels := Vector2(info.get("width", 320), info.get("height", 180))
    if pixels.x <= 0. or pixels.y <= 0.: pixels = Vector2(320, 180)
    var minimum_scale := maxf(min_size.x / pixels.x, min_size.y / pixels.y)
    var available := _available_size()
    var maximum_scale := minf(available.x / pixels.x, available.y / pixels.y)
    size = Vector2i((pixels * minf(maxf(1., minimum_scale), maximum_scale)).round())
    space.add_child(self)
    var mask := U.fill(U.panel(self, Color.WHITE, 10, 0, false))
    mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
    U.fill(U.panel(mask, &"desktop.window_letterbox", 0))
    _view = U.texture(mask, null, 0)
    U.fill(_view)
    position = Vector2i(_main.get_visible_rect().size) - size - Vector2i(20, 96) - Vector2i(24, 32) * order
    _fit_in_view()
    _main.size_changed.connect(_fit_in_view)
    _resize.one_shot = true
    _resize.wait_time = .10
    add_child(_resize)
    _resize.timeout.connect(_resize_client)
    size_changed.connect(_resized)
    close_requested.connect(_close)
    focus_exited.connect(_cancel_press)
    mouse_exited.connect(_leave_client)
    window_input.connect(_client_input)
    show()
    # Opening PiP keeps the browser's current focus. Clicking it later can
    # focus its own seat so the native playback controls work normally.
    unfocusable = false


func _process(_dt: float) -> void:
    var frame: Texture2D = _feeds.texture(_slot)
    if _view.texture != frame: _view.texture = frame


func _available_size() -> Vector2i:
    return (Vector2i(_main.get_visible_rect().size) - MARGIN * 2).max(min_size)


func _fit_in_view() -> void:
    max_size = _available_size()
    _clamp_position(position)


func _clamp_position(desired: Vector2i) -> void:
    var limit := Vector2i(_main.get_visible_rect().size) - size - MARGIN
    position = desired.clamp(MARGIN, limit.max(MARGIN))


func _resized() -> void:
    _clamp_position(position)
    _resize.start()


func _resize_client() -> void:
    if _feeds.info(_slot).get("resizable", false): _feeds.resize_client(_slot, size)


func _close() -> void:
    _feeds.close_app(_slot)


func _leave_client() -> void:
    if _feeds.cursor.slot == _slot: _feeds.cursor.leave()


func _cancel_press() -> void:
    _press = null
    _dragging = false
    _leave_client()


func _client_input(event: InputEvent) -> void:
    if event is InputEventKey:
        if event.pressed and event.keycode == KEY_ESCAPE:
            _close()
        elif _feeds.focus(_slot):
            _feeds.key(_slot, event)
        return
    if not event is InputEventMouse: return
    if event is InputEventMouseMotion and _press:
        if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            _drag_to(event.position)
            return
        _cancel_press()
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed and Rect2(Vector2.ZERO, Vector2(size)).has_point(event.position) \
                and not (event.alt_pressed or event.ctrl_pressed or event.shift_pressed or event.meta_pressed):
            # Decide on release whether this was a click for the browser.
            _press = event
            _press_bounds = Rect2i(position, size)
            _dragging = false
            return
        if not event.pressed and _press:
            var down := _press
            _press = null
            if _dragging:
                _dragging = false
                return
            var from := _client_pixel(down.position)
            var to := _client_pixel(event.position)
            if from.x >= 0 and to.x >= 0 and _feeds.focus(_slot):
                _feeds.pointer(_slot, down, from)
                _feeds.pointer(_slot, event, to)
            return
    var pixel := _client_pixel(event.position)
    if pixel.x < 0:
        _leave_client()
        return
    if event is InputEventMouseButton and event.pressed: _feeds.focus(_slot)
    if _feeds.active == _slot: _feeds.pointer(_slot, event, pixel)
    elif event is InputEventMouseMotion: _feeds.cursor.hover(_slot, pixel)


func _drag_to(point: Vector2) -> void:
    # The window-local pointer moves with the window. Use the original
    # rectangle to measure the full gesture in parent coordinates.
    var offset := point - _press.position + Vector2(position - _press_bounds.position)
    if not _dragging and offset.length_squared() < DRAG_THRESHOLD * DRAG_THRESHOLD: return
    _dragging = true
    _leave_client()
    var corner := Vector2.ONE * RESIZE_CORNER
    if Rect2(Vector2(_press_bounds.size) - corner, corner).has_point(_press.position):
        size = _press_bounds.size + Vector2i(offset.round())
    else:
        _clamp_position(_press_bounds.position + Vector2i(offset.round()))


func _client_pixel(point: Vector2) -> Vector2i:
    if not _view.texture: return Vector2i(-1, -1)
    var pixels := _view.texture.get_size()
    var extent := pixels * minf(_view.size.x / pixels.x, _view.size.y / pixels.y)
    var local := point - (_view.size - extent) * .5
    if not Rect2(Vector2.ZERO, extent).has_point(local): return Vector2i(-1, -1)
    return Vector2i(local * pixels / extent)
