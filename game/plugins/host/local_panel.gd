extends Node
## Render a loopback service's data with native controls and manifest-approved URLs.
const U := preload("res://ui/paint.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Assets := preload("res://plugins/host/assets.gd")
const Readings := preload("res://plugins/host/local_readings.gd")
const LocalModel := preload("res://plugins/host/local_model.gd")
const MAX_DATA := 16 * 1024
const MAX_PNG := 4 * 1024 * 1024
const MODEL_WAIT_MS := 30_000

var _data := HTTPRequest.new()
var _write := HTTPRequest.new()
var _image := HTTPRequest.new()
var _timer := Timer.new()
var _view: Dictionary
var _service: Dictionary
var _open: Callable
var _approved: Callable
var _body: VBoxContainer
var _header: HBoxContainer
var _actions: HBoxContainer
var _overflow: HFlowContainer
var _scroll: ScrollContainer
var _note: Label
var _photo: TextureRect
var _inline_art: TextureRect
var _badge: Texture2D
var _last_view := {}
var _frame := PackedByteArray()
var _thumb: ImageTexture
var _thumb_key := ""
var _pending_image := ""
var _inline_path := ""
var _paused := false
var _next_view := ""
var _model_deadline := 0


func setup(parent: Control, service: Dictionary, view: Dictionary, badge: Texture2D, open: Callable, approved: Callable) -> void:
    _service = service
    _view = view
    _badge = badge
    _open = open
    _approved = approved
    parent.add_child(self)
    _client(_data, MAX_DATA, _received)
    _client(_write, MAX_DATA, _saved)
    _client(_image, MAX_PNG, _received_image)
    _note = U.wrap(U.txt(parent, L10n.text("Connecting to the local service…"), U.SMALL, U.SOFT))
    _note.name = "PluginWindowStatus"
    var close := parent.find_child("WindowClose", true, false) as Button
    _header = close.get_parent()
    _actions = U.row(_header, U.SM)
    _header.move_child(_actions, close.get_index())
    _overflow = Layout.flow(parent)
    _actions.hide()
    _overflow.hide()
    _header.resized.connect(_place_actions)
    U.watch_palette(parent, _place_actions)
    if view.image:
        if view.refresh > 0:
            var pause := U.secondary(_actions, L10n.text("Pause"), Callable(), "pause")
            pause.name = "PluginWindowPause"
            pause.pressed.connect(_pause.bind(pause))
            _place_actions()
        var frame := U.sheet(parent, U.WHITE, U.R_CARD, U.SM, U.SM)
        _photo = U.thumbnail(frame, null, 0)
        _photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        U.stretch(_photo.get_parent_control(), true)
        _photo.name = "PluginWindowImage"
        _photo.accessibility_name = service.ui.images[view.image].alt
        U.stretch(_photo, true)
        _photo.resized.connect(_fit)
    else:
        _scroll = U.scroll(parent)
        _body = U.col(_scroll, U.LG)
        U.stretch(_body)
        _body.minimum_size_changed.connect(_fit)
    var overlay := parent.get_parent_control().get_parent_control()
    parent.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
    overlay.resized.connect(_fit)
    _fit()
    _timer.ignore_time_scale = true
    add_child(_timer)
    _timer.timeout.connect(_poll)
    if view.refresh > 0: _timer.start(view.refresh)
    _poll()


# Keep short windows centred on their contents. A long service response
# scrolls inside the normal book limits, leaving the header accessible.
func _fit() -> void:
    if not is_inside_tree(): return
    var shell := get_parent().get_parent() as Control
    var limit := minf(U.px(U.BOOK_HEIGHT), shell.get_parent_control().size.y - 2 * U.px(U.XXL))
    var content: Control = _photo if _photo else _scroll
    var chrome := shell.get_combined_minimum_size().y - content.get_combined_minimum_size().y
    var height: float
    if _photo:
        if _view.has("model"):
            height = _photo.size.x
        elif _photo.texture:
            height = _photo.size.x / _photo.texture.get_size().aspect()
        else:
            height = U.px(U.EDIT_PAGE)
    else:
        height = _body.get_combined_minimum_size().y
    content.custom_minimum_size.y = minf(height, maxf(U.px(U.ACTION), limit - chrome))


func _client(client: HTTPRequest, limit: int, completed: Callable) -> void:
    client.timeout = 4.
    client.max_redirects = 0
    client.body_size_limit = limit
    client.accept_gzip = false
    add_child(client)
    client.request_completed.connect(completed)


func _idle(client: HTTPRequest) -> bool:
    return client.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED


func _poll() -> void:
    if not _approved.call() or _paused: return
    if _view.data and _idle(_data) and _idle(_write):
        _data.request(_service.origin + _view.data, ["Accept: application/json"])
    if _view.has("model") and _idle(_image):
        if _model_deadline == 0:
            _model_deadline = Time.get_ticks_msec() + MODEL_WAIT_MS
        if Time.get_ticks_msec() >= _model_deadline:
            _fallback_image()
            return
        _image.body_size_limit = Assets.MAX_GLB
        if _image.request(_service.origin + _view.model, ["Accept: model/gltf-binary"]) != OK:
            _fallback_image()
    elif _view.image and _idle(_image):
        _get_image(_view.image)
    elif is_instance_valid(_inline_art) and not _thumb and _idle(_image):
        _pending_image = _inline_path
        _get_image(_inline_path)


func _get_image(id: String) -> void:
    if not _approved.call(): return
    var images: Dictionary = _service.ui.images
    if images.has(id): _image.request(_service.origin + images[id].path, ["Accept: image/png"])


func _fallback_image() -> void:
    _model_deadline = 0
    _image.body_size_limit = MAX_PNG
    _get_image(_view.image)


func _pause(button: Button) -> void:
    _paused = not _paused
    button.text = L10n.text("Resume") if _paused else L10n.text("Pause")
    U.glyph_icon(button, "play" if _paused else "pause", U.INK)
    _place_actions()
    if _paused:
        _image.cancel_request()
        _show_note(L10n.text("Paused"))
    else:
        _frame.clear()
        _show_note(L10n.text("Waiting for an image"))
        _poll()


func _show_note(message: String) -> void:
    _note.text = message
    _note.visible = not message.is_empty()


func _received(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if not _approved.call() or not _idle(_write): return
    var data := _decode(bytes) if result == HTTPRequest.RESULT_SUCCESS and status == 200 else {}
    if not data:
        _show_note(L10n.text("Can’t reach the local companion."))
        if _body:
            U.clear(_body)
            _buttons([])
        _last_view = {}
        return
    if _body and data != _last_view: _render(data)
    _last_view = data


func _render(data: Dictionary) -> void:
    var focus := get_viewport().gui_get_focus_owner()
    var name_to_restore := focus.name if focus and _body.is_ancestor_of(focus) else &""
    var offset := _scroll.scroll_vertical
    U.clear(_body)
    _inline_art = null
    if data.get("buttons") != _last_view.get("buttons"):
        _buttons(array(data.get("buttons"), 6))
    var index := 0
    for raw: Variant in array(data.get("blocks"), 12):
        var block := dictionary(raw)
        match block.get("type"):
            "text":
                U.wrap(U.txt(_body, words(block.get("text"), 360), U.BODY, U.SOFT))
            "summary":
                _summary(block)
            "facts":
                Readings.facts(U.sheet(_body, U.WHITE, U.R_CARD, U.XL, U.MD), block.get("items"))
            "table":
                Readings.table(_body, block)
            "tiles":
                _tiles(block)
            "form":
                if _service.ui.action: _form(block, index)
            "select":
                if _service.ui.action: _select(block, index)
        index += 1
    _show_note("")
    if name_to_restore:
        var target := _body.find_child(String(name_to_restore), true, false) as Control
        if target: target.grab_focus()
    _scroll.set_deferred("scroll_vertical", offset)


func _buttons(buttons: Array) -> void:
    U.clear(_actions)
    U.clear(_overflow)
    var primary := false
    for raw: Variant in buttons:
        var button := dictionary(raw)
        var title := words(button.get("label"), 60)
        var view := words(button.get("view"), 32)
        var icon := words(button.get("icon"), 40)
        if title and _service.ui.views.has(view):
            var activate := _open.bind(view)
            var control: Button
            if button.get("primary") == true and not primary:
                control = U.primary(_actions, title, activate, icon)
                primary = true
            else:
                control = U.secondary(_actions, title, activate, icon)
            control.name = "PluginView_" + view
        elif title and button.get("refresh") == true:
            U.round_btn(_actions, "reload", title, _poll).name = "PluginWindowRefresh"
    _place_actions()


func _place_actions() -> void:
    var controls := _actions.get_children() + _overflow.get_children()
    var space := U.px(U.PICKER) + U.px(U.SM) * controls.size()
    for item: Control in _header.get_children():
        if item is Button: space += item.get_combined_minimum_size().x + U.px(U.MD)
    for button: Control in controls: space += button.get_combined_minimum_size().x
    var inline := space <= _header.size.x
    var target: Control = _actions if inline else _overflow
    for button: Control in controls:
        if button.get_parent() != target: button.reparent(target, false)
    _actions.visible = inline and not controls.is_empty()
    _overflow.visible = not inline and not controls.is_empty()


func _summary(block: Dictionary) -> void:
    var sheet := U.sheet(_body, U.WHITE, U.R_CARD, U.XL, U.LG)
    var row := U.row(sheet, U.XL)
    var image := words(block.get("image"), 32)
    var view := words(block.get("view"), 32)
    var key := words(block.get("key"), 120)
    if image and _service.ui.images.has(image) and _service.ui.views.has(view):
        var button := U.button(row, "", _open.bind(view), U.FACE, U.INK, "", U.TILE_LG, 0, U.R_CONTROL)
        button.name = "PluginWindowThumbnail"
        button.accessibility_name = _service.ui.images[image].alt
        button.tooltip_text = button.accessibility_name
        button.size_flags_vertical = U.MID
        U.min_width(button, U.TILE_LG)
        var fit := func():
            var edge := U.TILE_SM if sheet.size.x < U.px(U.LIMIT) + U.px(U.WIDE) else U.TILE_LG
            U.min_width(button, edge)
            U.min_height(button, edge)
        sheet.resized.connect(fit)
        if key != _thumb_key or image != _inline_path:
            _image.cancel_request()
            _thumb = null
            _thumb_key = key
            _inline_path = image
        _inline_art = U.texture(button, _thumb if _thumb else _badge, 0)
        U.fill(_inline_art, U.SM)
        button.disabled = not _thumb
        if not _thumb and _idle(_image):
            _pending_image = image
            _get_image(image)
    var info := U.stretch(U.col(row, U.SNUG, BoxContainer.ALIGNMENT_CENTER))
    var top := U.row(info, U.SM)
    var status := U.wrap(U.txt(top, words(block.get("status"), 80), U.HEADING, U.PINE, U.HEAVY))
    status.name = "PluginWindowSummaryStatus"
    var progress := number(block.get("progress"))
    if progress >= 0.:
        var percent := U.txt(top, "%d%%" % roundi(clampf(progress, 0., 1.) * 100.), U.TITLE, U.PINE, U.HEAVY)
        percent.name = "PluginWindowPercent"
    var title := U.wrap(U.txt(info, words(block.get("title"), 120), U.BODY, U.INK, U.STRONG))
    title.name = "PluginWindowSummaryTitle"
    var detail := words(block.get("detail"), 240)
    if detail: U.wrap(U.txt(info, detail, U.SMALL, U.SOFT))
    if progress >= 0.:
        var meter := U.progress_bar(info, U.GAP)
        meter.name = "PluginWindowProgress"
        meter.value = clampf(progress, 0., 1.) * 100.
        meter.accessibility_name = L10n.text("Progress")
    Readings.facts(info, block.get("facts"), true)


func _tiles(block: Dictionary) -> void:
    var header := U.row(_body, U.MD)
    U.txt(header, words(block.get("title"), 60), U.BODY, U.PINE, U.HEAVY)
    U.wrap(U.txt(header, words(block.get("note"), 80), U.CAPTION, U.SOFT))
    var grid := Layout.tiles(_body, 5, U.TILE_MD)
    for raw: Variant in array(block.get("items"), 10):
        var item := dictionary(raw)
        var active: bool = item.get("active") == true
        var tile := U.sheet(grid, U.MINT if active else U.WHITE, U.R_CONTROL, U.SM, U.SM)
        U.stretch(tile)
        var body := U.col(tile, U.XXS, BoxContainer.ALIGNMENT_CENTER)
        var head := U.row(body, U.XS, BoxContainer.ALIGNMENT_CENTER)
        var color := words(item.get("color"), 9)
        if color.begins_with("#") and Color.html_is_valid(color):
            var dot := U.panel(head, Color(color), U.R_CHIP)
            U.min_width(dot, U.ICON_XS)
            U.min_height(dot, U.ICON_XS)
            dot.size_flags_vertical = U.MID
        U.txt(head, words(item.get("label"), 32), U.SMALL, U.PINE, U.HEAVY)
        U.txt(body, words(item.get("value"), 40), U.LEAD, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        U.wrap(U.txt(body, words(item.get("note"), 48), U.CAPTION, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
        var detail := words(item.get("detail"), 48)
        if detail: U.wrap(U.txt(body, detail, U.CAPTION, U.INK, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
        tile.accessibility_description = words(item.get("description"), 80)


func _form(block: Dictionary, index: int) -> void:
    var text := words(block.get("label"), 60)
    var field := U.col(U.sheet(_body, U.WHITE, U.R_CARD, U.LG, U.LG), U.SM)
    U.txt(field, text, U.BODY, U.INK, U.HEAVY)
    var controls := Layout.flow(field)
    var input := U.input(controls, words(block.get("placeholder"), 80), "", U.ACTION)
    U.min_width(input, U.PICKER)
    input.name = "PluginWindowInput%d" % index
    input.accessibility_name = text
    input.max_length = 128
    var submit := func(): _post(block, input.text)
    U.primary(controls, words(block.get("submit"), 32), submit).name = "PluginWindowSubmit%d" % index
    input.text_changed.connect(func(_text: String):
        if _idle(_write): _show_note(""))
    input.text_submitted.connect(func(_text: String): submit.call())


func _select(block: Dictionary, index: int) -> void:
    var text := words(block.get("label"), 60)
    var field := U.col(U.sheet(_body, U.WHITE, U.R_CARD, U.LG, U.LG), U.SM)
    U.txt(field, text, U.BODY, U.INK, U.HEAVY)
    var controls := Layout.flow(field)
    var select := U.dropdown(controls, text)
    U.stretch(select)
    select.name = "PluginWindowSelect%d" % index
    var selected := -1
    for raw: Variant in array(block.get("items"), 16):
        var item := dictionary(raw)
        var id := words(item.get("value"), 128)
        if not id: continue
        select.add_item(words(item.get("label"), 80))
        select.set_item_metadata(select.item_count - 1, id)
        if id == block.get("selected"): selected = select.item_count - 1
    select.select(maxi(0, selected))
    if select.item_count == 0: return
    U.secondary(controls, words(block.get("submit"), 32),
        func(): _post(block, select.get_selected_metadata()))
    var remove := dictionary(block.get("remove"))
    if remove:
        U.secondary(controls, words(remove.get("submit"), 32),
            func(): _post(remove, select.get_selected_metadata()), "trash")


func _post(block: Dictionary, value: String) -> void:
    var action := words(block.get("action"), 32)
    if not action or not value.strip_edges() or not _approved.call() or not _idle(_write): return
    _next_view = words(block.get("next"), 32)
    _data.cancel_request()
    _show_note(L10n.text("Saving…"))
    var headers := ["Content-Type: application/json", "Accept: application/json", "Origin: " + _service.origin]
    var payload := JSON.stringify({"action": action, "value": value.strip_edges().left(128)})
    if _write.request(_service.origin + _service.ui.action, headers, HTTPClient.METHOD_POST, payload) != OK:
        _show_note(L10n.text("Couldn’t save local settings."))


func _saved(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if not _approved.call(): return
    var reply := _decode(bytes)
    if result != HTTPRequest.RESULT_SUCCESS or status != 200:
        var error := words(reply.get("error"), 160)
        _show_note(error if error else L10n.text("Couldn’t save local settings."))
        return
    if _service.ui.views.has(_next_view): _open.call(_next_view)
    else:
        _show_note("")
        _poll()


func _received_image(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
    if not _approved.call() or _paused: return
    if _model_deadline > 0:
        if result == HTTPRequest.RESULT_SUCCESS and status == 202 and Time.get_ticks_msec() < _model_deadline:
            _timer.one_shot = true
            _timer.start(.5)
            return
        var model := Assets.model(bytes) if result == HTTPRequest.RESULT_SUCCESS and status == 200 else {}
        if not model.has("scene"):
            _fallback_image()
            return
        _model_deadline = 0
        LocalModel.new().setup(_photo, _actions, model)
        get_parent().move_child(_note, -1)
        _note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        _show_note(L10n.text("Drag to turn"))
        _place_actions()
        _fit()
        return
    if result != HTTPRequest.RESULT_SUCCESS or status != 200:
        if _photo:
            _photo.texture = null
            _frame.clear()
            _show_note(L10n.text("Waiting for an image") if status == 204 else L10n.text("No image from the companion"))
        return
    if _photo and _frame == bytes: return
    var png := Assets.read_png(bytes, Assets.IMAGE_EDGE)
    if not png:
        if _photo and not _photo.texture: _show_note(L10n.text("No image from the companion"))
        return
    if _photo:
        _frame = bytes
        var texture := _photo.texture as ImageTexture
        if texture and texture.get_size() == Vector2(png.get_size()) and texture.get_format() == png.get_format():
            texture.update(png)
        else:
            _photo.texture = ImageTexture.create_from_image(png)
            _fit()
        _show_note("")
    elif is_instance_valid(_inline_art) and _pending_image == _inline_path:
        _thumb = ImageTexture.create_from_image(png)
        _inline_art.texture = _thumb
        _inline_art.get_parent().disabled = false


static func _decode(bytes: PackedByteArray) -> Dictionary:
    if not Assets._limited_nesting(bytes): return {}
    var json := JSON.new()
    if json.parse(bytes.get_string_from_utf8()) != OK: return {}
    return dictionary(json.data)


static func words(value: Variant, limit: int) -> String:
    return Readings.words(value, limit)


static func dictionary(value: Variant) -> Dictionary:
    return value if value is Dictionary else {}


static func array(value: Variant, limit: int) -> Array:
    return value.slice(0, limit) if value is Array else []


static func number(value: Variant) -> float:
    return float(value) if (value is int or value is float) and is_finite(value) else -1.
