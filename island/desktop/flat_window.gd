extends Control
## A second view of the existing GPU feed. The geometry here is in physical
## game-window pixels, independent of both canvas stretch and the 3D camera.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const Layout = preload("res://desktop/window_layout.gd")
const CORNERS = preload("res://desktop/window_corners.gdshader")
const GRIP := 8.
const INK := Color("192f35")
const GLYPH := Color("d7e5e5")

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
var _minimize: Button
var _maximize: Button
var _close: Button
var _notice: Label
var _surface := Node2D.new()
var _corners := ShaderMaterial.new()
var _radius := 0.
var _plate := StyleBoxFlat.new()
var _outline := U.plate(Color("49d8bf22"), 16, 0, 0, 0, U.MINT, 2)
var _resize_ok := false
var _header := 28.
var _bar_min := 28.
var _bar_max := 32.
var _grip := GRIP
var _button_width := 30.
var _button_inset := 7.
var _corner_radius := 0.
var _corner_fraction := .8
var _ink := INK
var _inactive := Color("354448")
var _glyph := GLYPH
var _drag := false
var _drag_button := MOUSE_BUTTON_LEFT
var _frameless := false
var _edge := Vector2.ZERO
var _start := Vector2.ZERO
var _from := Rect2()
var _preview := Rect2()
var _button_down := false
var _warn_until := 0
var _requested := Vector2i.ZERO
var _waiting_until := 0
# Mac windows resize in another process. Keep the local frame and pointer
# mapping live even when the client is still rendering its previous size.
var _mac := OS.get_name() == "macOS"
var _mac_size := Vector2i.ZERO
var _mac_original := Vector2i.ZERO
var _mac_sent := Vector2i.ZERO
var _mac_next := 0
# In a workspace the layout owns the frame, the application owns its buffer.
# A fixed-size client is fitted without distorting its aspect or its input.
var allocated := Rect2()
# A VR click temporarily overrides the position, including during a client
# resize or a display change. A deliberate move or resize takes precedence.
var centered := false
var _restore_float := {}
var pending_place := {}
var _last_target := Vector2i.ZERO
var _selected := true
var _grabbing_tile := false
var _moved := false
var _free_drag := Rect2()

# The whole cell is clickable. Only the hovered control gets a fill.
func _action(icon: String, hint: String, action: Callable) -> Button:
    var button := U.button(self,"",action,U.CLEAR,GLYPH,icon,0,0,8,12)
    button.set_meta("chrome_icon", icon)
    button.tooltip_text = hint
    button.accessibility_name = hint
    return button

func setup(controller) -> void:
    desk = controller
    name = "FlatWindow"
    hide()
    mouse_filter = MOUSE_FILTER_STOP
    if not desk.workspace:
        _choose = _action("grid", "Choose a window    F8", _pick)
        _caption = U.trim(U.txt(self, "", 13, Color("eef5f4"), 680))
        _world = U.button(self, "VR", _spatial_view, U.CLEAR, Color("9ddace"), "", 0, 0, 5, 11)
        _world.name = "ShowInWorld"
        visibility_changed.connect(_update_world_button)
        _minimize = _action("minus", "Back to the island    ·    F8 to return", desk.leave)
        _minimize.name = "Minimize"
        _minimize.visible = _mac
        _maximize = _action("full", "Maximize or restore", _toggle_size)
        _close = _action("close", "Return window to Mac desktop" if _mac else "Disconnect and keep the app open", _disconnect)
        _close.add_theme_stylebox_override("hover", U.plate(Color("b94544"),8))
        _close.add_theme_stylebox_override("pressed", U.plate(Color("943935"),8))
    _notice = U.wrap(U.txt(self, "", 16, U.WHITE, 800, HORIZONTAL_ALIGNMENT_CENTER))
    _notice.add_theme_stylebox_override("normal", U.plate(INK, 8, 10, 6))
    _notice.mouse_filter = MOUSE_FILTER_IGNORE
    _notice.hide()
    if desk.workspace: _header = 0.
    for child: Control in get_children():
        child.texture_filter = TEXTURE_FILTER_LINEAR
    # Only the frame and live feed share the mask. Leave the grip and
    # resize preview free to extend beyond the outline.
    _corners.shader = CORNERS
    _surface.show_behind_parent = true
    _surface.draw.connect(_draw_surface)
    add_child(_surface)
    _plate.set_corner_radius_all(10)
    _plate.corner_detail = 12
    _refresh_chrome()
    var config_sections := ["desktop.windows", "ui.sizing"]
    if not desk.workspace: config_sections.append("desktop.layout")
    Config.watch(self, config_sections, _refresh_chrome)

