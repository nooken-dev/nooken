extends Window
## Keep the browser's separate PiP toplevel in the game viewport. The same
## client still owns playback, its controls and the video or document pixels.
const U = preload("res://ui/paint.gd")
const MARGIN := Vector2i(8, 8)
const DRAG_THRESHOLD := 6.0
const RESIZE_CORNER := 24.0

var _feeds
var _keys
var _slot: int
var _main: Window
var _view: TextureRect
var _resize := Timer.new()
var _press: InputEventMouseButton
var _press_bounds: Rect2i
var _resize_edge := Vector2i.ZERO
var _shortcut_resize := false
var _dragging := false


func setup(space, slot: int, info: Dictionary, order: int) -> void:
    _feeds = space.feeds
    _keys = space.keys
    _slot = slot
    _main = space.get_window()
    hide()
    name = "BrowserPicture%d" % slot
    title = info.get("title", L10n.text("Picture in picture"))
    borderless = true
    transparent_bg = true
    always_on_top = true
    unfocusable = true
    disable_3d = true
    min_size = Vector2i(128, 72)
    var pixels := Vector2(info.get("width", 320), info.get("height", 180))
    if pixels.x <= 0. or pixels.y <= 0.: pixels = Vector2(320, 180)
    var minimum_scale := maxf(240. / pixels.x, 130. / pixels.y)
    var available := _available_size()
    var maximum_scale := minf(available.x / pixels.x, available.y / pixels.y)
    size = Vector2i((pixels * minf(maxf(1., minimum_scale), maximum_scale)).round())
    space.add_child(self)
    var mask := U.fill(U.panel(self, Color.WHITE, U.R_CHIP, 0, false))
    mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
    U.fill(U.panel(mask, &"desktop.window_letterbox", 0))
    _view = U.texture(mask, null, 0)
    U.fill(_view)
    for corner: int in [Control.PRESET_TOP_LEFT, Control.PRESET_TOP_RIGHT,
            Control.PRESET_BOTTOM_LEFT, Control.PRESET_BOTTOM_RIGHT]:
        var grip := Control.new()
        grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE \
            if corner in [Control.PRESET_TOP_LEFT, Control.PRESET_BOTTOM_RIGHT] else Control.CURSOR_BDIAGSIZE
        mask.add_child(grip)
        U.anchor(grip, corner, Vector2.ONE * RESIZE_CORNER)
    position = Vector2i(_main.get_visible_rect().size) - size - Vector2i(20, 96) - Vector2i(24, 32) * order
    _fit_in_view()
    _main.size_changed.connect(_fit_in_view)
    _resize.one_shot = true
    _resize.wait_time = .10
    add_child(_resize)
    _resize.timeout.connect(_resize_client)
    size_changed.connect(_resized)
    close_requested.connect(_close)
    focus_exited.connect(_unfocus)
    mouse_exited.connect(_leave_client)
    window_input.connect(_client_input)
    if space.desk.app.mode == "quick_find":
        space.desk.app.modules.quick_find.cover_window(self)
    else:
        show()


func _process(_dt: float) -> void:
    var frame: Texture2D = _feeds.texture(_slot)
    if _view.texture != frame: _view.texture = frame


func _available_size() -> Vector2i:
    return (Vector2i(_main.get_visible_rect().size) - MARGIN * 2).max(min_size)


func _fit_in_view() -> void:
    _cancel_press()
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


func _unfocus() -> void:
    _cancel_press()
    unfocusable = true


func _focus_for_pointer() -> void:
    # An unfocused picture receives pointer input under the mouse. Explicit
    # focus then keeps the full gesture, even outside the original rectangle.
    if unfocusable:
        unfocusable = false
        grab_focus()


