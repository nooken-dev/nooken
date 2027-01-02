extends RefCounted
## A persistent desktop tool. Live changes from shortcuts, workspace switches and
## game.toml update controls in place so the scroll position and focus survive.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Controls := preload("res://sandbox/device_level.gd")
const LayoutPicker := preload("res://desktop/layout_picker.gd")
const Config := preload("res://config/game_config.gd")
const Stock := preload("res://ui/settings/stock_settings.gd")
const StockData := preload("res://ui/settings/stock_data.gd")
const StockColor := preload("res://ui/settings/stock_color.gd")
const Navigation := preload("res://sandbox/navigation.gd")

var _scene
var _page: ScrollContainer
var _title: LineEdit
var _ground_style: OptionButton
var _effects: Button
var _adjustments: VBoxContainer
var _sliders: Dictionary[String, HSlider] = {}
var _percentages: Dictionary[String, Label] = {}
var _fullscreen: Button
var _motion: Button
var _dock_section: VBoxContainer
var _dock_pickers: Dictionary[String, OptionButton] = {}
var _dock_duration: HSlider
var _dock_duration_value: Label
var _dock_dragging := false
var _dock_hint: Label
var _dock_settings: Button
var _window_layout: OptionButton
var _rows: Array[GridContainer] = []

var _windows: VBoxContainer
var _stock: StockData
var _fields: Dictionary[String, Control] = {}
var _outputs: Dictionary[String, Label] = {}
var _window_save: Timer
var _dragging := false
var _border_value: LineEdit
var _border_swatch: StockColor.Swatch
var _border_error: Label


func setup(scene) -> void:
    _scene = scene
    _page = Enamel.scroll(null)
    _page.name = "SandboxSettings"
    _page.follow_focus = true
    var body := U.col(U.stretch(U.pad(_page, U.MD, U.SM)), U.SM)
    var world := _section(body, L10n.text("World"))
    var label := L10n.text("World title")
    _title = U.input(_row(world, label), L10n.text("Nooken · White sandbox"), scene.world_title, U.MINI)
    _title.name = "WorldTitle"
    _title.accessibility_name = label
    _title.max_length = 60
    Enamel.search(_title)
    _title.text_submitted.connect(func(_value: String): _title.release_focus())
    _title.focus_exited.connect(_save_title)
    _ground(world)
    var jump := Enamel.menu_row(U.secondary(body, L10n.text("App windows"), _focus_windows, "window_restore"))
    jump.name = "AppWindows"
    var dock_jump := Enamel.menu_row(U.secondary(body, L10n.text("Dock"), _focus_dock_section, "grid"))
    dock_jump.name = "JumpToDock"

    var camera := _section(body, L10n.text("Camera"))
    var projection := _picker(camera, L10n.text("Camera projection"), "CameraProjection")
    projection.allow_reselect = true
    projection.add_item(L10n.text("Isometric"), Navigation.Mode.ISOMETRIC)
    projection.add_item(L10n.text("Perspective"), Navigation.Mode.PERSPECTIVE)
    projection.select(scene.navigation.mode)
    projection.item_selected.connect(func(index: int):
        if index == Navigation.Mode.ISOMETRIC: scene.navigation.isometric_preset()
        scene.set_camera_projection(index == Navigation.Mode.PERSPECTIVE))
    scene.navigation.mode_changed.connect(projection.select)
    _effects = _toggle(camera, "CameraEffects", L10n.text("Camera effects"), scene.toggle_effects)
    _adjustments = U.col(camera, U.XS)
    _camera_slider("blur", L10n.text("Tilt-shift"))
    _camera_slider("focus", L10n.text("Focus width"))
    _camera_slider("fog", L10n.text("Haze density"))

    var desktop := _section(body, L10n.text("Desktop"))
    _fullscreen = _toggle(desktop, "Fullscreen", L10n.text("Full screen"), scene.tray.toggle_fullscreen)
    _motion = _toggle(desktop, "ReduceMotion", L10n.text("Reduce motion"), func():
        scene.reduced_motion = not scene.reduced_motion)
    _layout(desktop)
    var background := _picker(desktop, L10n.text("Background click"), "BackgroundClick")
    background.add_item(L10n.text("Keep windows open"))
    background.add_item(L10n.text("Minimize active window"))
    background.select(int(scene.minimize_on_background))
    background.item_selected.connect(func(index: int): scene.set_minimize_on_background(index == 1))
    var shortcuts := Enamel.menu_row(U.secondary(desktop, L10n.text("Keyboard shortcuts"),
        scene.action.bind("shortcuts"), "keyboard"))
    shortcuts.name = "SettingsShortcuts"
    _dock_controls(body)
    _windows = U.col(body, U.SM)
    _window_save = Timer.new()
    _window_save.one_shot = true
    _window_save.timeout.connect(_save_windows)
    _page.add_child(_window_save)
    Config.watch(_page, ["desktop.windows", "desktop.layout", "ui.colors"], _reload_windows)
    _page.visibility_changed.connect(_visibility_changed)
    _page.resized.connect(_fit)
    U.watch_palette(_page, _fit)
    scene.desktop.changed.connect(_sync_layout)
    refresh()
    scene.desktop.add_tool("settings", L10n.text("Settings"), _page,
        Vector2(U.px(U.PICKER) * 2, U.px(U.LIMIT) + U.px(U.PICKER) + U.px(U.MINI)))


