extends RefCounted

const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
const Layout := preload("res://ui/menu_layout.gd")
const Book := preload("res://ui/menu_book.gd")
const STYLE_BANK := "HudMotionStyle"
const TIMINGS := {"exit_ms": "Exit time", "return_ms": "Return time", "stagger_ms": "Stagger spread"}
const TIMING_HINTS := {
    "exit_ms": "How long each icon takes to leave.", "return_ms": "How long the HUD and dock take to return or a game window takes to open.",
    "stagger_ms": "Delay between the first and last icons.",
}

var _options
var _values: Dictionary
var _sliders: Dictionary[String, HSlider] = {}
var _readings: Dictionary[String, Label] = {}
var _sample: Control
var _notice: Label
var _motion: Motion
var _demo: Tween


func setup(options) -> void:
    _options = options


func draw(_args: Dictionary) -> void:
    leave()
    _sliders.clear()
    _readings.clear()
    _values = Motion.preferences(_options.db.settings.get("hud_animation"))
    var book: Book = _options._book(L10n.text("HUD animation"), "", "grid")
    var box: VBoxContainer = book.scroll_page()
    U.separation(box, U.SM)
    _build_sample(box)
    var styles := U.col(box, U.SM)
    U.txt(styles, L10n.text("Transition"), U.LEAD, U.INK, U.HEAVY)
    _options._choices(styles, STYLE_BANK, Motion.STYLES.values(), Motion.STYLES.keys().find(_values.style), _choose)
    var times := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.LG, U.MD), U.SM)
    for key: String in TIMINGS:
        var group := U.stretch(U.col(times, U.XXS))
        var heading := U.row(group, U.SNUG)
        U.stretch(U.txt(heading, TIMINGS[key], U.BODY, U.INK, U.HEAVY))
        _readings[key] = U.txt(heading, "", U.BODY, U.PINE, U.HEAVY)
        var bar: HSlider = _options._slider(group, "HudMotion_" + key, Vector2(Motion.LIMITS[key]), Motion.STEP_MS, _values[key])
        bar.accessibility_name = TIMINGS[key]
        bar.tooltip_text = TIMING_HINTS[key]
        bar.value_changed.connect(_change_time.bind(key))
        _sliders[key] = bar
    _notice = U.wrap(U.txt(times, "", U.SMALL, U.SOFT))
    var footer := Layout.flow(book.footer())
    U.stretch(footer)
    U.button(footer, L10n.text("Preview"), _preview, U.ACTIVE, U.ACTIVE_INK, "play").name = "HudMotionPreview"
    U.button(footer, L10n.text("Restore defaults"), _restore, U.FACE, U.INK, "undo").name = "HudMotionDefaults"
    var shortcuts := U.button(footer, L10n.text("Shortcuts"), _options.app.open.bind("hud_shortcuts"), U.FACE, U.INK, "grid")
    shortcuts.name = "HudMotionShortcuts"
    shortcuts.accessibility_name = L10n.text("Edit HUD shortcuts")
    shortcuts.tooltip_text = L10n.text("Choose and arrange the controls shown on the HUD.")
    var back: Callable = _options.app.back if _options.app.trail else _options.app.close_all
    U.button(footer, L10n.text("Done"), back, U.FACE, U.INK, "check").name = "HudMotionDone"
    _refresh()


func leave() -> void:
    if _demo: _demo.kill()
    _demo = null
    _motion = null
    _sample = null


func reload() -> void:
    if not is_instance_valid(_sample): return
    _values = Motion.preferences(_options.db.settings.get("hud_animation"))
    _refresh()


func _build_sample(parent: Control) -> void:
    var frame := U.panel(parent, U.FRAME_RIM, U.R_CARD)
    U.min_height(frame, U.TILE_LG)
    frame.clip_contents = true
    _sample = U.layer(frame)
    var top := U.layer(_sample)
    var bottom := U.layer(_sample)
    _motion = Motion.new(_sample, top, bottom)
    var left := U.row(top, U.SM)
    _sample_icons(left, ["phone", "work"])
    var right := U.row(top, U.SM, BoxContainer.ALIGNMENT_END)
    _sample_icons(right, _pinned_icons("top", 3))
    var pockets := U.row(bottom, U.SM, BoxContainer.ALIGNMENT_CENTER)
    _sample_icons(pockets, _pinned_icons("bottom", 5))
    var place := func():
        var inset := Vector2(U.px(U.LG), U.px(U.MD))
        U.anchor(left, Control.PRESET_TOP_LEFT, Vector2.ZERO, inset)
        U.anchor(right, Control.PRESET_TOP_RIGHT, Vector2.ZERO, Vector2(-inset.x, inset.y))
        U.anchor(pockets, Control.PRESET_CENTER_BOTTOM, Vector2.ZERO, Vector2(0, -inset.y))
    U.watch_palette(frame, place)
    place.call()


