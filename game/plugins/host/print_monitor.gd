extends Node
## A host-rendered readout. The approved manifest supplies every request path.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Assets := preload("res://plugins/host/assets.gd")
const MAX_DATA := 16 * 1024
const MAX_PNG := 4 * 1024 * 1024
const MAX_TOOLS := 8

var _panel: Dictionary
var _origin: String
var _view: String
var _active: Callable
var _open: Callable
var _data := HTTPRequest.new()
var _image := HTTPRequest.new()
var _timer := Timer.new()
var _status: Label
var _job: Label
var _percent: Label
var _progress: ProgressBar
var _timing: Label
var _axes: Label
var _thumbnail: Button
var _photo: TextureRect
var _badge: Texture2D
var _tiles: GridContainer
var _tool_readings := []
var _previous_image := PackedByteArray()
var _job_key := ""
var _paused := false


func setup(parent: Control, service: Dictionary, badge: Texture2D, view: String, show_view: Callable, active: Callable) -> void:
    _panel = service.panel
    _origin = service.origin
    _view = view
    _badge = badge
    _open = show_view
    _active = active
    parent.add_child(self)
    _request_node(_data, MAX_DATA, _show_reading)
    _request_node(_image, MAX_PNG, _show_image)
    if _view == "readings":
        _readings(parent)
    else:
        _picture(parent)
    _timer.ignore_time_scale = true
    add_child(_timer)
    _timer.timeout.connect(_poll)
    _timer.start(.5 if _view == "camera" else 2.)
    _poll()


func _request_node(client: HTTPRequest, limit: int, done: Callable) -> void:
    client.timeout = 4.
    client.max_redirects = 0
    client.body_size_limit = limit
    client.accept_gzip = false
    add_child(client)
    client.request_completed.connect(done)


func _readings(parent: Control) -> void:
    var controls := Layout.flow(parent)
    if _panel.camera:
        U.secondary(controls, L10n.text("Camera"), _open.bind("camera"), "video_camera").name = "MonitorOpenCamera"
    U.secondary(controls, L10n.text("Refresh"), _poll, "reload").name = "MonitorRefresh"
    var card := U.col(U.sheet(parent, U.WHITE, U.R_CARD, U.MD, U.MD), U.SM)
    var row := U.row(card, U.MD)
    var preview := U.col(row, U.SM, BoxContainer.ALIGNMENT_CENTER)
    _thumbnail = U.button(preview, "", _open.bind("preview"), U.FACE, U.INK, "", U.TILE_SM, 0, U.R_CONTROL)
    _thumbnail.name = "MonitorPreview"
    _thumbnail.accessibility_name = L10n.text("Enlarge slicer preview")
    _thumbnail.tooltip_text = _thumbnail.accessibility_name
    U.min_width(_thumbnail, U.TILE_SM)
    _photo = U.texture(_thumbnail, _badge, 0)
    U.fill(_photo, U.SM)
    _thumbnail.disabled = true
    var info := U.stretch(U.col(row, U.XS, BoxContainer.ALIGNMENT_CENTER))
    _status = U.wrap(U.txt(info, L10n.text("Waiting for a reading"), U.SMALL, U.PINE, U.HEAVY))
    _status.name = "MonitorStatus"
    _job = U.wrap(U.txt(info, "", U.LEAD, U.INK, U.HEAVY))
    _job.name = "MonitorJob"
    _timing = U.wrap(U.txt(info, "", U.CAPTION, U.SOFT))
    _percent = U.txt(card, "", U.SMALL, U.PINE, U.HEAVY)
    _progress = U.progress_bar(card, U.SM)
    _progress.name = "MonitorProgress"
    _progress.accessibility_name = L10n.text("Print progress")
    _progress.hide()
    var heading := U.row(parent, U.MD)
    U.txt(heading, L10n.text("Temperatures"), U.LEAD, U.PINE, U.HEAVY)
    _axes = U.wrap(U.txt(heading, "", U.CAPTION, U.SOFT))
    U.interface_text(_axes)
    _tiles = Layout.tiles(parent, 5, U.TILE_MD)


