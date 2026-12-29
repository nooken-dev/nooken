extends Control
## A plugin's status payload can populate a card in the normal HUD strip.
const U := preload("res://ui/paint.gd")
const LocalPanel := preload("res://plugins/host/local_panel.gd")

var _card: Button
var _widgets
var _title: Label
var _status: Label
var _detail: Label
var _meter: ProgressBar
var _name: String
var _key: String


func mount(widgets, key: String, title: String, badge: Texture2D, open: Callable, shortcut: Callable, shortcut_title: String, icon: String) -> void:
    _widgets = widgets
    _name = title
    _key = key
    _card = widgets.create_card(key, title, open, _height)
    _card.name = "PluginWidget_" + key.validate_node_name()
    _card.add_child(self)
    U.fill(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    var inside := U.pad(self, U.MD, U.SM)
    U.fill(inside)
    var row := U.row(inside, U.SM)
    if badge: U.texture(row, badge, U.ICON_XL)
    var body := U.stretch(U.col(row, U.XXS, BoxContainer.ALIGNMENT_CENTER))
    _title = U.trim(U.txt(body, title, U.CAPTION, U.INK, U.HEAVY))
    _status = U.trim(U.txt(body, "", U.BODY, U.INK, U.HEAVY))
    _status.name = "PluginWidgetStatus"
    _detail = U.trim(U.txt(body, "", U.CAPTION, U.SOFT))
    _meter = U.progress_bar(body, U.SNUG)
    _meter.name = "PluginWidgetProgress"
    if shortcut.is_valid():
        var button := U.round_btn(row, icon, shortcut_title, shortcut, U.DENSE)
        button.name = "PluginWidgetShortcut"
        button.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
        widgets._accept_drops(button)
    widgets.presentation_changed.connect(_style)
    _style()
    update(null)
    widgets.show_card(key, true)


func update(body: Variant) -> void:
    var payload := {}
    if body is String:
        var parsed := LocalPanel._decode(body.to_utf8_buffer())
        payload = LocalPanel.dictionary(parsed.get("widget"))
    var status := LocalPanel.words(payload.get("title"), 100)
    var detail := LocalPanel.words(payload.get("detail"), 100)
    _status.text = status if status else L10n.text("Waiting for the local service")
    _detail.text = detail
    _detail.visible = not detail.is_empty()
    var fraction := LocalPanel.number(payload.get("progress"))
    _meter.visible = fraction >= 0.
    if _meter.visible:
        var percent := clampf(fraction, 0., 1.) * 100.
        _meter.accessibility_name = L10n.text("Progress") + " %d%%" % roundi(percent)
        U.progress_to(_meter, percent)
    _card.tooltip_text = "\n".join([_name, _status.text, detail]).strip_edges()
    _card.accessibility_name = _card.tooltip_text.replace("\n", ". ")


func unmount() -> void:
    _widgets.show_card(_key, false)
    _card.queue_free()


func _height(_width: int, compact: bool) -> int:
    return roundi(U.px(U.TILE_SM if compact else U.TILE_MD))


func _style() -> void:
    var ink: StringName = U.INK if _widgets.game_style else &"hud_widgets.ink"
    for label: Label in [_title, _status, _detail]: U.font_color(label, ink)