func _visibility_changed() -> void:
    if _page.is_visible_in_tree():
        refresh()
        _refresh_windows()
    elif _stock:
        _save_windows()


func _save_title() -> void:
    if _title.text == _scene.world_title: return
    _scene.set_world_title(_title.text)
    _title.text = _scene.world_title


func focus_dock() -> void:
    _dock_settings.grab_focus()


func _section(body: VBoxContainer, title: String) -> VBoxContainer:
    var section := U.col(body, U.XXS)
    Enamel.label(U.wrap(U.txt(section, title, U.LEAD, &"sandbox.windows", U.HEAVY)), true)
    return section


func _row(body: Control, title: String) -> GridContainer:
    var row := U.grid(body, 2, U.SM)
    _rows.append(row)
    Enamel.label(U.wrap(U.txt(row, title, U.BODY, &"sandbox.readout")))
    return row


func _fit() -> void:
    var compact := _page.size.x < U.px(U.LIMIT)
    for row in _rows:
        row.columns = 1 if compact else 2


func _toggle(body: Control, id: String, title: String, callback: Callable) -> Button:
    var row := U.row(body, U.SM)
    Enamel.label(U.wrap(U.txt(row, title, U.BODY, &"sandbox.readout")))
    var button := U.toggle(row, title, false, callback)
    button.name = id
    button.pressed.connect(refresh)
    return button


func sync_fullscreen() -> void:
    Enamel.toggle(_fullscreen, _scene.tray.is_fullscreen())


func refresh() -> void:
    sync_fullscreen()
    Enamel.toggle(_motion, _scene.reduced_motion)
    Enamel.toggle(_effects, _scene.camera_effects)
    _adjustments.visible = _scene.camera_effects
    _sync_dock()
    _ground_style.select(_scene.GROUND_STYLES.find(_scene.ground_style))
    _ground_style.disabled = _scene.ground_preference_managed()
    _ground_style.tooltip_text = L10n.text("Managed by game.toml") if _ground_style.disabled else ""
    for key: String in _sliders:
        var bar := _sliders[key]
        var amount: float = _scene.get("camera_" + key)
        bar.set_value_no_signal(roundi(amount * 100.))
        _percentages[key].text = "%d%%" % bar.value
        bar.editable = not _scene.camera_adjustment_managed(key)
        bar.tooltip_text = "" if bar.editable else L10n.text("Managed by game.toml")