func _picture(parent: Control) -> void:
    if _view == "camera":
        var pause := U.secondary(Layout.flow(parent), L10n.text("Pause camera"), Callable(), "video_camera")
        pause.name = "MonitorPauseCamera"
        pause.pressed.connect(_toggle_camera.bind(pause))
    _status = U.wrap(U.txt(parent, L10n.text("Waiting for an image"), U.SMALL, U.SOFT))
    _status.name = "MonitorImageStatus"
    var backing := U.sheet(parent, U.WHITE, U.R_CARD, U.SM, U.SM)
    U.stretch(backing, true)
    U.min_height(backing, U.TILE_LG)
    _photo = U.texture(backing, null, 0)
    _photo.name = "MonitorImage"
    _photo.accessibility_name = L10n.text("Live printer camera image") if _view == "camera" else L10n.text("Slicer preview")
    U.stretch(_photo, true)


func _toggle_camera(button: Button) -> void:
    _paused = not _paused
    button.text = L10n.text("Resume camera") if _paused else L10n.text("Pause camera")
    if _paused:
        _image.cancel_request()
        _status.text = L10n.text("Camera paused")
    else:
        _previous_image.clear()
        _poll()


func _poll() -> void:
    if not _active.call() or _paused: return
    if _view == "readings":
        if _data.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
            _data.request(_origin + _panel.readings, ["Accept: application/json"])
    elif _panel.get(_view, "") and _image.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
        _get_image(_view)


func _get_image(kind: String) -> void:
    _image.request(_origin + _panel[kind], ["Accept: image/png"])


