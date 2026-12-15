extends Control
## A second view of the existing GPU feed. The geometry here is in physical
## game-window pixels, independent of both canvas stretch and the 3D camera.
const U = preload("res://ui/paint.gd")
const GRIP := 8.
const BAR := 40.
const INK := Color("153b40")
const MARGIN := 10.

var desk
var id := -1
var density := Vector2.ONE
var bounds := Rect2()
var display_rect := Rect2()
var source := Rect2i()
var _full := Vector2i.ZERO
var _texture: Texture2D
var _places := {}
var _restore := {}
var _caption: Label
var _choose: Button
var _world: Button
var _maximize: Button
var _close: Button
var _notice: Label
var _plate := U.plate(INK, 12, 0, 0, 12)
var _outline := U.plate(Color("49d8bf22"), 10, 0, 0, 0, U.MINT, 2)
var _resize_ok := false
var _title_scale := 1.
var _header := BAR
var _drag := false
var _edge := Vector2.ZERO
var _start := Vector2.ZERO
var _from := Rect2()
var _preview := Rect2()
var _button_down := false
var _warn_until := 0
var _requested := Vector2i.ZERO
var _waiting_until := 0

func setup(controller) -> void:
    desk = controller
    name = "FlatWindow"
    hide()
    mouse_filter = MOUSE_FILTER_STOP
    _plate.corner_radius_bottom_left = 1
    _plate.corner_radius_bottom_right = 1
    _choose = U.round_btn(self, "grid", "Choose a window    F8", _pick, 30, U.GHOST, U.WHITE)
    _caption = U.trim(U.txt(self, "", 16, U.WHITE, 860))
    _caption.mouse_filter = MOUSE_FILTER_IGNORE
    _world = U.button(self, "3D", desk.leave, U.MINT, U.PINE, "", 28, 8, 12, 14)
    _world.tooltip_text = "Return to the island and place this screen    Esc"
    _maximize = U.round_btn(self, "full", "Maximize or restore", _toggle_size, 30, U.GHOST, U.WHITE)
    _close = U.round_btn(self, "close", "Disconnect and keep the app open", _disconnect, 30, U.GHOST, U.WHITE)
    _notice = U.wrap(U.txt(self, "", 16, U.WHITE, 800, HORIZONTAL_ALIGNMENT_CENTER))
    _notice.add_theme_stylebox_override("normal", U.plate(INK, 8, 10, 6, 3))
    _notice.mouse_filter = MOUSE_FILTER_IGNORE
    _notice.hide()
    for child: Control in get_children():
        child.texture_filter = TEXTURE_FILTER_LINEAR

func _pick() -> void:
    desk.pick_window(id)

func _disconnect() -> void:
    var slot := id
    desk.leave()
    desk.feeds.release(slot)
    desk.screens[slot].present({}, null)
    forget(slot)

func forget(slot: int) -> void:
    _places.erase(slot)
    _restore.erase(slot)

func open(slot: int, screen, info: Dictionary) -> void:
    id = slot
    _warn_until = 0
    _requested = Vector2i.ZERO
    show()
    refresh(screen, info)
    refit()

func resizing() -> bool:
    return visible and _requested != Vector2i.ZERO

func clear() -> void:
    if id < 0:
        return
    cancel()
    hide()
    id = -1
    _texture = null
    _full = Vector2i.ZERO
    source = Rect2i()
    _resize_ok = false
    _notice.hide()
    queue_redraw()

func warn(words: String) -> void:
    _warn_until = Time.get_ticks_msec() + 3700
    _notice.text = words
    _notice.show()

func refresh(screen, info: Dictionary) -> void:
    var now := Time.get_ticks_msec()
    var live: bool = screen.state == "live"
    var can_resize: bool = live and info.get("resizable", false)
    var changed: bool = screen.pixels != _full or screen.region != source
    if _texture != screen.video.albedo_texture:
        _texture = screen.video.albedo_texture
        queue_redraw()
    _caption.text = str(info.get("title", "")) if info.get("title", "") else str(info.get("exe", "Screen %d" % (id + 1)))
    if changed or can_resize != _resize_ok:
        _resize_ok = can_resize
        source = screen.region
        _full = screen.pixels
        if source.has_area() and changed:
            _requested = Vector2i.ZERO
        refit()
    if _requested != Vector2i.ZERO and now > _waiting_until:
        _requested = Vector2i.ZERO
        warn("The app kept its previous size.")
    if now < _warn_until:
        return
    _notice.visible = not live or _texture == null
    if _notice.visible:
        match screen.state:
            "closed": _notice.text = "Window closed. Press F8 to choose another."
            "error": _notice.text = info.get("error", "Window unavailable.")
            "minimized", "paused": _notice.text = "Restore the app on Windows to resume."
            _: _notice.text = "Connecting…"

