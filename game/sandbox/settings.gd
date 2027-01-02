extends RefCounted
## A persistent desktop tool. Live changes from shortcuts, workspace switches and
## game.toml update controls in place so the scroll position and focus survive.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Controls := preload("res://sandbox/device_level.gd")
const LayoutPicker := preload("res://desktop/layout_picker.gd")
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
var _dock: Button
var _dock_settings: Button
var _window_layout: OptionButton
var _rows: Array[GridContainer] = []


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
    _dock = _toggle(desktop, "AutoHideDock", L10n.text("Auto-hide dock"), scene.toggle_dock)
    _dock_settings = Enamel.menu_row(U.secondary(desktop, L10n.text("Dock settings"),
        scene.action.bind("dock_settings"), "settings"))
    _dock_settings.name = "DockSettings"
    _page.visibility_changed.connect(_visibility_changed)
    _page.resized.connect(_fit)
    U.watch_palette(_page, _fit)
    scene.desktop.changed.connect(_sync_layout)
    refresh()
    scene.desktop.add_tool("settings", L10n.text("Settings"), _page,
        Vector2(U.px(U.PICKER) * 2, U.px(U.LIMIT) + U.px(U.PICKER) + U.px(U.MINI)))


func _visibility_changed() -> void:
    if _page.is_visible_in_tree(): refresh()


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
    Enamel.toggle(_dock, _scene.auto_hide_dock)
    _dock.disabled = _scene.dock_preference_managed()
    if _dock.disabled: _dock.tooltip_text = L10n.text("Managed by game.toml")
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
    var row := U.row(_adjustments, U.SM)
    Enamel.label(U.wrap(U.txt(row, title, U.BODY, &"sandbox.readout")))
    var bar := HSlider.new()
    row.add_child(bar)
    bar.name = "Camera" + key.capitalize()
    bar.accessibility_name = title
    bar.max_value = 100.
    bar.step = 1.
    _sliders[key] = bar
    bar.scrollable = false
    bar.focus_mode = Control.FOCUS_ALL
    bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    U.stretch(bar)
    U.slider_focus(bar)
    bar.add_theme_stylebox_override("focus", Enamel.Box.new(Enamel.Face.FOCUS))
    Controls.style_level(bar)
    var label := Enamel.label(U.txt(row, "%d%%" % bar.value, U.LEAD, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT))
    _percentages[key] = label
    U.min_width(label, U.TOOL)
    bar.value_changed.connect(func(value: float):
        label.text = "%d%%" % value
        _scene.set_camera_adjustment(key, value / 100.))


func _picker(body: VBoxContainer, title: String, id: String) -> OptionButton:
    var picker := U.dropdown(_row(body, title), title)
    Enamel.button(picker)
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
