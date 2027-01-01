extends Panel
## The same frame hosts a sandbox tool or one client of the native compositor.
## Its geometry is in viewport coordinates. Only a hosted surface needs to
## translate the available client area to physical pixels.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

var desk
var id: String
var title: String
var kind: String
var slot := -1
var workspace := 1
var transient := false
var minimized := false
var maximized := false
var floating := Rect2()
var has_device := false
var in_world := false
var client: Control
var _caption: Label
var _bar: Control
var _maximize: Button
var _place: Button
var _focused := false
var _resting_position := Vector2.ZERO
var _from := Rect2()
var _progress := 1.
var _expansion: Tween
var _normal := Enamel.Box.new(Enamel.Face.WINDOW)
var _selected := Enamel.Box.new(Enamel.Face.ACTIVE)


func setup(manager, key: String, app_kind: String, caption: String, body: Control, native_slot := -1) -> void:
    desk = manager
    id = key
    kind = app_kind
    slot = native_slot
    name = "Window" + id.capitalize().replace(" ", "")
    mouse_filter = MOUSE_FILTER_STOP
    add_theme_stylebox_override("panel", _normal)
    _bar = U.row(self, U.XS)
    _bar.name = "TitleBar"
    # Clip the title and the client independently so the frame can cast a shadow.
    _bar.clip_contents = true
    _bar.mouse_filter = MOUSE_FILTER_STOP
    _bar.mouse_default_cursor_shape = CURSOR_MOVE
    _bar.gui_input.connect(_title_input)
    var icon := U.texture(_bar, null, U.ICON_SM)
    U.bind_icon(icon, Enamel.app_icon.bind(kind, &"sandbox.selected"))
    _caption = Enamel.label(U.trim(U.txt(_bar, "", U.LEAD, &"sandbox.chrome_text", U.HEAVY)), true)
    rename_window(caption)
    if slot >= 0:
        _place = _action("ShowOnDevice", L10n.text("Show on device"), "location", desk.show_in_world)
        _place.hide()
    _action("Minimize", L10n.text("Minimize"), "minus", desk.minimize)
    _maximize = _action("Maximize", L10n.text("Maximize"), "window_maximize", desk.maximize)
    _action("Close", L10n.text("Close"), "close", desk.close_window)
    # The frame paints the translucent paper once behind the tool or hosted app.
    client = U.panel(self, U.CLEAR, 0)
    client.name = "Client"
    client.clip_contents = true
    client.add_child(body)
    U.fill(body)
    resized.connect(_layout)
    U.watch_palette(self, _layout)
    U.watch_draw(self)
    _layout()


func _action(key: String, label: String, icon: String, action: Callable) -> Button:
    var button := U.button(_bar, "", action.bind(id), U.CLEAR, &"sandbox.chrome_text", icon, U.COMPACT, 0, 0)
    Enamel.window_button(button)
    button.name = key
    button.tooltip_text = label
    button.accessibility_name = label
    return button


func set_device(value: bool) -> void:
    has_device = value
    if not has_device: in_world = false
    if _place: _place.visible = has_device


func rename_window(caption: String) -> void:
    title = caption
    _caption.text = caption
    accessibility_name = caption


func present(area: Rect2, focused: bool) -> void:
    _resting_position = area.position
    size = area.size
    _place_frame(_progress)
    if focused != _focused:
        _focused = focused
        add_theme_stylebox_override("panel", _selected if focused else _normal)
    var label := L10n.text("Restore") if maximized else L10n.text("Maximize")
    if _maximize.accessibility_name != label:
        _maximize.tooltip_text = label
        _maximize.accessibility_name = label
        U.glyph_icon(_maximize, "window_restore" if maximized else "window_maximize", &"sandbox.chrome_text")
        Enamel.window_button(_maximize)
    show()


func expand_from(origin: Rect2) -> void:
    if U.reduced_motion or not origin.has_area(): return
    finish_expansion()
    _from = origin
    _expansion = U.motion(self, _place_frame, 0., 1., .22)
    if _expansion:
        _place_frame(0.)
        _expansion.finished.connect(finish_expansion)


func is_expanding() -> bool:
    return _expansion != null


func finish_expansion() -> void:
    if not _expansion: return
    _expansion.kill()
    _expansion = null
    _place_frame(1.)


func _place_frame(progress: float) -> void:
    _progress = progress
    if progress >= 1.:
        position = _resting_position
        scale = Vector2.ONE
    else:
        # Animate only the canvas transform. The browser sees the final
        # layout once, after the window finishes opening.
        position = _from.position.lerp(_resting_position, progress).round()
        scale = (_from.size / size.max(Vector2.ONE)).lerp(Vector2.ONE, progress)


func _layout() -> void:
    var inset := float(U.px(U.SNUG))
    _bar.position = Vector2(U.px(U.MD), inset)
    var title := Enamel.Box.title_height()
    _bar.size = Vector2(maxf(0., size.x - _bar.position.x - inset), title - inset)
    client.position = Vector2(inset, title)
    client.size = (size - client.position - Vector2.ONE * inset).max(Vector2.ZERO)


func _title_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        if event.double_click: desk.maximize(id)
        else: desk.begin_drag(self, _bar.get_global_transform_with_canvas() * event.position)


func _edges(at: Vector2) -> Vector2:
    if maximized or desk.is_tiled(self): return Vector2.ZERO
    var grip := U.px(U.SNUG)
    return Vector2(-1 if at.x < grip else int(at.x >= size.x - grip),
        -1 if at.y < grip else int(at.y >= size.y - grip))


func _get_cursor_shape(at: Vector2) -> CursorShape:
    var edge := _edges(at)
    if edge.x and edge.y: return CURSOR_FDIAGSIZE if edge.x == edge.y else CURSOR_BDIAGSIZE
    if edge.x: return CURSOR_HSIZE
    if edge.y: return CURSOR_VSIZE
    return CURSOR_ARROW


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        var edges := _edges(event.position)
        if edges: desk.begin_drag(self, get_global_transform_with_canvas() * event.position, edges)
