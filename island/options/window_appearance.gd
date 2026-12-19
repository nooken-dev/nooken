extends RefCounted

const U := preload("res://ui/paint.gd")
const Appearance := preload("res://desktop/window_appearance.gd")
const QUALITY_BANK := "WindowShadowQuality"
const SWITCHES := {
    "show_title_bar": "Title bar",
    "show_border": "Border",
    "show_shadow": "Shadow",
}

var _options
var _values: Dictionary
var _switches: Dictionary[String, Button] = {}
var _sliders: Dictionary[String, HSlider] = {}
var _readings: Dictionary[String, Label] = {}
var _color: ColorPickerButton

func setup(options) -> void:
    _options = options
    U.watch_palette(_options, reload)

func draw(_args: Dictionary) -> void:
    _switches.clear()
    _sliders.clear()
    _readings.clear()
    _values = Appearance.preferences(_options.db.settings.get(Appearance.PROFILE))
    var box: VBoxContainer = _options._page("Window appearance", "Changes apply to app windows.", "settings", 792, 490)
    var columns := U.row(box,12)
    var frame := U.col(U.stretch(U.sheet(columns,U.WHITE,21,16,12)),7)
    var shadow := U.col(U.stretch(U.sheet(columns,U.WHITE,21,16,12)),7)
    _switch(frame,"show_title_bar")
    _switch(frame,"show_border")
    _slider(frame,"border_width_px","Border thickness")
    var color_row := U.row(frame,8)
    U.stretch(U.txt(color_row,"Border color",18,U.INK,840))
    _color = ColorPickerButton.new()
    _color.name = "WindowBorderColor"
    _color.accessibility_name = "Border color"
    _color.edit_alpha = false
    _color.custom_minimum_size = Vector2(88,36)
    _color.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    color_row.add_child(_color)
    _color.color_changed.connect(_change_color)
    _slider(frame,"corner_radius_px","Corner radius")
    _switch(shadow,"show_shadow")
    U.txt(shadow,"Shadow quality",18,U.INK,840)
    _options._choices(shadow,QUALITY_BANK,["Low","Medium","High"],
        Appearance.SHADOW_QUALITIES.find(_values.shadow_quality),_choose_quality)
    _slider(shadow,"shadow_size_px","Shadow size")
    _slider(shadow,"shadow_opacity","Shadow opacity")
    var footer := U.row(box)
    U.gap(footer)
    U.button(footer,"Done",_options.app.back,U.PINE,U.WHITE,"check",43,21,16,17).name = "DoneWindowAppearance"
    _refresh()

func reload() -> void:
    if _options.app.mode != "window_appearance" or not is_instance_valid(_color): return
    _values = Appearance.preferences(_options.db.settings.get(Appearance.PROFILE))
    _refresh()

func _switch(parent: Control, key: String) -> void:
    var row := U.row(parent,8)
    U.stretch(U.txt(row,SWITCHES[key],18,U.INK,840))
    var button := U.button(row,"",_toggle.bind(key),U.FOG,U.PINE,"",36,12,16,16)
    button.name = key
    button.custom_minimum_size.x = 84.
    _switches[key] = button

func _slider(parent: Control, key: String, title: String) -> void:
    var group := U.col(parent,0)
    var row := U.row(group,8)
    U.stretch(U.txt(row,title,18,U.INK,840))
    _readings[key] = U.txt(row,"",16,U.PINE,870)
    var multiplier := 100. if key == "shadow_opacity" else 1.
    var bar: HSlider = _options._slider(group,key,Appearance.LIMITS[key] * multiplier,1.,_values[key] * multiplier)
    bar.accessibility_name = title
    bar.value_changed.connect(_change_number.bind(key,multiplier))
    _sliders[key] = bar

func _refresh() -> void:
    for key in _switches:
        var button := _switches[key]
        var on: bool = _values[key]
        button.text = "On" if on else "Off"
        button.accessibility_name = SWITCHES[key] + " · " + button.text
        button.disabled = _locked(key)
        button.add_theme_stylebox_override("normal",U.plate(U.MINT if on else U.FOG,16,12,0))
    for key in _sliders:
        var bar := _sliders[key]
        var percentage := key == "shadow_opacity"
        var value: float = _values[key] * (100. if percentage else 1.)
        bar.set_value_no_signal(value)
        bar.editable = not _locked(key) and (key != "border_width_px" or _values.show_border) and (not key.begins_with("shadow_") or _values.show_shadow)
        _readings[key].text = "%d%%" % roundi(value) if percentage else "%d px" % roundi(value)
    _color.disabled = _locked("border_color") or not _values.show_border
    _color.color = Color.html(_values.border_color)
    var active := Appearance.SHADOW_QUALITIES.find(_values.shadow_quality)
    _options._paint_choices(QUALITY_BANK,active)
    var buttons: Array = _options._banks[QUALITY_BANK]
    for button: Button in buttons:
        button.disabled = _locked("shadow_quality") or not _values.show_shadow

func _locked(key: String) -> bool:
    return Appearance.managed(key)

func _toggle(key: String) -> void:
    _save(key,not _values[key])

func _change_number(value: float, key: String, multiplier: float) -> void:
    _save(key,value / multiplier)

func _change_color(value: Color) -> void:
    _save("border_color","#" + value.to_html(false))

func _choose_quality(index: int) -> void:
    _save("shadow_quality",Appearance.SHADOW_QUALITIES[index])

func _save(key: String, value: Variant) -> void:
    if _locked(key): return
    var saved: Variant = _options.db.settings.get(Appearance.PROFILE)
    var values: Dictionary = saved.duplicate() if saved is Dictionary else {}
    values[key] = value
    _options.db.settings[Appearance.PROFILE] = values
    _options._save_delay = .24
    _options.app.monitors.workspace.refresh_window_appearance()
    reload()