func _camera_slider(key: String, title: String) -> void:
    var row := U.row(_row(_adjustments, title), U.SM)
    U.stretch(row)
    var bar := _slider(row, "Camera" + key.capitalize(), title)
    bar.max_value = 100.
    _sliders[key] = bar
    var label := _readout(row)
    _percentages[key] = label
    bar.value_changed.connect(func(value: float):
        label.text = "%d%%" % value
        _scene.set_camera_adjustment(key, value / 100.))


func _slider(row: Control, id: String, title: String) -> HSlider:
    var bar := HSlider.new()
    row.add_child(bar)
    bar.name = id
    bar.accessibility_name = title
    bar.step = 1.
    bar.scrollable = false
    bar.focus_mode = Control.FOCUS_ALL
    bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    U.stretch(bar)
    U.slider_focus(bar)
    bar.add_theme_stylebox_override("focus", Enamel.Box.new(Enamel.Face.FOCUS))
    Controls.style_level(bar)
    return bar


func _readout(row: Control) -> Label:
    var label := Enamel.label(U.txt(row, "", U.LEAD, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT))
    U.min_width(label, U.TOOL)
    return label


func _picker(body: VBoxContainer, title: String, id: String) -> OptionButton:
    return _dropdown(_row(body, title), title, id)


func _dropdown(row: Control, title: String, id: String) -> OptionButton:
    var picker := U.dropdown(row, title)
    Enamel.button(picker)
    U.min_width(picker, U.NORMAL)
    U.stretch(picker)
    picker.name = id
    # A native popup temporarily takes focus from the game window.
    picker.get_popup().popup_hide.connect(_restore_picker.bind(picker), CONNECT_DEFERRED)
    return picker


func _restore_picker(picker: OptionButton) -> void:
    if not picker.is_visible_in_tree() or _scene.panel or _scene.desktop.active != "settings": return
    if not _scene.desktop.focused(): _scene.desktop.focus("settings")
    picker.grab_focus()


func _ground(body: VBoxContainer) -> void:
    var picker := _picker(body, L10n.text("Ground"), "GroundStyle")
    picker.add_item(L10n.text("Panel tiles"))
    picker.add_item(L10n.text("Studio grid"))
    picker.add_item(L10n.text("White meadow"))
    picker.add_item(L10n.text("Porcelain plaza"))
    picker.add_item(L10n.text("Dusk workshop"))
    var styles: Array = _scene.GROUND_STYLES
    _ground_style = picker
    picker.item_selected.connect(func(index: int): _scene.select_ground(styles[index]))


func _layout(body: VBoxContainer) -> void:
    _window_layout = _picker(body, L10n.text("Window layout"), "WindowLayout")
    var labels := {
        "floating": L10n.text("Windows", &"sandbox window layout"),
        "dwindle": L10n.text("Hyprland"),
        "niri": L10n.text("Niri"),
        "tiled": L10n.text("Tiled"),
    }
    var modes: Array = _scene.desktop.LAYOUT_MODES
    for mode: String in modes:
        _window_layout.add_item(labels[mode])
        _window_layout.get_popup().set_item_tooltip(_window_layout.item_count - 1, LayoutPicker.description(mode))
    _window_layout.item_selected.connect(func(index: int): _scene.desktop.set_layout_mode(modes[index]))
    _sync_layout()


func _sync_layout() -> void:
    if not is_instance_valid(_window_layout): return
    var mode: String = _scene.desktop.layout_mode
    _window_layout.select(_scene.desktop.LAYOUT_MODES.find(mode))
    _window_layout.tooltip_text = LayoutPicker.description(mode)