func _pinned_icons(corner: String, capacity: int) -> Array:
    var shortcuts = _options.ui.shortcuts
    var icons := []
    for key: String in shortcuts.pins.get(corner, []):
        if shortcuts.actions.has(key): icons.append(shortcuts.actions[key][1])
        if icons.size() >= capacity: break
    return icons


func _sample_icons(row: HBoxContainer, badges: Array) -> void:
    for id: String in badges:
        var slot := _motion.slot(row)
        var tile := U.sheet(slot, U.WHITE, U.R_CONTROL, U.SNUG, U.SNUG)
        tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
        U.texture(tile, _options.ui.badge(id), U.ICON_LG)


func _refresh() -> void:
    var active := Motion.STYLES.keys().find(_values.style)
    _options._paint_choices(STYLE_BANK, active)
    var buttons: Array = _options._banks[STYLE_BANK]
    buttons[1].tooltip_text = L10n.text("Stagger icons from the middle of the screen outward.")
    buttons[2].tooltip_text = L10n.text("Stagger icons from the edges toward the middle.")
    var managed := Motion.Config.prefers_file(Motion.SECTION, "style")
    for index in buttons.size():
        buttons[index].disabled = Motion.Config.prefers_file(Motion.SECTION,"style")
        buttons[index].accessibility_name = buttons[index].text + (L10n.text(", selected") if index == active else "")
    for key: String in _sliders:
        var slider := _sliders[key]
        slider.set_value_no_signal(_values[key])
        slider.editable = not Motion.Config.prefers_file(Motion.SECTION,key) and _values.style != "instant" and (key != "stagger_ms" or Motion.staggered(_values.style))
        managed = managed or Motion.Config.prefers_file(Motion.SECTION, key)
        slider.get_parent().modulate.a = 1. if slider.editable else .55
        _readings[key].text = L10n.text("%d ms") % _values[key]
    _notice.text = ""
    if _values.style == "instant": _notice.text = L10n.text("Instant transitions skip the timing controls.")
    elif not Motion.staggered(_values.style): _notice.text = L10n.text("Choose Center first or Edges first to adjust the stagger.")
    if managed: _notice.text += L10n.text(" Some settings are managed by your configuration file.")
    _notice.visible = not _notice.text.is_empty()


func _choose(index: int) -> void:
    _values.style = Motion.STYLES.keys()[index]
    _refresh()
    _save()


func _change_time(value: float, key: String) -> void:
    _values[key] = roundi(value)
    _readings[key].text = L10n.text("%d ms") % _values[key]
    _save()


func _restore() -> void:
    _values = Motion.defaults()
    _refresh()
    _save()


func _save() -> void:
    var saved: Variant = _options.db.settings.get("hud_animation")
    var values: Dictionary = saved.duplicate() if saved is Dictionary else {}
    for key in _values:
        if not Motion.Config.prefers_file(Motion.SECTION,key): values[key] = _values[key]
    _options.db.settings.hud_animation = values
    _options._save_delay = .24


func _preview() -> void:
    if _demo: _demo.kill()
    var scroll := _sample.get_parent().get_parent()
    while scroll and not scroll is ScrollContainer: scroll = scroll.get_parent()
    if scroll: scroll.ensure_control_visible(_sample)
    _motion.settle(0.)
    var values := _values.duplicate()
    _motion.begin(values, false)
    _demo = _sample.create_tween().set_ignore_time_scale(true)
    if values.style == "instant":
        _demo.tween_callback(_motion.pose.bind(1.))
    else:
        _demo.tween_method(_motion.pose, 0., 1., Motion.seconds(values, false))
    _demo.tween_interval(.28)
    if values.style == "instant":
        _demo.tween_callback(_motion.pose.bind(0.))
    else:
        _demo.tween_callback(_motion.begin.bind(values, true))
        _demo.tween_method(_motion.pose, 1., 0., Motion.seconds(values, true))
    _demo.tween_callback(_motion.settle.bind(0.))