func _client_input(event: InputEvent) -> void:
    if event is InputEventKey:
        if _keys.handle(event):
            set_input_as_handled()
            return
        if event.pressed and event.keycode == KEY_ESCAPE:
            _close()
        elif _feeds.focus(_slot):
            _feeds.key(_slot, event)
        return
    if not event is InputEventMouse or _gesture(event): return
    var pixel := _client_pixel(event.position)
    if pixel.x < 0 or (event is InputEventMouseMotion and _corner_at(event.position) != Vector2i.ZERO):
        _leave_client()
        return
    if event is InputEventMouseButton and event.pressed:
        _focus_for_pointer()
        _feeds.focus(_slot)
    if _feeds.active == _slot: _feeds.pointer(_slot, event, pixel)
    elif event is InputEventMouseMotion: _feeds.cursor.hover(_slot, pixel)


func _gesture(event: InputEventMouse) -> bool:
    if _press:
        if event is InputEventMouseButton:
            if event.button_index == _press.button_index and not event.pressed: _finish_press(event)
            return true
        if event is InputEventMouseMotion:
            if event.button_mask & (1 << (_press.button_index - 1)):
                _drag_to(event.position)
                return true
            _cancel_press()
        return false
    if not event is InputEventMouseButton or not event.pressed: return false
    if not Rect2(Vector2.ZERO, Vector2(size)).has_point(event.position): return false
    var shortcut: bool = _keys.resize_drag(event)
    var plain_left: bool = event.button_index == MOUSE_BUTTON_LEFT and not event.get_modifiers_mask()
    if not shortcut and not plain_left: return false
    _focus_for_pointer()
    _press = event
    _press_bounds = Rect2i(position, size)
    _resize_edge = _nearest_corner(event.position) if shortcut else _corner_at(event.position)
    _shortcut_resize = shortcut
    return true


func _finish_press(event: InputEventMouseButton) -> void:
    if not event.canceled: _drag_to(event.position)
    var down := _press
    _press = null
    if _dragging:
        _dragging = false
        return
    if _shortcut_resize or event.canceled: return
    var from := _client_pixel(down.position)
    var to := _client_pixel(event.position)
    if from.x >= 0 and to.x >= 0 and _feeds.focus(_slot):
        _feeds.pointer(_slot, down, from)
        _feeds.pointer(_slot, event, to)


func _nearest_corner(point: Vector2) -> Vector2i:
    return Vector2i(-1 if point.x < size.x * .5 else 1, -1 if point.y < size.y * .5 else 1)


func _corner_at(point: Vector2) -> Vector2i:
    var inset := point.min(Vector2(size) - point)
    if inset.x >= RESIZE_CORNER or inset.y >= RESIZE_CORNER: return Vector2i.ZERO
    return _nearest_corner(point)


func _drag_to(point: Vector2) -> void:
    # The window-local pointer moves with the window. Use the original
    # rectangle to measure the full gesture in parent coordinates.
    var offset := point - _press.position + Vector2(position - _press_bounds.position)
    if not _dragging and offset.length_squared() < DRAG_THRESHOLD * DRAG_THRESHOLD: return
    _dragging = true
    _leave_client()
    var delta := Vector2i(offset.round())
    if _resize_edge == Vector2i.ZERO:
        _clamp_position(_press_bounds.position + delta)
        return
    var limit := Vector2i(_main.get_visible_rect().size) - MARGIN
    var first := (_press_bounds.position + (-_resize_edge).max(Vector2i.ZERO) * delta).clamp(
        MARGIN, _press_bounds.end - min_size)
    var last := (_press_bounds.end + _resize_edge.max(Vector2i.ZERO) * delta).clamp(first + min_size, limit)
    size = last - first
    position = first


func _client_pixel(point: Vector2) -> Vector2i:
    if not _view.texture: return Vector2i(-1, -1)
    var pixels := _view.texture.get_size()
    var extent := pixels * minf(_view.size.x / pixels.x, _view.size.y / pixels.y)
    var local := point - (_view.size - extent) * .5
    if not Rect2(Vector2.ZERO, extent).has_point(local): return Vector2i(-1, -1)
    return Vector2i(local * pixels / extent)