func _refresh_chrome() -> void:
    # Size the decorations in physical pixels, like the client frame.
    _bar_min = Config.number("desktop.windows", "title_height_px", 28., 20., 56.)
    _bar_max = maxf(_bar_min, Config.number("desktop.windows", "max_title_height_px", 32., 20., 72.))
    _grip = Config.number("desktop.windows", "resize_grip_px", 8., 4., 24.)
    _button_width = Config.number("desktop.windows", "button_width_px", 30., 22., 48.)
    _button_inset = Config.number("desktop.windows", "button_inset_px", 7., 2., 16.)
    _corner_radius = Config.number("desktop.windows", "corner_radius_px", 0., 0., 64.)
    _corner_fraction = Config.number("desktop.windows", "corner_radius_fraction", .8, 0., 1.)
    _ink = Config.color("desktop.windows", "active_frame_color", INK)
    _inactive = Config.color("desktop.windows", "inactive_frame_color", Color("354448"))
    _glyph = Config.color("desktop.windows", "button_icon_color", GLYPH)
    _plate.bg_color = _ink if _selected else _inactive
    _notice.add_theme_stylebox_override("normal", U.plate(_ink, 8, 10, 6))
    if _caption:
        _caption.add_theme_font_size_override("font_size", Config.integer("desktop.windows", "title_text_px", 13, 10, 22))
        var icon_size := Config.integer("desktop.windows", "button_icon_px", 16, 10, 28)
        for button: Button in [_choose, _minimize, _maximize, _close]:
            button.icon = U.Ink.line(button.get_meta("chrome_icon"), _glyph)
            button.add_theme_constant_override("icon_max_width", icon_size)
    _surface.position = Vector2.ONE * _grip
    if id >= 0 and visible: refit()


# Returning from the island can reuse a window without reopening its app.
func _update_world_button() -> void:
    if not is_visible_in_tree(): return
    var wearing: bool = desk.wearing_visor()
    _world.text = "3D" if wearing else "VR"
    _world.tooltip_text = "View this screen on the island" if wearing else "Put on the VR headset and view this screen on the island"
    _world.accessibility_name = _world.tooltip_text

func _spatial_view() -> void:
    desk.show_in_world(id)

func _pick() -> void:
    desk.pick_window(id)

func _disconnect() -> void:
    var slot := id
    desk.leave()
    desk.feeds.release(slot)
    desk.screens[slot].present({}, null)
    forget(slot)

func forget(slot: int) -> void:
    pending_place.clear()
    _places.erase(slot)
    _restore.erase(slot)
    _restore_float.clear()
    _last_target = Vector2i.ZERO
    allocated = Rect2()

func open(slot: int, screen, info: Dictionary) -> void:
    id = slot
    _mac_size = Vector2i.ZERO
    _mac_sent = Vector2i.ZERO
    _warn_until = 0
    _requested = Vector2i.ZERO
    show()
    refresh(screen, info)
    refit()

func resizing() -> bool:
    return visible and _requested != Vector2i.ZERO

func clear() -> void:
    centered = false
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
    _surface.queue_redraw()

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
        _surface.queue_redraw()
    if _caption:
        var title: String = str(info.get("title", "")) if info.get("title", "") else str(info.get("exe", "Screen %d" % (id + 1)))
        if _caption.text != title: _caption.text = title
    if changed or can_resize != _resize_ok:
        _resize_ok = can_resize
        source = screen.region
        _full = screen.pixels
        if source.has_area() and changed:
            _requested = Vector2i.ZERO
            if _restore_float and _restore_float.pixels == Vector2i.ZERO:
                _restore_float.pixels = _full
                var area := _room()
                _restore_float.at = ((area.size - Vector2(source.size) - Vector2(0,_header)) * .5).max(Vector2.ZERO) + area.position
        refit(_mac and _drag)
    # Wait until the client supplies real geometry. A tiled or snapped app
    # should keep its preferred free position for a later switch to Floating.
    if pending_place and live and source.has_area():
        var place := pending_place
        pending_place = {}
        if allocated.has_area():
            _restore_float = place
        else:
            _places[id] = place.at
            if _resize_ok: _send_size(place.pixels)
            refit()
    if _requested != Vector2i.ZERO and now > _waiting_until:
        _requested = Vector2i.ZERO
        warn("The app kept its previous size.")
    if now < _warn_until:
        return
    _notice.visible = not live or _texture == null
    if _notice.visible:
        match screen.state:
            "closed": _notice.text = "Window closed. Choose another window    " + desk.app.ui.key_hint("screens","F8")
            "error": _notice.text = info.get("error", "Window unavailable.")
            "minimized", "paused": _notice.text = "Restore the app on your desktop to resume."
            _: _notice.text = "Connecting…"