func _dock_controls(body: VBoxContainer) -> void:
    _dock_section = _section(body, L10n.text("Dock"))
    _dock_section.name = "DockSection"
    _dock_choice("visibility", L10n.text("Visibility"), [
        L10n.text("Auto"), L10n.text("Always show"), L10n.text("Hidden")])
    _dock_choice("placement", L10n.text("Placement"), [
        L10n.text("Reserve space"), L10n.text("Overlay windows")])
    _dock_choice("animation", L10n.text("Animation"), [
        L10n.text("Slide"), L10n.text("Stagger"), L10n.text("Fade"), L10n.text("None")])
    var title := L10n.text("Duration")
    var row := U.row(_row(_dock_section, title), U.SM)
    U.stretch(row)
    _dock_duration = _slider(row, "DockDuration", title)
    _dock_duration.min_value = _scene.DOCK_DURATION_RANGE.x
    _dock_duration.max_value = _scene.DOCK_DURATION_RANGE.y
    _dock_duration_value = _readout(row)
    _dock_duration_value.name = "DockDurationValue"
    _dock_duration.value_changed.connect(_duration_changed)
    _dock_duration.drag_started.connect(func(): _dock_dragging = true)
    _dock_duration.drag_ended.connect(func(changed: bool):
        _dock_dragging = false
        if changed: _duration_changed(_dock_duration.value))
    _dock_hint = Enamel.label(U.wrap(U.txt(_dock_section, "", U.CAPTION, &"sandbox.muted")))
    _dock_settings = Enamel.menu_row(U.secondary(_dock_section, L10n.text("Dock settings"),
        _scene.action.bind("dock_settings"), "settings"))
    _dock_settings.name = "DockSettings"


func _dock_choice(key: String, title: String, labels: Array) -> void:
    var picker := _picker(_dock_section, title, "Dock" + key.capitalize())
    var values: Array = _scene.DOCK_CHOICES[key]
    for label: String in labels: picker.add_item(label)
    picker.item_selected.connect(func(index: int): _scene.set_dock_preference(key, values[index]))
    _dock_pickers[key] = picker


func _duration_changed(value: float) -> void:
    _dock_duration_value.text = L10n.text("%d ms") % value
    if not _dock_dragging: _scene.set_dock_preference("duration_ms", roundi(value))


func _sync_dock() -> void:
    var managed := L10n.text("Managed by game.toml")
    for key: String in _dock_pickers:
        var picker := _dock_pickers[key]
        picker.select(_scene.DOCK_CHOICES[key].find(_scene.dock_preference(key)))
        picker.disabled = _scene.dock_preference_managed(key)
        picker.tooltip_text = managed if picker.disabled else ""
        picker.accessibility_description = picker.tooltip_text
    _dock_duration.editable = not _scene.dock_preference_managed("duration_ms")
    _dock_duration.tooltip_text = "" if _dock_duration.editable else managed
    _dock_duration.accessibility_description = _dock_duration.tooltip_text
    if not _dock_dragging or not _dock_duration.editable:
        _dock_duration.set_value_no_signal(_scene.dock_preference("duration_ms"))
        _dock_duration_value.text = L10n.text("%d ms") % _dock_duration.value
    var hints := PackedStringArray()
    match _scene.dock_preference("visibility"):
        "auto": hints.append(L10n.text("Auto hides the dock when a windowed Linux app has focus."))
        "hidden": hints.append(L10n.text("The dock is hidden. Slot shortcuts still work."))
    if _scene.reduced_motion: hints.append(L10n.text("Reduce motion skips dock animations."))
    if not _dock_duration.editable or _dock_pickers.values().any(func(picker: OptionButton): return picker.disabled):
        hints.append(managed)
    _dock_hint.text = "\n".join(hints)
    _dock_hint.visible = not hints.is_empty()


func _focus_dock_section() -> void:
    var target: Control = _dock_duration if _dock_duration.editable else _dock_settings
    for picker: OptionButton in _dock_pickers.values():
        if not picker.disabled:
            target = picker
            break
    _jump(_dock_section, target)


func _focus_windows() -> void:
    if _fields.is_empty():
        _scene.desktop.notice.emit(_stock.problem)
        return
    _jump(_windows, _fields.values().front())


func _jump(section: Control, target: Control) -> void:
    # follow_focus can scroll immediately, before the section moves on screen.
    var y := _page.scroll_vertical + roundi(section.global_position.y - _page.global_position.y - U.px(U.SM))
    target.grab_focus()
    _page.scroll_vertical = y


