extends Window
## Keep the browser's separate PiP toplevel in the game viewport. The same
## client still owns playback, its controls and the video or document pixels.
const U = preload("res://ui/paint.gd")

var _feeds
var _slot: int
var _main: Window
var _view: TextureRect
var _resize := Timer.new()


func setup(space, slot: int, info: Dictionary, order: int) -> void:
    _feeds = space.feeds
    _slot = slot
    _main = space.get_window()
    hide()
    name = "BrowserPicture%d" % slot
    title = info.get("title", "Picture in picture")
    always_on_top = true
    unfocusable = true
    disable_3d = true
    theme = U.theme()
    min_size = Vector2i(240, 130)
    size = Vector2i(info.get("width", 320), info.get("height", 180)).max(min_size)
    space.add_child(self)
    var backdrop := ColorRect.new()
    U.bind_color(backdrop, ^"color", &"desktop.window_letterbox")
    add_child(backdrop)
    U.fill(backdrop)
    _view = U.texture(backdrop, null, 0)
    _view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    U.fill(_view)
    position = Vector2i(_main.get_visible_rect().size) - size - Vector2i(20, 96) - Vector2i(24, 32) * order
    _clamp_position()
    _main.size_changed.connect(_clamp_position)
    _resize.one_shot = true
    _resize.wait_time = .10
    add_child(_resize)
    _resize.timeout.connect(_resize_client)
    size_changed.connect(_resize.start)
    close_requested.connect(_close)
    window_input.connect(_client_input)
    show()
    # Opening PiP keeps the browser's current focus. Clicking it later can
    # focus its own seat so the native playback controls work normally.
    unfocusable = false


func _process(_dt: float) -> void:
    var frame: Texture2D = _feeds.texture(_slot)
    if _view.texture != frame: _view.texture = frame


func _clamp_position() -> void:
    var minimum := Vector2i(8, 32)
    var extent := Vector2i(_main.get_visible_rect().size)
    position = position.clamp(minimum, (extent - size - Vector2i(8, 8)).max(minimum))


func _resize_client() -> void:
    if _feeds.info(_slot).get("resizable", false): _feeds.resize_client(_slot, size)


func _close() -> void:
    _feeds.close_app(_slot)


func _client_input(event: InputEvent) -> void:
    if event is InputEventKey:
        if event.pressed and event.keycode == KEY_ESCAPE:
            _close()
        elif _feeds.focus(_slot):
            _feeds.key(_slot, event)
        return
    if not event is InputEventMouse or not _view.texture: return
    var pixels := _view.texture.get_size()
    var extent := pixels * minf(_view.size.x / pixels.x, _view.size.y / pixels.y)
    var local: Vector2 = event.position - (_view.size - extent) * .5
    if not Rect2(Vector2.ZERO, extent).has_point(local): return
    var pixel := Vector2i(local * pixels / extent)
    if event is InputEventMouseButton and event.pressed: _feeds.focus(_slot)
    if _feeds.active == _slot: _feeds.pointer(_slot, event, pixel)
    elif event is InputEventMouseMotion: _feeds.cursor.hover(_slot, pixel)