func _room() -> Rect2:
    if desk.workspace: return desk.workspace.room()
    var margin := Vector2.ONE * Layout.margin()
    return Rect2(margin, (Vector2(get_window().size) - margin * 2.).max(Vector2(160, 120)))

func refit(keep_drag := false, refresh_size := false) -> void:
    if id < 0:
        return
    if not keep_drag: cancel()
    if refresh_size: _last_target = Vector2i.ZERO
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    var fixed := allocated.has_area()
    var bar_height := clampf(roundf(_bar_min * density.y), _bar_min, _bar_max)
    _frameless = desk.workspace != null and desk.workspace.fullscreen_id == id
    _header = 0. if desk.workspace else bar_height
    var native := Vector2(source.size) if source.has_area() else Vector2(358., 240.)
    if _mac_size != Vector2i.ZERO: native = Vector2(_mac_size)
    var area := _room()
    var room := ((allocated.size if fixed else area.size) - Vector2(0., _header)).max(Vector2.ONE)
    var ratio := minf(1., minf(room.x / native.x, room.y / native.y))
    var extent := (native * ratio).round().max(Vector2.ONE)
    texture_filter = TEXTURE_FILTER_NEAREST if extent == Vector2(source.size) else TEXTURE_FILTER_LINEAR
    var frame := allocated.size if fixed else Vector2(extent.x if desk.workspace else maxf(144., extent.x), extent.y + _header)
    var center := (area.get_center() - frame * .5).round()
    bounds = allocated if fixed else Rect2(_places.get(id, center), frame)
    if centered: bounds.position = center
    if keep_drag: bounds.position = _preview.position if _edge != Vector2.ZERO else _from.position
    display_rect.size = extent
    size = frame + Vector2.ONE * _grip * 2.
    scale = Vector2.ONE / density
    _place(bounds.position)
    var controls_width := _button_width * 4. + _button_inset * 2.
    var design_width := 256. if desk.workspace else maxf(180., controls_width + 42.)
    var unit := minf(1., frame.x / design_width)
    var radius := _corner_radius if desk.workspace else bar_height * _corner_fraction * unit
    _radius = minf(radius, minf(frame.x, frame.y) * .5)
    _surface.material = _corners if not _frameless and _radius > 0. else null
    if _surface.material:
        _corners.set_shader_parameter("half_size", frame * .5)
        _corners.set_shader_parameter("radius", _radius)
    _surface.queue_redraw()
    if not desk.workspace:
        _layout_capture_bar(frame.x, unit)
    _notice.position = Vector2(_grip + 7., _grip + _header + 7.)
    _notice.size = Vector2((frame.x - 14.) / unit, 0.)
    _notice.scale = Vector2.ONE * unit
    if fixed and _resize_ok and source.has_area():
        var target := _client_size(allocated).clamp(Vector2i(64,64),Vector2i(8192,4320))
        if target != _last_target:
            _last_target = target
            _send_size(target, refresh_size)
    queue_redraw()

