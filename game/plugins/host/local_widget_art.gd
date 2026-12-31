extends TextureRect
## Optional plugin art. The manifest fixes the URL. Status supplies only a
## revision and a bounded grid, so playback never needs a per-frame request.
const U := preload("res://ui/paint.gd")
const PanelView := preload("res://plugins/host/local_panel.gd")
const Assets := preload("res://plugins/host/assets.gd")
const MAX_FRAMES := 64
const MAX_FPS := 24

var _fallback: Texture2D
var _url: String
var _request: HTTPRequest
var _approved: Callable
var _spec := {}
var _sheet: AtlasTexture
var _elapsed := 0.
var _step := 0.


func setup(service: Dictionary, badge: Texture2D, approved := Callable()) -> void:
    name = "PluginWidgetArt"
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    texture = badge
    _fallback = badge
    _approved = approved
    set_process(false)
    var id: String = service.ui.widget.image
    if not id: return
    var image: Dictionary = service.ui.images[id]
    _url = service.origin + image.path
    accessibility_name = image.alt
    visibility_changed.connect(_sync)
    U.watch_palette(self, _sync)


static func description(value: Variant) -> Dictionary:
    if not value is Dictionary: return {}
    var key: Variant = value.get("key")
    if not key is String or not key or key.length() > 64 or not key.is_valid_hex_number() or key[0] in ["-", "+"]: return {}
    var columns := PanelView.number(value.get("columns", 1))
    var rows := PanelView.number(value.get("rows", 1))
    var fps := PanelView.number(value.get("fps", 0))
    if columns < 1 or rows < 1 or columns * rows > MAX_FRAMES or columns != floorf(columns) or rows != floorf(rows): return {}
    if fps < 0 or fps > MAX_FPS or (rows * columns > 1 and fps < 1): return {}
    return {"key": key, "columns": int(columns), "rows": int(rows), "fps": fps}


func display(value: Variant) -> void:
    if not _url: return
    var spec := description(value)
    if _spec != spec:
        _cancel()
        _spec = spec
        _elapsed = 0.
        _sheet = null
        texture = _fallback
    _sync()


func _cancel() -> void:
    if _request:
        _request.cancel_request()
        _request.queue_free()
        _request = null


func _sync() -> void:
    set_process(false)
    if not is_visible_in_tree() or not _spec or not _allowed():
        _cancel()
        return
    if _sheet:
        if _spec.fps > 0 and _spec.columns * _spec.rows > 1 and not U.reduced_motion:
            _step = U.seconds(1. / _spec.fps)
            set_process(_step > 0.)
        return
    if _request: return
    _request = HTTPRequest.new()
    _request.timeout = 4.
    _request.download_chunk_size = 128 * 1024
    _request.max_redirects = 0
    _request.accept_gzip = false
    _request.body_size_limit = PanelView.MAX_PNG
    add_child(_request)
    _request.request_completed.connect(_received.bind(_request), CONNECT_ONE_SHOT)
    if _request.request(_url, ["Accept: image/png", 'If-Match: "%s"' % _spec.key]) != OK: _cancel()


func _received(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray, source: HTTPRequest) -> void:
    if _request != source: return
    _request.queue_free()
    _request = null
    if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not _allowed(): return
    var image := Assets.read_png(bytes, Assets.IMAGE_EDGE)
    if not image or image.get_width() % _spec.columns or image.get_height() % _spec.rows: return
    _sheet = AtlasTexture.new()
    _sheet.atlas = ImageTexture.create_from_image(image)
    _sheet.filter_clip = true
    _sheet.region = Rect2(Vector2.ZERO, _sheet.atlas.get_size() / Vector2(_spec.columns, _spec.rows))
    texture = _sheet
    _sync()


func _allowed() -> bool:
    return _approved.is_null() or (_approved.is_valid() and _approved.call())


func _process(delta: float) -> void:
    if U.reduced_motion:
        set_process(false)
        return
    _elapsed += delta
    var frame: int = floori(_elapsed / _step) % (_spec.columns * _spec.rows)
    var cell := Vector2(frame % _spec.columns, floorf(float(frame) / _spec.columns))
    var region := Rect2(cell * _sheet.region.size, _sheet.region.size)
    if _sheet.region != region: _sheet.region = region