func _room() -> Vector2:
    return (Vector2(get_window().size) - Vector2.ONE * MARGIN * 2.).max(Vector2(160, 120))

func refit() -> void:
    if id < 0:
        return
    cancel()
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    _title_scale = clampf(roundf(density.y * 4.) / 4., 1., 1.75)
    _header = BAR * _title_scale
    var native := Vector2(source.size) if source.has_area() else Vector2(358., 240.)
    var room := _room() - Vector2(0., _header)
    var ratio := minf(1., minf(room.x / native.x, room.y / native.y))
    var extent := (native * ratio).round().max(Vector2.ONE)
    texture_filter = TEXTURE_FILTER_NEAREST if ratio == 1. else TEXTURE_FILTER_LINEAR
    var frame := Vector2(maxf(144., extent.x), extent.y + _header)
    _title_scale = minf(_title_scale, frame.x / 144.)
    var center := ((Vector2(get_window().size) - frame) * .5).round()
    bounds = Rect2(_places.get(id, center), frame)
    display_rect.size = extent
    size = frame + Vector2.ONE * GRIP * 2.
    scale = Vector2.ONE / density
    _place(bounds.position)
    var unit := _title_scale
    var line := Vector2(GRIP, GRIP + (_header - 30. * unit) * .5)
    var x := frame.x - 35. * unit
    _close.position = line + Vector2(x, 0)
    _maximize.visible = _resize_ok
    if _resize_ok:
        x -= 32. * unit
        _maximize.position = line + Vector2(x, 0)
        _maximize.icon = U.Ink.line("collapse" if _restore.has(id) else "full", U.WHITE)
    x -= 48. * unit
    _world.position = line + Vector2(x, unit)
    _world.size = Vector2(42, 28)
    _choose.position = line + Vector2(5. * unit, 0.)
    _caption.position = line + Vector2(39. * unit, 0.)
    _caption.size = Vector2(maxf(0., x / unit - 45.), 30.)
    _caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _caption.visible = _caption.size.x >= 20.
    _notice.position = Vector2(GRIP + 7., GRIP + _header + 7.)
    _notice.size = Vector2((frame.x - 14.) / unit, 0.)
    for child: Control in get_children():
        child.scale = Vector2.ONE * unit
    queue_redraw()

func _place(at: Vector2) -> void:
    var room := _room()
    bounds.position = at.round().clamp(Vector2.ONE * MARGIN, room - bounds.size + Vector2.ONE * MARGIN)
    position = (bounds.position - Vector2.ONE * GRIP) / density
    display_rect.position = bounds.position + Vector2(floorf((bounds.size.x - display_rect.size.x) * .5), _header)

func _draw() -> void:
    var panel := Rect2(Vector2.ONE * GRIP, bounds.size)
    draw_style_box(_plate, panel)
    if _texture and source.has_area():
        draw_texture_rect_region(_texture, Rect2(display_rect.position - bounds.position + panel.position, display_rect.size), Rect2(source))
    if _resize_ok:
        # The grip sits outside the sampled pixels.
        for length in [5., 10.]:
            var corner := panel.end + Vector2(4., 4.)
            draw_line(corner - Vector2(length, 0.), corner - Vector2(0., length), U.MINT, 2., true)
    if _drag and _edge != Vector2.ZERO:
        var outline := Rect2(_preview.position - bounds.position + panel.position, _preview.size)
        draw_style_box(_outline, outline)
        var px := _client_size(_preview)
        var chip := Rect2((outline.get_center() - Vector2(69, 16)).round(), Vector2(138, 32))
        draw_style_box(_plate, chip)
        draw_string(U.font(830), chip.position + Vector2(0, 22), "%d × %d" % [px.x, px.y], HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, 16, U.WHITE)

func hit(point: Vector2, drag := false) -> Dictionary:
    var at := point * density
    if not drag and not bounds.grow(GRIP).has_point(at):
        return {}
    var uv := (at - display_rect.position) / display_rect.size
    var inside := display_rect.has_point(at)
    var pixel := Vector2i(-1, -1)
    if source.has_area() and (inside or drag):
        pixel = source.position + Vector2i((uv * Vector2(source.size)).floor()).clamp(Vector2i.ZERO, source.size - Vector2i.ONE)
    return {"id":id, "uv":uv, "inside":inside, "pixel":pixel}