func _layout_capture_bar(width: float, unit: float) -> void:
    var height := _header - 4.
    var line := Vector2(_grip, _grip + roundf((_header - height * unit) * .5))
    var inset := _button_inset * unit
    var x := width - inset
    _maximize.visible = _resize_ok
    if _maximize.visible:
        _maximize.icon = U.Ink.line("collapse" if _restore.has(id) else "full", _glyph)
    for button: Button in [_close,_maximize,_minimize,_world]:
        if not button.visible: continue
        var cell := _button_width + (4. if button == _world else 0.)
        x -= cell * unit
        button.position = line + Vector2(x, 0.)
        button.size = Vector2(cell, height)
    _choose.position = line + Vector2(inset, 0.)
    _choose.size = Vector2(_button_width, height)
    var caption_start := _button_inset + _button_width + 3.
    _caption.position = line + Vector2(caption_start * unit, 0.)
    _caption.size = Vector2(maxf(0., x / unit - caption_start - 8.), height)
    _caption.visible = _caption.size.x >= 20.
    for child: Control in [_choose,_caption,_world,_minimize,_maximize,_close]:
        child.scale = Vector2.ONE * unit

func highlight(active: bool) -> void:
    if _selected == active: return
    _selected = active
    _plate.bg_color = _ink if active else _inactive
    if _caption: _caption.modulate = Color.WHITE if active else Color("c4dcda")
    _surface.queue_redraw()
    queue_redraw()

func _restore_position() -> Vector2:
    return _places.get(id,bounds.position) if centered else bounds.position

func assign(frame: Rect2) -> void:
    if frame == allocated: return
    if not allocated.has_area() and frame.has_area():
        _restore_float = {"at":_restore_position(), "pixels":_full}
    allocated = frame
    _last_target = Vector2i.ZERO
    if not frame.has_area() and _restore_float:
        _places[id] = _restore_float.at
        if _restore_float.pixels != Vector2i.ZERO: _send_size(_restore_float.pixels)
        _restore_float.clear()
    refit()

# Moving an allocated tile only changes its screen position. Its native
# buffer and the requested size stay the same throughout a scroll.
func move_frame(at: Vector2) -> void:
    allocated.position = at
    _place(at)


func undock(at: Vector2) -> void:
    if _restore_float:
        var width := float(_restore_float.pixels.x)
        var fraction := (_start.x - _from.position.x) / maxf(1.,_from.size.x)
        _restore_float.at = at - Vector2(width*fraction,_start.y-_from.position.y)
    assign(Rect2())

func needs_offset() -> bool:
    return not centered and not _places.has(id) and source.has_area() and not allocated.has_area()

func offset_initial(delta: Vector2) -> void:
    if needs_offset():
        _place(bounds.position + delta)
        _places[id] = bounds.position

func _place(at: Vector2) -> void:
    bounds.position = at.round()
    if not allocated.has_area():
        var room := _room()
        bounds.position = Vector2.ZERO if _frameless else bounds.position.clamp(room.position,room.end - bounds.size)
    position = (bounds.position - Vector2.ONE * _grip) / density
    display_rect.position = bounds.position + Vector2(floorf((bounds.size.x - display_rect.size.x) * .5), _header + floorf((bounds.size.y - _header - display_rect.size.y) * .5))

func _draw_surface() -> void:
    _surface.draw_rect(Rect2(Vector2.ZERO, bounds.size), Color.BLACK if _frameless else _plate.bg_color)
    if _texture and source.has_area():
        _surface.draw_texture_rect_region(_texture, Rect2(display_rect.position - bounds.position, display_rect.size), Rect2(source))

func _draw() -> void:
    var panel := Rect2(Vector2.ONE * _grip, bounds.size)
    if _resize_ok and not _locked():
        # Trace the curve in the resize gutter, outside the sampled pixels.
        var r := _radius * .7
        for extra in [3., 6.]:
            draw_arc(panel.end - Vector2.ONE * r, r + extra, PI * .14, PI * .36, 12, U.MINT, 1.6, true)
    if _drag and _edge != Vector2.ZERO and not _mac:
        var outline := Rect2(_preview.position - bounds.position + panel.position, _preview.size)
        draw_style_box(_outline, outline)
        var px := _client_size(_preview)
        var chip := Rect2((outline.get_center() - Vector2(69, 16)).round(), Vector2(138, 32))
        draw_style_box(_plate, chip)
        draw_string(U.font(830), chip.position + Vector2(0, 22), "%d × %d" % [px.x, px.y], HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, 16, U.WHITE)

# Match window_corners.gdshader without changing the app's rectangular UVs.
func _cut_corner(at: Vector2) -> bool:
    if _frameless or _radius <= 0.: return false
    var inset := (at - bounds.position).min(bounds.end - at)
    if inset.x >= _radius or inset.y >= _radius: return false
    var q := Vector2.ONE - inset / _radius
    return (q * q).dot(q) > 1.