# StockData tracks the profile and manual files. Only a change to the base
# TOML needs a fresh catalog when those two layers still match.
func _reload_windows() -> void:
    if _stock and _stock.draft == _stock.applied:
        for path: String in _fields:
            if not _stock.fields.has(path): continue
            var field: Dictionary = _stock.fields[path]
            if Config.local_value(field.section, field.key) != null: continue
            if Config.preferred({}, field.section, field.key, field.initial) != field.initial:
                _stock = null
                break
    _refresh_windows()


# Load the stock catalog only when Settings first opens. Keep these widgets
# alive while the user moves between workspaces and the profile reloads.
func _refresh_windows() -> void:
    if not _page.is_visible_in_tree(): return
    if not _stock or _stock.problem or not _stock.current_profile():
        _stock = StockData.new()
        _stock.load_profile()
    if _fields.is_empty():
        if _stock.fields.is_empty(): return
        for group: String in Stock.WINDOW_GROUPS:
            var section := _section(_windows, L10n.text(group))
            for key: String in Stock.WINDOW_GROUPS[group]:
                var path := ("desktop.layout." if group == "Tiling" else "desktop.windows.") + key
                if _stock.fields.has(path): _window_field(section, _stock.fields[path])
        _fit()
    for path: String in _fields:
        _sync_field(path)


func _window_field(section: VBoxContainer, field: Dictionary) -> void:
    var path: String = field.path
    var id: String = field.key.trim_suffix("_px").to_pascal_case()
    var title := L10n.text(Stock.WINDOW_LABELS[field.key])
    match field.kind:
        "bool":
            _fields[path] = _toggle(section, id, title, _toggle_window.bind(path))
        "number":
            if field.bounds.is_empty(): return
            var row := U.row(_row(section, title), U.SM)
            U.stretch(row)
            var slider := _slider(row, id, title)
            var scale := 100. if field.key == "shadow_opacity" else 1.
            slider.min_value = field.bounds[0] * scale
            slider.max_value = field.bounds[1] * scale
            _fields[path] = slider
            var label := _readout(row)
            _outputs[path] = label
            slider.value_changed.connect(func(value: float):
                label.text = _amount(value, scale)
                _stock.staged(_stock.fields[path], value / scale)
                if not _dragging: _window_save.start(.25))
            slider.drag_started.connect(func():
                _dragging = true
                _window_save.stop())
            slider.drag_ended.connect(_save_windows.unbind(1))
        "enum":
            var picker := _picker(section, title, id)
            var choices: Array = StockData.CHOICES[path]
            for token: String in choices:
                picker.add_item(L10n.text(Stock.WINDOW_ENUM_LABELS[path][token]))
            picker.item_selected.connect(func(index: int): _set_window(path, choices[index]))
            _fields[path] = picker
        "color":
            _border_field(section, title, id)


func _amount(value: float, scale: float) -> String:
    return "%d%%" % value if scale == 100. else str(roundi(value))


func _sync_field(path: String) -> void:
    var control := _fields[path]
    var reason := _stock.problem
    if _stock.manual.has(path):
        reason = L10n.text("Overridden in %s") % Config.active().paths[-1].get_file()
    if not _stock.fields.has(path): reason = L10n.text("Editing unavailable")
    var editable := reason.is_empty()
    control.tooltip_text = reason
    if control is HSlider: control.editable = editable
    else: control.disabled = not editable
    if not _stock.fields.has(path): return
    var field: Dictionary = _stock.fields[path]
    var value: Variant = _stock.value(field)
    match field.kind:
        "bool":
            Enamel.toggle(control, value if value is bool else field.initial)
            if reason: control.tooltip_text = reason
        "number":
            var scale := 100. if field.key == "shadow_opacity" else 1.
            var number: float = value if value is float or value is int else field.initial
            control.set_value_no_signal(number * scale)
            _outputs[path].text = _amount(control.value, scale)
        "enum":
            control.select(StockData.CHOICES[path].find(value))
        "color":
            _sync_border(value if value is String else field.initial, reason)