func point_for(pixel: Vector2) -> Vector2:
    var uv := (pixel + Vector2(.5, .5) - Vector2(source.position)) / Vector2(source.size)
    return (display_rect.position + display_rect.size * uv) / density

func wants_gui(event: InputEventMouse) -> bool:
    if _drag:
        return false
    if _button_down:
        if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
            _button_down = false
        return true
    for button: Button in [_choose, _world, _maximize, _close]:
        if button.visible and button.get_global_rect().has_point(event.position):
            if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
                _button_down = true
            return true
    return false

func _edge_at(at: Vector2) -> Vector2:
    if not _resize_ok or not bounds.grow(GRIP).has_point(at):
        return Vector2.ZERO
    var edge := Vector2.ZERO
    # Do not steal the first or last row of actual app pixels.
    if at.x < bounds.position.x: edge.x = -1.
    elif at.x >= bounds.end.x: edge.x = 1.
    if at.y < bounds.position.y + 3.: edge.y = -1.
    elif at.y >= bounds.end.y: edge.y = 1.
    if edge.y and minf(absf(at.x - bounds.position.x), absf(at.x - bounds.end.x)) < 16.:
        edge.x = signf(at.x - bounds.get_center().x)
    if edge.x and minf(absf(at.y - bounds.position.y), absf(at.y - bounds.end.y)) < 16.:
        edge.y = signf(at.y - bounds.get_center().y)
    return edge

func handle(event: InputEventMouse) -> bool:
    var at := event.position * density
    if _drag:
        if event is InputEventMouseMotion:
            _motion(at)
        if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
            _motion(at)
            _drag = false
            if _edge == Vector2.ZERO:
                _places[id] = bounds.position
            elif _preview != _from:
                _restore.erase(id)
                _request(_client_size(_preview), _preview.position)
            queue_redraw()
        return true
    var edge := _edge_at(at)
    var bar := bounds.has_point(at) and at.y < display_rect.position.y
    if edge.x and edge.y:
        mouse_default_cursor_shape = CURSOR_FDIAGSIZE if edge.x == edge.y else CURSOR_BDIAGSIZE
    elif edge.x: mouse_default_cursor_shape = CURSOR_HSIZE
    elif edge.y: mouse_default_cursor_shape = CURSOR_VSIZE
    else: mouse_default_cursor_shape = CURSOR_MOVE if bar else CURSOR_ARROW
    if not bar and edge == Vector2.ZERO:
        return false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        if bar and event.double_click and _resize_ok:
            _toggle_size()
        else:
            _drag = true
            _edge = edge
            _start = at
            _from = bounds
            _preview = bounds
    # Let Godot update the cursor on motion, without forwarding to Windows.
    return event is InputEventMouseButton

func _motion(at: Vector2) -> void:
    var delta := (at - _start).round()
    if _edge == Vector2.ZERO:
        _place(_from.position + delta)
        return
    var min_size := Vector2(160., 90. + _header)
    var margin := Vector2.ONE * MARGIN
    var first := (_from.position + _edge.min(Vector2.ZERO).abs() * delta).clamp(margin, _from.end - min_size)
    var last := (_from.end + _edge.max(Vector2.ZERO) * delta).clamp(first + min_size, margin + _room())
    _preview = Rect2(first, last - first)
    queue_redraw()

func cancel() -> bool:
    _button_down = false
    if not _drag:
        return false
    _drag = false
    _place(_from.position)
    queue_redraw()
    return true

func _client_size(frame: Rect2) -> Vector2i:
    return Vector2i(frame.size - Vector2(0., _header)) + _full - source.size

func _toggle_size() -> void:
    if _restore.has(id):
        var old: Dictionary = _restore[id]
        _restore.erase(id)
        _request(old.pixels, old.at)
    else:
        _restore[id] = {"pixels": _full, "at": bounds.position}
        _request(_client_size(Rect2(Vector2.ZERO, _room())), Vector2.ONE * MARGIN)

func _request(pixels: Vector2i, at: Vector2) -> void:
    if pixels != _full:
        var reply: Dictionary = desk.feeds.resize_client(id, pixels)
        if reply.has("error"):
            _restore.erase(id)
            warn(reply.error)
            return
        _requested = Vector2i(reply.get("width", pixels.x), reply.get("height", pixels.y))
        if _requested == _full:
            _requested = Vector2i.ZERO
        _waiting_until = Time.get_ticks_msec() + 1800
        desk.await_resize()
    _places[id] = at
    # Do not stretch the old image while the application and WGC catch up.
    refit()