func _on_bar(at: Vector2) -> bool:
    return _header > 0. and at.y < bounds.position.y + _header and bounds.has_point(at) and not _cut_corner(at)

func hit(point: Vector2, drag := false) -> Dictionary:
    var at := point * density
    if not drag and not bounds.grow(0. if _locked() else _grip).has_point(at):
        return {}
    var clipped := not drag and _cut_corner(at)
    if clipped and (not _resize_ok or _locked()): return {}
    var uv := (at - display_rect.position) / display_rect.size
    var inside := not clipped and display_rect.has_point(at)
    var pixel := Vector2i(-1, -1)
    if source.has_area() and (inside or drag):
        var relative := Vector2i((uv * Vector2(source.size)).floor())
        if not drag or not desk.feeds.nested:
            relative = relative.clamp(Vector2i.ZERO, source.size - Vector2i.ONE)
        pixel = source.position + relative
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
    if not _on_bar(event.position * density): return false
    for button: Button in [_choose, _world, _minimize, _maximize, _close]:
        if button.visible and button.get_global_rect().has_point(event.position):
            if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
                _button_down = true
            return true
    return false

func _locked() -> bool:
    return desk.workspace != null and (desk.workspace.tiles.is_tile(id) or desk.workspace.zoomed == id)

func _edge_at(at: Vector2) -> Vector2:
    if _locked() or not _resize_ok or not bounds.grow(_grip).has_point(at):
        return Vector2.ZERO
    if _cut_corner(at):
        return (at - bounds.get_center()).sign()
    var edge := Vector2.ZERO
    # Do not steal the first or last row of actual app pixels.
    if at.x < bounds.position.x: edge.x = -1.
    elif at.x >= bounds.end.x: edge.x = 1.
    if at.y < bounds.position.y + minf(3., _header): edge.y = -1.
    elif at.y >= bounds.end.y: edge.y = 1.
    if edge.y and minf(absf(at.x - bounds.position.x), absf(at.x - bounds.end.x)) < 16.:
        edge.x = signf(at.x - bounds.get_center().x)
    if edge.x and minf(absf(at.y - bounds.position.y), absf(at.y - bounds.end.y)) < 16.:
        edge.y = signf(at.y - bounds.get_center().y)
    return edge

# Resolve in local pixels. Changing a Control's default cursor during
# _input would recursively update hover, including on inactive windows.
func _get_cursor_shape(point: Vector2) -> Control.CursorShape:
    var at := point + bounds.position - Vector2.ONE * _grip
    var edge := _edge if _drag else _edge_at(at)
    if edge.x and edge.y: return CURSOR_FDIAGSIZE if edge.x == edge.y else CURSOR_BDIAGSIZE
    if edge.x: return CURSOR_HSIZE
    if edge.y: return CURSOR_VSIZE
    if _drag or _on_bar(at): return CURSOR_MOVE
    return CURSOR_ARROW

func handle(event: InputEventMouse) -> bool:
    var at := event.position * density
    if _drag:
        if event is InputEventMouseMotion:
            _motion(at)
        if event is InputEventMouseButton and event.button_index == _drag_button and not event.pressed:
            _motion(at)
            _drag = false
            if _edge == Vector2.ZERO:
                if not _grabbing_tile and (_moved or bounds.position != _from.position): centered = false
                if desk.workspace and _moved:
                    desk.workspace.drop_title(id, at, _grabbing_tile)
                if not centered and not allocated.has_area(): _places[id] = bounds.position
                if desk.workspace and _moved and not _grabbing_tile and not _locked():
                    desk.workspace.places.save_flat(id,bounds.position,_requested if _requested != Vector2i.ZERO else _full)
            elif _preview != _from or (_mac and _mac_sent != Vector2i.ZERO):
                centered = false
                if desk.workspace: desk.workspace.unsnap(id)
                allocated = Rect2()
                _restore_float.clear()
                _restore.erase(id)
                _request(_client_size(_preview), _preview.position)
                if desk.workspace:
                    desk.workspace.places.save_flat(id,_places.get(id,bounds.position),_requested if _requested != Vector2i.ZERO else _full)
            queue_redraw()
        return true
    var edge := _edge_at(at)
    var bar := _on_bar(at)
    if not bar and edge == Vector2.ZERO:
        return false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        if bar and event.double_click and _resize_ok:
            _toggle_size()
        else:
            begin_drag(at,edge,MOUSE_BUTTON_LEFT)
    # Let Godot update the cursor on motion, without forwarding to Windows.
    return event is InputEventMouseButton

