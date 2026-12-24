extends Window
## Present an existing in-game Linux client as an outer Wayland window.
signal return_requested

const U := preload("res://ui/paint.gd")

var token := ""
var _feeds
var _slot := -1
var _view: TextureRect
var _resize := Timer.new()


static func preferred_size(info: Dictionary) -> Vector2i:
    return Vector2i(int(info.get("width", 800)), int(info.get("height", 500))).clamp(Vector2i(320, 200), Vector2i(1440, 900))


func setup(app, slot: int, info: Dictionary, output: String) -> void:
    _slot = slot
    _feeds = app.feeds
    token = info.get("token", "")
    hide()
    force_native = true
    disable_3d = true
    theme = U.theme()
    title = "Puffin Bay app · %s · %s (%d)" % [output, info.get("title", L10n.text("App")), slot + 1]
    min_size = Vector2i(320, 200)
    size = preferred_size(info)
    app.add_child(self)
    var contents := U.fill(U.col(self, 0))
    var bar := U.sheet(contents, U.PAPER, 0, U.SM, U.XS)
    bar.mouse_filter = Control.MOUSE_FILTER_STOP
    bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
    bar.gui_input.connect(_drag_title.bind(bar))
    var toolbar := U.row(bar, U.SM)
    U.button(toolbar, L10n.text("Return to island"), func(): return_requested.emit(), U.FOG, U.INK, "left", U.TOOL)
    var surface := U.panel(contents, &"desktop.window_letterbox", 0)
    U.stretch(surface, true)
    _view = U.texture(surface, _feeds.texture(slot), 0)
    U.fill(_view)
    _view.mouse_filter = Control.MOUSE_FILTER_STOP
    _view.gui_input.connect(_pointer)
    _view.mouse_exited.connect(_leave_client)
    _resize.one_shot = true
    _resize.wait_time = .12
    add_child(_resize)
    _resize.timeout.connect(_resize_client)
    _view.resized.connect(func(): _resize.start())
    focus_entered.connect(func(): _feeds.focus(_slot))
    focus_exited.connect(_unfocus)
    close_requested.connect(func(): _feeds.close_app(_slot))
    window_input.connect(_key)
    show()
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED, get_window_id())


func _drag_title(event: InputEvent, bar: Control) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        start_drag()
        bar.accept_event()


func _process(_delta: float) -> void:
    var image: Texture2D = _feeds.texture(_slot)
    if _view.texture != image: _view.texture = image


func _resize_client() -> void:
    if _feeds.info(_slot).get("resizable", false) and _view.size.x > 0 and _view.size.y > 0:
        _feeds.resize_client(_slot, Vector2i(_view.size))


func _leave_client() -> void:
    if _feeds.cursor.slot == _slot: _feeds.cursor.leave()


func _unfocus() -> void:
    _leave_client()
    if _feeds.active == _slot: _feeds.blur()


func _key(event: InputEvent) -> void:
    if event is InputEventKey and _feeds.focus(_slot) and _feeds.key(_slot, event):
        set_input_as_handled()


func _pointer(event: InputEvent) -> void:
    if not _view.texture or not event is InputEventMouse: return
    var source := _view.texture.get_size()
    var extent := source * minf(_view.size.x / source.x, _view.size.y / source.y)
    var position_in_view: Vector2 = event.position - (_view.size - extent) * .5
    if not Rect2(Vector2.ZERO, extent).has_point(position_in_view):
        _leave_client()
        return
    var pixel := Vector2i(position_in_view * source / extent)
    if event is InputEventMouseButton and event.pressed: _feeds.focus(_slot)
    if not _feeds.pointer(_slot, event, pixel) and event is InputEventMouseMotion:
        _feeds.cursor.hover(_slot, pixel)