func _toggle_window(path: String) -> void:
    _set_window(path, not _stock.value(_stock.fields[path]))


func _set_window(path: String, value: Variant) -> void:
    if not _stock or _stock.problem or _stock.manual.has(path): return
    _stock.staged(_stock.fields[path], value)
    _save_windows()
    if _stock: _sync_field(path)


# Coalesce arrow repeats and drag events into one atomic profile patch. The
# normal Config watcher applies it to open windows outside the input handler.
func _save_windows() -> void:
    _window_save.stop()
    _dragging = false
    if not _stock or _stock.problem: return
    var pending := _fields.keys().filter(_stock.changed)
    if pending.is_empty(): return
    var config := Config.active()
    if config and config.profile_patch:
        DirAccess.make_dir_recursive_absolute(config.profile_patch.get_base_dir())
    var problem := _stock.apply_fields(pending)
    if not problem: return
    _scene.desktop.notice.emit(problem)
    _stock = null
    _refresh_windows()


func _border_field(section: VBoxContainer, title: String, id: String) -> void:
    var row := U.row(_row(section, title), U.XS)
    U.stretch(row)
    _border_swatch = StockColor.Swatch.new()
    _border_swatch.name = "BorderColorSwatch"
    row.add_child(_border_swatch)
    U.min_width(_border_swatch, U.ICON_MD)
    var picker := _dropdown(row, title, id)
    picker.add_item(L10n.text("Palette"))
    picker.add_item(L10n.text("Accent"))
    picker.add_item(L10n.text("Custom"))
    picker.item_selected.connect(_choose_border)
    _fields[StockData.BORDER] = picker
    _border_value = U.input(section, L10n.text("Hex color"), "", U.MINI)
    _border_value.name = "BorderColorValue"
    _border_value.accessibility_name = title
    Enamel.search(_border_value)
    _border_value.text_submitted.connect(func(_value: String): _border_value.release_focus())
    _border_value.focus_exited.connect(_save_border)
    _border_value.text_changed.connect(_preview_border)
    _border_error = Enamel.label(U.wrap(U.txt(section, "", U.CAPTION, &"settings.destructive_text")))
    _border_error.hide()
    U.watch_palette(_border_swatch, _refresh_border)


func _refresh_border() -> void:
    if _stock and _stock.fields.has(StockData.BORDER): _sync_field(StockData.BORDER)


func _sync_border(token: String, reason: String) -> void:
    var index := 0 if token == "palette" else 1 if token == "accent" else 2
    var picker := _fields[StockData.BORDER] as OptionButton
    picker.select(index)
    _border_value.editable = reason.is_empty()
    _border_value.tooltip_text = reason if reason else L10n.text("Type $ for a color variable, or enter #RRGGBB or #RRGGBBAA")
    _border_value.visible = index == 2
    if not _border_value.has_focus() or reason:
        _border_value.text = token
        _preview_border(token)


func _preview_border(raw: String) -> void:
    var token := raw.strip_edges()
    var color: Variant = U.color(&"desktop.window_border") if token == "palette" else (
        _stock.resolved(_stock.fields[StockData.BORDER], token))
    _border_error.visible = not color is Color
    if _border_error.visible:
        _border_error.text = L10n.text("Choose a valid variable.") if token.begins_with("$") else L10n.text("Enter #RRGGBB or #RRGGBBAA.")
    else:
        _border_swatch.color = color


func _choose_border(index: int) -> void:
    if index < 2:
        _set_window(StockData.BORDER, "palette" if index == 0 else "accent")
        return
    var color := _border_swatch.color
    _set_window(StockData.BORDER, "#" + color.to_html(color.a8 < 255))
    _border_value.grab_focus.call_deferred()
    _border_value.select_all.call_deferred()


func _save_border() -> void:
    if not _stock or not _border_value.editable: return
    _preview_border(_border_value.text)
    if _border_error.visible:
        _scene.desktop.notice.emit(_border_error.text)
        _refresh_border()
        return
    _set_window(StockData.BORDER, _border_value.text.strip_edges())
