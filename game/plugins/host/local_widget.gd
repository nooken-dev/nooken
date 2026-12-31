extends Control
## A plugin's status payload can populate a card in the normal HUD strip.
const U := preload("res://ui/paint.gd")
const LocalPanel := preload("res://plugins/host/local_panel.gd")
const Artwork := preload("res://plugins/host/local_widget_art.gd")
const ART_WIDTH := .36

var _card: Button
var _widgets
var _art: Artwork
var _body: VBoxContainer
var _button: Button
var _tone := ""
var _title: Label
var _activity: Label
var _percent: Label
var _reading: HBoxContainer
var _status: Label
var _detail: Label
var _meter: ProgressBar
var _name: String
var _key: String


func mount(widgets, key: String, title: String, badge: Texture2D, open: Callable, shortcut: Callable,
        shortcut_title: String, icon: String, service: Dictionary, approved := Callable()) -> void:
    _widgets = widgets
    _name = title
    _key = key
    _card = widgets.create_card(key, title, open, _height)
    _card.name = "PluginWidget_" + key.validate_node_name()
    _card.add_child(self)
    U.fill(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    if badge or service.ui.widget.image:
        _art = Artwork.new()
        add_child(_art)
        _art.setup(service, badge, approved)
        U.fill(_art)
        _art.anchor_right = ART_WIDTH
    _body = U.col(self, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.fill(_body)
    var head := U.row(_body, U.XS)
    _title = U.trim(U.txt(head, title, U.SMALL, U.SOFT, U.STRONG))
    if shortcut.is_valid():
        _button = U.round_btn(head, icon, shortcut_title, shortcut, U.DENSE, U.CLEAR)
        _button.name = "PluginWidgetShortcut"
        U.icon_width(_button, U.ICON_MD)
        _button.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
        _button.mouse_filter = Control.MOUSE_FILTER_STOP
        widgets._accept_drops(_button)
    _status = U.trim(U.txt(_body, "", U.BODY, U.INK, U.HEAVY))
    _status.name = "PluginWidgetStatus"
    _reading = U.row(_body, U.XS)
    _activity = U.trim(U.txt(_reading, "", U.SMALL, U.INK, U.STRONG))
    _activity.name = "PluginWidgetActivity"
    _percent = U.txt(_reading, "", U.LEAD, U.PINE, U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT)
    _percent.name = "PluginWidgetPercent"
    _meter = U.progress_bar(_body, U.SNUG)
    _meter.name = "PluginWidgetProgress"
    _detail = U.trim(U.txt(_body, "", U.CAPTION, U.SOFT))
    _detail.resized.connect(_fit_detail)
    widgets.presentation_changed.connect(_style)
    _style()
    update(null)
    widgets.show_card(key, true)


func update(body: Variant) -> void:
    var payload := {}
    if body is String:
        var parsed := LocalPanel._decode(body.to_utf8_buffer())
        payload = LocalPanel.dictionary(parsed.get("widget"))
    if _art: _art.display(payload.get("art"))
    var tone := LocalPanel.words(payload.get("tone"), 12)
    if _tone != tone:
        _tone = tone
        _indicator()
    var status := LocalPanel.words(payload.get("title"), 100)
    var detail := LocalPanel.words(payload.get("detail"), 100)
    _status.text = status if status else L10n.text("Waiting for the local service")
    _detail.text = detail
    _activity.text = LocalPanel.words(payload.get("status"), 60)
    var fraction := LocalPanel.number(payload.get("progress"))
    _meter.visible = fraction >= 0.
    _percent.visible = _meter.visible
    _reading.visible = _meter.visible or not _activity.text.is_empty()
    if _meter.visible:
        var percent := clampf(fraction, 0., 1.) * 100.
        _percent.text = "%d%%" % roundi(percent)
        _meter.accessibility_name = L10n.text("Progress") + " " + _percent.text
        U.progress_to(_meter, percent)
    else: _percent.text = ""
    _fit_detail()
    var reading := (_activity.text + " " + _percent.text).strip_edges()
    var lines := PackedStringArray([_name, _status.text, reading, detail])
    var notes: Variant = payload.get("notes", [])
    if notes is Array:
        for line: Variant in notes.slice(0, 6):
            var note := LocalPanel.words(line, 100)
            if note: lines.append(note)
    _card.tooltip_text = "\n".join(lines).strip_edges()
    _card.accessibility_name = _card.tooltip_text.replace("\n", ". ")


func unmount() -> void:
    if _art: _art.display(null)
    _widgets.show_card(_key, false)
    _card.queue_free()


func _illustrated(width: int, compact: bool) -> bool:
    return _art != null and not compact and width >= U.px(U.WIDGET_ILLUSTRATED_WIDTH)


func _height(width: int, compact: bool) -> int:
    var illustrated := _illustrated(width, compact)
    var small := compact or width < U.px(U.PICKER)
    var height: float = U.px(U.TILE_MD if small else U.TILE_LG)
    if _body:
        height = maxf(height, _body.get_combined_minimum_size().y + 2 * U.px(U.SM))
    return ceili(height + (U.px(U.SECTION) if illustrated else 0.))


func _fit_detail() -> void:
    _detail.visible = not _widgets.compact and _widgets.actual_width >= U.px(U.PICKER) and not _detail.text.is_empty()
    if _detail.visible:
        var face := _detail.get_theme_font(&"font")
        var measured := face.get_string_size(_detail.text, HORIZONTAL_ALIGNMENT_LEFT, -1, U.px(U.CAPTION))
        U.type_size(_detail, U.MICRO if measured.x > _detail.size.x else U.CAPTION)


func _adapt() -> void:
    var small: bool = _widgets.compact or _widgets.actual_width < U.px(U.PICKER)
    var illustrated := _illustrated(_widgets.actual_width, _widgets.compact)
    var crown := U.px(U.SECTION) if illustrated else 0
    if _art: _art.visible = illustrated
    _body.anchor_left = ART_WIDTH if illustrated else 0.
    U.inset_x(_body, U.SM if illustrated else U.MD, U.MD)
    _body.offset_top = crown + U.px(U.SM)
    _body.offset_bottom = -U.px(U.SM)
    U.separation(_body, U.XXS if small else U.XS)
    _fit_detail()
    U.type_size(_title, U.CAPTION if small else U.SMALL)
    U.type_size(_status, U.SMALL if small else U.LEAD)
    U.type_size(_percent, U.SMALL if small else U.LEAD)
    U.type_size(_activity, U.CAPTION if small else U.SMALL)
    # Reserve headroom inside the stack. Only the illustration clears the top edge.
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
        var plate := _card.get_theme_stylebox(state) as StyleBoxFlat
        plate.expand_margin_top = -crown + (U.px(U.FOCUS) if state == "focus" else 0.)


func _paint(role: String, fallback: Variant) -> Variant:
    var paint := StringName("plugins.%s.widget_%s" % [_key, role])
    if not _widgets.game_style and U.Palette.plugin_state(paint, "") is Color: return paint
    return fallback


func _indicator() -> void:
    var accent: Variant = _paint("accent", U.PINE if _widgets.game_style else &"hud_widgets.online")
    if _tone in ["warning", "error"]: accent = _paint(_tone, accent)
    U.font_color(_activity, accent)
    _meter.add_theme_stylebox_override("fill", U.plate(&"slider_fill" if _widgets.game_style else accent, U.R_TRACK))


func _style() -> void:
    var themed: bool = _widgets.game_style
    var ink: Variant = _paint("ink", U.INK if themed else &"hud_widgets.ink")
    var muted: Variant = _paint("muted", U.SOFT if themed else &"hud_widgets.muted")
    var surface: Variant = _paint("surface", null)
    if surface != null:
        U.style_button(_card, surface, ink, U.R_CARD, 0, _paint("edge", U.CLEAR))
    U.font_color(_title, ink)
    U.font_color(_detail, muted)
    U.font_color(_status, ink)
    U.font_color(_percent, ink)
    if _button:
        U.glyph_icon(_button, _button.get_meta(&"button_symbol"), muted)
        for state in ["hover", "pressed", "hover_pressed"]:
            _button.add_theme_stylebox_override(state, U.plate(U.alpha(ink, .14 if state == "hover" else .22), U.R_FRAME))
    var track: Variant = _paint("track", &"slider_track" if themed else U.alpha(&"hud_widgets.ink", .24))
    _meter.add_theme_stylebox_override("background", U.plate(track, U.R_TRACK))
    _indicator()
    _adapt()