func begin_drag(at: Vector2, edge: Vector2, button: MouseButton) -> void:
    _mac_original = _mac_size
    _mac_sent = Vector2i.ZERO
    _mac_next = 0
    _drag = true
    _drag_button = button
    _edge = edge
    _start = at
    _grabbing_tile = _locked()
    _moved = false
    _free_drag = allocated
    _from = bounds
    _preview = bounds

func _motion(at: Vector2) -> void:
    var delta := (at - _start).round()
    if _edge == Vector2.ZERO:
        if desk.workspace:
            if not _moved and delta.length_squared() < 9.: return
            _moved = true
            desk.workspace.preview_title(id,at,_grabbing_tile)
        if not _grabbing_tile: _place(_from.position + delta)
        return
    var min_size := Vector2(160., 90. + _header)
    var room := _room()
    var first := (_from.position + _edge.min(Vector2.ZERO).abs() * delta).clamp(room.position, _from.end - min_size)
    var last := (_from.end + _edge.max(Vector2.ZERO) * delta).clamp(first + min_size, room.end)
    _preview = Rect2(first, last - first)
    if _mac and (_preview != _from or _mac_sent != Vector2i.ZERO):
        _mac_size = _client_size(_preview)
        refit(true)
        var now := Time.get_ticks_msec()
        if now >= _mac_next and _mac_size != _mac_sent:
            _mac_next = now + 50
            _send_size(_mac_size)
    queue_redraw()

func cancel() -> bool:
    _button_down = false
    if not _drag:
        return false
    _drag = false
    allocated = _free_drag
    if desk.workspace: desk.workspace.cancel_preview()
    if _mac and _edge != Vector2.ZERO:
        _mac_size = _mac_original
        if _mac_sent != Vector2i.ZERO: _send_size(_client_size(_from))
        refit()
    _place(_from.position)
    queue_redraw()
    return true

# Programmatic placement uses the same resize requests and per-profile storage
# as an edge drag. The actual app may apply stricter minimum dimensions.
func place_floating(at: Vector2, pixels: Vector2i) -> bool:
    if not desk.workspace or not source.has_area() or _drag or allocated.has_area(): return false
    if pixels != Vector2i.ZERO and (not _resize_ok or not _send_size(pixels)): return false
    centered = false
    _places[id] = at
    _place(at)
    desk.workspace.places.save_flat(id,at,_requested if _requested != Vector2i.ZERO else _full)
    return true

func _client_size(frame: Rect2) -> Vector2i:
    return Vector2i(frame.size - Vector2(0., _header)) + _full - source.size

func _toggle_size() -> void:
    if _restore.has(id):
        var old: Dictionary = _restore[id]
        _restore.erase(id)
        _request(old.pixels, old.at)
    else:
        _restore[id] = {"pixels": _mac_size if _mac_size != Vector2i.ZERO else _full, "at": _restore_position()}
        var room := _room()
        _request(_client_size(room), room.position)

func _request(pixels: Vector2i, at: Vector2) -> void:
    if not _send_size(pixels): return
    if _mac: _mac_size = pixels
    if not centered: _places[id] = at
    refit()

func _send_size(pixels: Vector2i, refresh_size := false) -> bool:
    if _mac:
        if pixels == _mac_sent: return true
        var result: Dictionary = desk.feeds.resize_client(id,pixels)
        if result.has("error"):
            warn(result.error)
            return false
        _mac_sent = pixels
        return true
    if refresh_size or pixels != _full or (_requested != Vector2i.ZERO and _requested != pixels):
        var reply: Dictionary = desk.feeds.resize_client(id, pixels)
        if reply.has("error"):
            _restore.erase(id)
            warn(reply.error)
            return false
        _requested = Vector2i(reply.get("width", pixels.x), reply.get("height", pixels.y))
        if _requested == _full:
            _requested = Vector2i.ZERO
        _waiting_until = Time.get_ticks_msec() + 1800
        if not desk.workspace: desk.await_resize()
    return true
