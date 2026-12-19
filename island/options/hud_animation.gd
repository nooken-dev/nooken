extends RefCounted

const U := preload("res://ui/paint.gd")
const Motion := preload("res://ui/hud_motion.gd")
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
var _motion: Motion
var _demo: Tween


func setup(options) -> void:
    _options = options


func draw(_args: Dictionary) -> void:
    leave()
    _sliders.clear()
    _readings.clear()
    _values = Motion.preferences(_options.db.settings.get("hud_animation"))
    var box: VBoxContainer = _options._page("HUD animation", "Island HUD, app dock and game windows", "grid", 780, 485)
    var styles := U.col(U.sheet(box, U.WHITE, U.R_CARD, U.MD, U.GAP), U.SNUG)
    U.txt(styles, "Style", U.BODY, U.INK, U.HEAVY)
    _options._choices(styles, STYLE_BANK, Motion.STYLES.values(), Motion.STYLES.keys().find(_values.style), _choose)
    var times := U.row(U.sheet(box, U.WHITE, U.R_CARD, U.MD, U.GAP), U.XL)
    for key: String in TIMINGS:
        var group := U.stretch(U.col(times, U.XXS))
        var heading := U.row(group, U.SNUG)
        U.stretch(U.txt(heading, TIMINGS[key], U.SMALL))
        _readings[key] = U.txt(heading, "", U.SMALL, U.PINE, U.HEAVY)
        var bar: HSlider = _options._slider(group, "HudMotion_" + key, Vector2(Motion.LIMITS[key]), Motion.STEP_MS, _values[key])
        bar.accessibility_name = TIMINGS[key]
        bar.tooltip_text = TIMING_HINTS[key]
        bar.value_changed.connect(_change_time.bind(key))
        _sliders[key] = bar
    _build_sample(box)
    var footer := U.row(box, U.SM)
    U.button(footer, "Restore defaults", _restore, U.FOG, U.PINE, "undo", U.TOOL).name = "HudMotionDefaults"
    U.gap(footer)
    U.button(footer, "Preview", _preview, U.MINT, U.PINE, "play", U.TOOL).name = "HudMotionPreview"
    var back: Callable = _options.app.back if _options.app.trail else _options.app.close_all
    U.button(footer, "Done", back, U.PINE, U.WHITE, "check", U.TOOL).name = "HudMotionDone"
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
    var frame := U.panel(parent, U.DARK, U.R_CARD)
    frame.custom_minimum_size.y = 147
    frame.clip_contents = true
    _sample = U.layer(frame)
    var top := U.layer(_sample)
    var bottom := U.layer(_sample)
    _motion = Motion.new(_sample, top, bottom)
    var left := U.row(top, U.SM)
    U.anchor(left, Control.PRESET_TOP_LEFT, Vector2(100, 42), Vector2(15, 12))
    _sample_icons(left, ["phone", "work"])
    var right := U.row(top, U.SM, BoxContainer.ALIGNMENT_END)
    U.anchor(right, Control.PRESET_TOP_RIGHT, Vector2(155, 42), Vector2(-15, 12))
    _sample_icons(right, ["visor" if _options.app.monitors.spatial_available() else "help", "bag", "build"])
    var pockets := U.row(bottom, U.SM, BoxContainer.ALIGNMENT_CENTER)
    U.anchor(pockets, Control.PRESET_CENTER_BOTTOM, Vector2(265, 42), Vector2(0, -12))
    _sample_icons(pockets, ["radio", "album", "camera", "watch", "settings"])


func _sample_icons(row: HBoxContainer, badges: Array) -> void:
    for id: String in badges:
        var slot := _motion.slot(row)
        var tile := U.sheet(slot, U.PAPER, U.R_SMALL, U.SNUG, U.SNUG)
        tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
        U.texture(tile, _options.ui.badge(id), U.ICON_LG)


func _refresh() -> void:
    var active := Motion.STYLES.keys().find(_values.style)
    _options._paint_choices(STYLE_BANK, active)
    var buttons: Array = _options._banks[STYLE_BANK]
    buttons[1].tooltip_text = "Stagger icons from the middle of the screen outward."
    buttons[2].tooltip_text = "Stagger icons from the edges toward the middle."
    for index in buttons.size():
        buttons[index].disabled = Motion.Config.prefers_file(Motion.SECTION,"style")
        buttons[index].accessibility_name = buttons[index].text + (", selected" if index == active else "")
    for key: String in _sliders:
        var slider := _sliders[key]
        slider.set_value_no_signal(_values[key])
        slider.editable = not Motion.Config.prefers_file(Motion.SECTION,key) and _values.style != "instant" and (key != "stagger_ms" or Motion.staggered(_values.style))
        slider.get_parent().modulate.a = 1. if slider.editable else .55
        _readings[key].text = "%d ms" % _values[key]


func _choose(index: int) -> void:
    _values.style = Motion.STYLES.keys()[index]
    _refresh()
    _save()


func _change_time(value: float, key: String) -> void:
    _values[key] = roundi(value)
    _readings[key].text = "%d ms" % _values[key]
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
