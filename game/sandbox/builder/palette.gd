extends Control
## Builder takes the dock's place. Only the tray intercepts world input.
const U := preload("res://ui/paint.gd")
const Art := preload("res://ui/art.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Library := preload("res://sandbox/builder/library.gd")

signal inset_changed

var _controller
var _tray: PanelContainer
var _title: Label
var _hint: Label
var _select: Button
var _rotate: Button
var _remove: Button
var _done: Button
var _picks: Dictionary[String, Button] = {}
var _inset := 0.
var _suppressed := false


func setup(scene, controller) -> void:
    _controller = controller
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    hide()
    _tray = Enamel.sheet(self, U.GAP, U.SM)
    _tray.name = "BuilderTray"
    _tray.mouse_filter = MOUSE_FILTER_STOP
    var stack := U.col(_tray, U.SM)
    var header := U.row(stack, U.SNUG)
    U.glyph(header, "build", U.ICON_MD, &"sandbox.windows")
    _title = Enamel.label(U.txt(header, "", U.SMALL, &"sandbox.readout"), true)
    _hint = U.trim(Enamel.label(U.txt(header, "", U.CAPTION, &"sandbox.muted", U.TEXT,
        HORIZONTAL_ALIGNMENT_CENTER)))
    _select = Enamel.button(U.round_btn(header, "pointer", "", controller.cancel_operation, U.MINI))
    _select.name = "BuilderSelect"
    _choice(_select)
    # Clicking Select while idle keeps the pointer tool active.
    _select.pressed.connect(_select.set_pressed_no_signal.bind(true))
    _rotate = Enamel.button(U.round_btn(header, "rotate", "", controller.rotate, U.MINI))
    _rotate.name = "BuilderRotate"
    _remove = Enamel.button(U.round_btn(header, "trash", "", controller.remove_selected, U.MINI))
    _remove.name = "BuilderRemove"
    _done = Enamel.button(U.primary(header, L10n.text("Done"), scene.set_builder_active.bind(false), "check"), true)
    _done.name = "BuilderDone"

    var pieces := U.row(stack, U.SM)
    for id: String in Library.ENTRIES:
        var entry: Dictionary = Library.ENTRIES[id]
        var tile := Enamel.button(U.secondary(pieces, L10n.text(entry.title), controller.pick.bind(id)))
        tile.name = "BuilderPick_" + id
        _choice(tile)
        U.stretch(tile)
        U.bind_icon(tile, Art.icon.bind(entry.icon))
        for state: StringName in U.BUTTON_STATES:
            U.font_color(tile, Color.WHITE, StringName("icon_" + state + "_color"))
        tile.expand_icon = true
        tile.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
        tile.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
        _picks[id] = tile
    resized.connect(_layout)
    _tray.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
    U.watch_palette(self, _layout)
    controller.changed.connect(_refresh)
    _translate()


func _choice(button: Button) -> void:
    button.toggle_mode = true
    var selected := Enamel.Box.new(Enamel.Face.GOLD, U.SM if button.text else 0)
    for state in ["pressed", "hover_pressed"]:
        button.add_theme_stylebox_override(state, selected)
        U.font_color(button, &"sandbox.ink", StringName("font_" + state + "_color"))
        U.font_color(button, &"sandbox.ink", StringName("icon_" + state + "_color"))


func _notification(what: int) -> void:
    if what == NOTIFICATION_TRANSLATION_CHANGED and _done: _translate()


func _translate() -> void:
    _title.text = L10n.text("Builder")
    _tray.accessibility_name = _title.text
    _select.accessibility_name = L10n.text("Select")
    _rotate.accessibility_name = L10n.text("Rotate")
    _rotate.tooltip_text = _rotate.accessibility_name + "  ·  R"
    _rotate.accessibility_description = _rotate.tooltip_text
    _remove.accessibility_name = L10n.text("Remove")
    _remove.tooltip_text = _remove.accessibility_name + "  ·  Del" # l10n: verbatim
    _remove.accessibility_description = _remove.tooltip_text
    _done.text = L10n.text("Done")
    for id: String in _picks:
        var tile := _picks[id]
        tile.text = L10n.text(Library.ENTRIES[id].title)
        tile.accessibility_name = tile.text
        tile.tooltip_text = tile.text
    _refresh()


func set_suppressed(value: bool) -> void:
    if value == _suppressed: return
    _suppressed = value
    _refresh()


func _refresh() -> void:
    var shown: bool = _controller.active and not _suppressed
    if visible != shown:
        visible = shown
        _layout()
        if visible: U.pop(self)
    var id: String = _controller.selected_id
    var placing: bool = _controller.placing
    _select.set_pressed_no_signal(not placing)
    _select.tooltip_text = _select.accessibility_name
    if id:
        _select.tooltip_text = (L10n.text("Cancel") if placing else L10n.text("Clear selection")) + "  ·  Esc" # l10n: verbatim
    _select.accessibility_description = _select.tooltip_text if id else ""
    for key: String in _picks:
        _picks[key].set_pressed_no_signal(placing and key == id)
    _rotate.disabled = id.is_empty()
    _remove.disabled = id.is_empty() or placing or _controller.dragging
    for button: Button in [_rotate, _remove]:
        button.focus_mode = FOCUS_NONE if button.disabled else FOCUS_ALL
        button.mouse_default_cursor_shape = CURSOR_ARROW if button.disabled else CURSOR_POINTING_HAND
    if placing:
        _hint.text = L10n.text("Click to place   ·   R to rotate   ·   Shift for fine placement")
    elif _controller.dragging:
        _hint.text = _picks[id].text + L10n.text("    ·    Esc to cancel")
    elif id:
        _hint.text = "   ·   ".join([_picks[id].text, L10n.text("Rotate") + "  R", L10n.text("Remove") + "  Del"])
    else:
        _hint.text = L10n.text("Click to place. In Select, drag a piece to move it.")


func _layout() -> void:
    var compact := Enamel.compact(size)
    var edge := U.px(U.GAP if compact else U.LG)
    for tile: Button in _picks.values():
        U.min_height(tile, U.ROW_MD if compact else U.ROW_LG)
        U.icon_width(tile, U.ICON_HERO if compact else U.BADGE)
    var width := _picks.size() * U.px(U.TILE_LG) + (_picks.size() - 1) * U.px(U.SM) + U.px(U.GAP) * 2
    var target := Vector2(minf(width, size.x - edge * 2), 0.)
    U.anchor(_tray, PRESET_CENTER_BOTTOM, target, Vector2.UP * edge)
    var inset := _tray.size.y + edge + U.px(U.SNUG) if visible else 0.
    if inset != _inset:
        _inset = inset
        inset_changed.emit()


func bottom_inset() -> float:
    return _inset


func has_point_at(point: Vector2) -> bool:
    return is_visible_in_tree() and _tray.get_global_rect().has_point(point)


func cycle_focus(backward: bool) -> void:
    var buttons := _picks.values()
    for action: Button in [_select, _rotate, _remove, _done]:
        if not action.disabled: buttons.append(action)
    var current := buttons.find(get_viewport().gui_get_focus_owner())
    if current < 0: current = 0 if backward else -1
    buttons[posmod(current + (-1 if backward else 1), buttons.size())].grab_focus()