func _show_reading(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if not _active.call(): return
    var raw: Variant
    if result == HTTPRequest.RESULT_SUCCESS and status == 200 and Assets._limited_nesting(bytes):
        var json := JSON.new()
        if json.parse(bytes.get_string_from_utf8()) == OK: raw = json.data
    if not raw is Dictionary:
        _clear_reading(L10n.text("Can’t reach the local companion."))
        return
    var state: Variant = raw.get("connection")
    if state != "ready":
        var note := L10n.text("Waiting for a reading")
        if state == "unpaired": note = L10n.text("Pair a printer in the companion to see its print here.")
        elif state == "offline": note = L10n.text("Can’t reach this printer")
        _clear_reading(note)
        return
    var job := _dictionary(raw.get("job"))
    var file := _text(job.get("name"), 120)
    var activity := _text(job.get("state"), 20)
    var progress := clampf(_number(job.get("progress")), 0., 1.)
    _status.text = _activity(activity)
    _job.text = file if file else L10n.text("No active print")
    _progress.visible = not file.is_empty()
    _percent.text = "%d%%" % roundi(progress * 100.) if file else ""
    U.progress_to(_progress, progress * 100.)
    _timing.text = _job_timing(job) if file else ""
    var key := _text(job.get("key"), 120)
    var has_preview: bool = not key.is_empty() and job.get("preview") == true and not _panel.preview.is_empty()
    if not has_preview or key != _job_key:
        _image.cancel_request()
        _previous_image.clear()
        _photo.texture = _badge
        _thumbnail.disabled = true
        _job_key = key if has_preview else ""
    if has_preview and _thumbnail.disabled and _image.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
        _get_image("preview")
    var position: Variant = raw.get("position")
    _axes.text = L10n.text("%.1f / %.1f / %.1f mm") % [_number(position[0]), _number(position[1]), _number(position[2])] \
        if position is Array and position.size() >= 3 else ""
    var heaters := []
    var bed := _dictionary(raw.get("bed"))
    if bed: heaters.append(bed.merged({"label": L10n.text("Bed")}, true))
    var tools: Variant = raw.get("tools")
    var active := int(_number(raw.get("active_tool"), -1.))
    if tools is Array:
        for index in mini(tools.size(), MAX_TOOLS):
            var tool := _dictionary(tools[index])
            heaters.append(tool.merged({"label": L10n.text("Tool %d") % (index + 1), "active": index == active}, true))
    _temperatures(heaters)


func _clear_reading(note: String) -> void:
    _status.text = note
    _job.text = ""
    _timing.text = ""
    _axes.text = ""
    _percent.text = ""
    _progress.hide()
    _thumbnail.disabled = true
    _photo.texture = _badge
    _image.cancel_request()
    _job_key = ""
    _previous_image.clear()
    _temperatures([])


func _temperatures(heaters: Array) -> void:
    if heaters == _tool_readings: return
    _tool_readings = heaters
    U.clear(_tiles)
    for heater: Dictionary in heaters:
        var active: bool = heater.get("active", false)
        var tile := U.sheet(_tiles, U.MINT if active else U.WHITE, U.R_CONTROL, U.SM, U.SM)
        var body := U.col(tile, U.XXS, BoxContainer.ALIGNMENT_CENTER)
        var label := U.row(body, U.XS, BoxContainer.ALIGNMENT_CENTER)
        var paint := _text(heater.get("color"), 9)
        if paint.begins_with("#") and Color.html_is_valid(paint):
            var swatch := U.panel(label, Color(paint), U.R_CHIP)
            U.min_width(swatch, U.ICON_XS)
            U.min_height(swatch, U.ICON_XS)
            swatch.size_flags_vertical = U.MID
        U.txt(label, heater.label, U.SMALL, U.PINE, U.HEAVY)
        var current := _number(heater.get("temperature"), INF)
        var target := _number(heater.get("target"), INF)
        U.txt(body, "%d °C" % roundi(current) if is_finite(current) else "—",
            U.LEAD, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        var goal := "—"
        if is_finite(target): goal = L10n.text("Target %d °C") % roundi(target) if target > 0. else L10n.text("Off")
        U.txt(body, goal, U.CAPTION, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
        var material := _text(heater.get("material"), 24)
        if heater.get("loaded") == false: material = L10n.text("Empty spool")
        if material: U.wrap(U.txt(body, material, U.CAPTION, U.INK, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
        if active: tile.accessibility_description = L10n.text("Active tool")


func _show_image(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if not _active.call() or _paused or (_view == "readings" and _job_key.is_empty()): return
    if result != HTTPRequest.RESULT_SUCCESS or status != 200:
        if _view != "readings":
            _status.text = L10n.text("No image from the companion")
            _photo.texture = null
            _previous_image.clear()
        return
    if bytes == _previous_image: return
    var png := Assets.read_png(bytes, Assets.IMAGE_EDGE)
    if not png: return
    _previous_image = bytes
    var texture := _photo.texture as ImageTexture
    if _view != "readings" and texture and texture.get_size() == Vector2(png.get_size()) and texture.get_format() == png.get_format():
        texture.update(png)
    else:
        _photo.texture = ImageTexture.create_from_image(png)
    if _view == "readings":
        _thumbnail.disabled = false
    else:
        _status.text = L10n.text("Live camera") if _view == "camera" else ""


static func _job_timing(job: Dictionary) -> String:
    var layer := int(_number(job.get("layer")))
    var layers := int(_number(job.get("layers")))
    var seconds := int(_number(job.get("elapsed")))
    var estimate := int(_number(job.get("estimated")))
    var speed := _number(job.get("speed"))
    var height := _number(job.get("height"))
    var layer_height := _number(job.get("layer_height"))
    var pieces: Array[String] = []
    if layer > 0 and layers >= layer: pieces.append(L10n.text("Layer %d / %d") % [layer, layers])
    if seconds > 0: pieces.append(L10n.text("%s elapsed") % _duration(seconds))
    if estimate > seconds: pieces.append(L10n.text("%s remaining") % _duration(estimate - seconds))
    if speed > 0.: pieces.append(L10n.text("%d%% speed") % roundi(speed * 100.))
    if height > 0.: pieces.append(L10n.text("%.1f mm tall") % height)
    if layer_height > 0.: pieces.append(L10n.text("%.2f mm layers") % layer_height)
    return " · ".join(pieces)


static func _activity(state: String) -> String:
    match state:
        "printing": return L10n.text("Printing")
        "paused": return L10n.text("Paused")
        "complete": return L10n.text("Print complete")
        "cancelled": return L10n.text("Print cancelled")
        "error", "not ready": return L10n.text("Print error")
    return L10n.text("Ready")


static func _duration(seconds: int) -> String:
    if seconds >= 3600: return L10n.text("%dh %02dm") % [floori(seconds / 3600.), floori(seconds / 60.) % 60]
    return L10n.text("%dm %02ds") % [floori(seconds / 60.), seconds % 60]


static func _text(value: Variant, length: int) -> String:
    return value.strip_escapes().left(length) if value is String else ""


static func _number(value: Variant, fallback := 0.) -> float:
    return clampf(float(value), -1.e7, 1.e7) if (value is int or value is float) and is_finite(value) else fallback


static func _dictionary(value: Variant) -> Dictionary:
    return value if value is Dictionary else {}
