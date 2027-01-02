extends Node3D
## A self-contained desktop and building experiment with its own sandbox profile.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Platform := preload("res://desktop/platform.gd")
const Windows := preload("res://runtime/window_layout.gd")
const Hud := preload("res://sandbox/hud/sandbox_hud.gd")
const DockPins := preload("res://sandbox/hud/dock_pins.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Navigation := preload("res://sandbox/navigation.gd")
const WindowTitle := preload("res://sandbox/desktop/window_title.gd")
const TITLE_KEY_ACTIONS := [&"ui_accept", &"ui_focus_next", &"ui_focus_prev",
    &"ui_left", &"ui_right", &"ui_up", &"ui_down"]
const DOCK_SECTION := "sandbox.dock"
const DOCK_DEFAULTS := {"visibility":"auto", "placement":"reserve", "animation":"slide", "duration_ms":220}
const DOCK_CHOICES := {
    "visibility":["auto", "always", "hidden"],
    "placement":["reserve", "overlay"],
    "animation":["slide", "stagger", "fade", "none"],
}
const DOCK_DURATION_RANGE := Vector2i(80, 600)
const GROUND_SECTION := "sandbox.ground"
const GROUND_SETTING := "style"
const CAMERA_SECTION := "sandbox.camera"
const CAMERA_DEFAULTS := {"blur": .35, "focus": .65, "fog": 1.}
const Field := preload("res://sandbox/field/meadow.gd")
const GROUND_STYLES := Field.STYLES
const TRAY_PANELS := ["system", "clock", "sound", "power", "wifi", "bluetooth", "dock_settings"]

signal started

var qa_path := ""
var camera := Camera3D.new()
var navigation := Navigation.new()
var builder := preload("res://sandbox/builder/placement.gd").new()
var devices := preload("res://sandbox/devices/browser_devices.gd").new()
var band_stage := preload("res://sandbox/band/stage.gd").new()
var band_cues := preload("res://sandbox/band/cue_controls.gd").new()
var desktop := preload("res://sandbox/desktop/desktop.gd").new()
var tray := preload("res://sandbox/tray.gd").new()
var world_rendering := preload("res://runtime/world_rendering.gd").new()
var battery_saver := preload("res://runtime/battery_saver.gd").new()
var hud := Hud.new()
var dock_pins := DockPins.new()
var panel := ""
var ground_style := "panels"
var world_title := ""
var minimize_on_background := true
var reduced_motion := false:
    set(value):
        var changed := reduced_motion != value
        reduced_motion = value
        U.reduced_motion = value
        if changed: _layout()
var _field := Field.new()
var _ambience := preload("res://sandbox/ambience.gd").new(camera, navigation, _field)
var camera_effects := true
var camera_blur := float(CAMERA_DEFAULTS.blur)
var camera_focus := float(CAMERA_DEFAULTS.focus)
var camera_fog := float(CAMERA_DEFAULTS.fog)
var _camera_save := Timer.new()
var _camera_unsaved := false
var _instruments := preload("res://sandbox/instruments.gd").new()
var _local_stats := preload("res://desktop/stats.gd").new()
var _menus := preload("res://sandbox/menus.gd").new()
var _builder_palette := preload("res://sandbox/builder/palette.gd").new()
var _toast: PanelContainer
var _notice_timeout: Timer
var _camera_button := MOUSE_BUTTON_NONE
var _camera_pan := false
var _pan_anchor := Vector2.ZERO
var _interface := ConfigFile.new()
var _interface_path := ""
var _dock_preferences := DOCK_DEFAULTS.duplicate()
var _syncing_room := false
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _pointer := Vector2.INF
var _title_keys: Dictionary[int, bool] = {}


func _ready() -> void:
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    var directory := Platform.session_folder(qa_path).path_join("Sandbox")
    _interface_path = directory.path_join("interface.cfg")
    _interface.load(_interface_path)
    _camera_save.one_shot = true
    _camera_save.wait_time = .35
    _camera_save.timeout.connect(_save_camera)
    add_child(_camera_save)
    var effects: Variant = _interface.get_value("camera", "effects", true)
    if effects is bool: camera_effects = effects
    var config := Config.active()
    if not config: config = Config.new()
    config.use_profile(directory)
    if not config.is_inside_tree(): add_child(config)
    L10n.start(directory)
    var window := get_window()
    var title: Variant = _interface.get_value("world", "title", "")
    if title is String: world_title = title.strip_edges().left(60)
    var minimize: Variant = _interface.get_value("windows", "minimize_on_background", true)
    if minimize is bool: minimize_on_background = minimize
    _apply_world_title()
    window.min_size = Windows.configured_minimum()
    window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
    window.theme = Enamel.theme()
    window.focus_exited.connect(_window_unfocused)
    window.focus_entered.connect(_wake_rendering)
    window.mouse_exited.connect(func():
        _pointer = Vector2.INF
        if builder.placing: _wake_rendering())
    window.size_changed.connect(_wake_rendering)
    world_rendering.setup(window)
    Config.watch(self, ["world.rendering"], _reload_world_pacing)
    Config.watch(self, ["display.window"], _configure_frame_limit)
    _load_dock_preferences()
    _configure()
    Config.watch(self, ["preferences.display", "sandbox.navigation", GROUND_SECTION, CAMERA_SECTION], _configure)
    Config.watch(self, [DOCK_SECTION, "profile", "ui.motion"], _load_dock_preferences)
    U.watch_appearance(self)
    _world()
    builder.setup(self, directory.path_join("builder.cfg"))
    builder.changed.connect(_builder_changed)
    builder.save_failed.connect(func():
        desktop.notice.emit(L10n.text("Could not save Builder pieces.")))
    var canvas := CanvasLayer.new()
    add_child(canvas)
    canvas.add_child(desktop)
    canvas.add_child(_builder_palette)
    canvas.add_child(_menus)
    _menus.setup(self)
    canvas.add_child(hud)
    hud.action_requested.connect(action)
    hud.resized.connect(_layout)
    hud.dock_inset_changed.connect(_layout)
    U.watch_palette(hud, _layout)
    _notice_timeout = Timer.new()
    _notice_timeout.one_shot = true
    _notice_timeout.timeout.connect(_clear_notice)
    add_child(_notice_timeout)
    desktop.notice.connect(_notice)
    desktop.shortcut_requested.connect(action)
    desktop.setup(directory, _interface.get_value("input", "linux_keybindings", {}), _save_bindings)
    hud.motion_time = desktop.motion_time
    hud.set_bindings(desktop.shortcuts.bindings, desktop.WORKSPACE_COUNT)
    desktop.shortcuts.changed.connect(hud.refresh_shortcut_hints)
    desktop.shortcuts.changed.connect(_menus.refresh_shortcuts)
    var layouts: Variant = _interface.get_value("windows", "layouts", {})
    var split_ratios: Variant = _interface.get_value("windows", "split_ratios", {})
    desktop.restore_layout_modes(layouts if layouts is Dictionary else {},
        split_ratios if split_ratios is Dictionary else {})
    desktop.layout_changed.connect(_save_workspace_layout)
    dock_pins.setup(desktop, directory.path_join("dock-pins.cfg"))
    hud.set_pins(dock_pins)
    _builder_palette.setup(self, builder)
    _builder_palette.inset_changed.connect(_layout)
    desktop.sync_room = _sync_desktop_room
    _layout(true)
    add_child(devices)
    devices.setup(self)
    var pose: Variant = _interface.get_value("stage", "pose", Transform3D()) if _interface.has_section_key("stage", "pose") else null
    var drum := devices.place_stage(pose)
    devices.stage_moved.connect(_save_stage_pose)
    add_child(band_stage)
    band_stage.setup(self, drum)
    _instruments.register(self)
    add_child(_local_stats)
    add_child(tray)
    tray.setup(self)
    add_child(band_cues)
    band_cues.setup(self, directory.path_join("band-cues.cfg"))
    desktop.changed.connect(_desktop_changed)
    update_status()
    _started.call_deferred()


func _started() -> void:
    var player_ready := OS.get_environment("NOOKEN_PLAYER_READY")
    if player_ready and not qa_path:
        var file := FileAccess.open(player_ready, FileAccess.WRITE)
        if file: file.store_string(OS.get_environment("NOOKEN_BUILD_REVISION"))
    started.emit()


func _configure() -> void:
    reduced_motion = Config.flag("preferences.display", "reduced_motion", false)
    U.apply_theme(U.theme_mode({}), U.accent_mode({}))
    navigation.configure()
    _load_ground_preference()
    _load_camera_adjustments()
    _configure_frame_limit()
    _wake_rendering()
    tray.refresh_settings()


func dock_preference(key: String) -> Variant:
    return _dock_preferences.get(key)


func dock_preference_managed(key: String) -> bool:
    return DOCK_DEFAULTS.has(key) and Config.prefers_file(DOCK_SECTION, key)


func set_dock_preference(key: String, value: Variant) -> void:
    var setting: Variant = _valid_dock_preference(key, value)
    if setting == null or setting == dock_preference(key) or dock_preference_managed(key): return
    var previous: Variant = _interface.get_value("dock", key) if _interface.has_section_key("dock", key) else null
    _interface.set_value("dock", key, setting)
    if _save_interface():
        _load_dock_preferences()
    else:
        _interface.set_value("dock", key, previous)
        desktop.notice.emit(L10n.text("Could not save the dock setting."))
        tray.refresh_settings()


func ground_preference_managed() -> bool:
    return Config.prefers_file(GROUND_SECTION, GROUND_SETTING)


func select_ground(style: String) -> void:
    if ground_preference_managed() or style == ground_style or style not in GROUND_STYLES: return
    _interface.set_value("ground", GROUND_SETTING, style)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save the ground setting."))
    _load_ground_preference()


func toggle_effects() -> void:
    camera_effects = not camera_effects
    _ambience.set_effects(camera_effects)
    _wake_rendering()
    _interface.set_value("camera", "effects", camera_effects)
    _camera_save.stop()
    _save_camera()


func camera_adjustment_managed(key: String) -> bool:
    return Config.prefers_file(CAMERA_SECTION, key)


func set_camera_adjustment(key: String, value: float) -> void:
    if not CAMERA_DEFAULTS.has(key) or not is_finite(value) or camera_adjustment_managed(key): return
    _interface.set_value("camera", key, clampf(value, 0., 1.))
    _load_camera_adjustments()
    _wake_rendering()
    _camera_unsaved = true
    _camera_save.start()


func _camera_adjustment(key: String) -> float:
    var fallback: float = CAMERA_DEFAULTS[key]
    var saved := {}
    var value: Variant = _interface.get_value("camera", key, fallback)
    if (value is int or value is float) and is_finite(float(value)): saved[key] = value
    return clampf(Config.preferred(saved, CAMERA_SECTION, key, fallback), 0., 1.)


func _load_camera_adjustments() -> void:
    camera_blur = _camera_adjustment("blur")
    camera_focus = _camera_adjustment("focus")
    camera_fog = _camera_adjustment("fog")
    _ambience.set_adjustments(camera_blur, camera_focus, camera_fog)


func _save_camera() -> void:
    _camera_unsaved = false
    if not _save_interface() and desktop.is_inside_tree():
        desktop.notice.emit(L10n.text("Could not save camera effects."))


func set_camera_projection(perspective: bool, preset := true) -> void:
    if not perspective and preset: navigation.isometric_preset()
    else: navigation.set_mode(Navigation.Mode.PERSPECTIVE if perspective else Navigation.Mode.ISOMETRIC)
    _interface.set_value("camera", "perspective", perspective)
    _camera_save.stop()
    _save_camera()
    _wake_rendering()


func set_world_title(value: String) -> void:
    var title := value.replace("\n", " ").replace("\r", " ").strip_edges().left(60)
    if title == world_title: return
    world_title = title
    _apply_world_title()
    _interface.set_value("world", "title", world_title)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save the world title."))


func _apply_world_title() -> void:
    get_window().title = world_title if world_title else L10n.text("Nooken · White sandbox")


func set_minimize_on_background(value: bool) -> void:
    if value == minimize_on_background: return
    minimize_on_background = value
    _interface.set_value("windows", "minimize_on_background", value)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save the background click setting."))


func _focus_world() -> void:
    var view := desktop.frame(desktop.active)
    if not builder.active and minimize_on_background and desktop.focused() and desktop.can_minimize(view):
        desktop.minimize(view.id, false)
    desktop.release_focus()
    if builder.active:
        var owner := get_viewport().gui_get_focus_owner()
        if owner: owner.release_focus()


func set_builder_active(value: bool) -> void:
    if value == builder.active: return
    _menus.dismiss(false)
    devices.cancel_edit()
    _stop_input()
    # Use the new tray inset when releasing a focused app from Builder.
    _syncing_room = true
    builder.set_active(value)
    _syncing_room = false
    _field.set_builder_view(value)
    if value and desktop.focused(): desktop.release_focus()
    else: _layout()


func _builder_changed() -> void:
    if builder.placing: devices.cancel_edit()
    _wake_rendering()


func _save_stage_pose(pose: Transform3D) -> void:
    _interface.set_value("stage", "pose", pose)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save the stage position."))
    _wake_rendering()


func _save_workspace_layout(page: int, mode: String, ratio: float) -> void:
    var saved: Variant = _interface.get_value("windows", "layouts", {})
    var saved_ratios: Variant = _interface.get_value("windows", "split_ratios", {})
    var layouts: Dictionary = saved if saved is Dictionary else {}
    var split_ratios: Dictionary = saved_ratios if saved_ratios is Dictionary else {}
    layouts[page] = mode
    split_ratios[page] = ratio
    _interface.set_value("windows", "layouts", layouts)
    _interface.set_value("windows", "split_ratios", split_ratios)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save the window layout."))


func _save_bindings(value: Dictionary) -> void:
    _interface.set_value("input", "linux_keybindings", value)
    if not _save_interface():
        desktop.notice.emit(L10n.text("Could not save keyboard shortcuts."))


func _save_interface() -> bool:
    if DirAccess.make_dir_recursive_absolute(_interface_path.get_base_dir()) != OK: return false
    var temporary := "%s.%d.tmp" % [_interface_path, OS.get_process_id()]
    var result := _interface.save(temporary)
    if result == OK:
        result = DirAccess.rename_absolute(temporary, _interface_path)
    if result != OK and FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
    return result == OK


func _load_ground_preference() -> void:
    var saved := {}
    var value: Variant = _interface.get_value("ground", GROUND_SETTING, "")
    if value in GROUND_STYLES: saved[GROUND_SETTING] = value
    var style: String = Config.preferred(saved, GROUND_SECTION, GROUND_SETTING, "panels", GROUND_STYLES)
    if style == ground_style: return
    ground_style = style
    _field.set_ground_style(style)
    _wake_rendering()


func _valid_dock_preference(key: String, value: Variant) -> Variant:
    if key == "duration_ms":
        if value is int or value is float:
            var milliseconds := float(value)
            if is_finite(milliseconds) and milliseconds == floorf(milliseconds):
                return int(clampf(milliseconds, DOCK_DURATION_RANGE.x, DOCK_DURATION_RANGE.y))
        return null
    return value if value is String and value in DOCK_CHOICES.get(key, []) else null


func _load_dock_preferences() -> void:
    for key: String in DOCK_DEFAULTS:
        var value: Variant = _valid_dock_preference(key, _interface.get_value("dock", key, false))
        if key == "visibility" and value == null:
            var auto_hide: Variant = _interface.get_value("dock", "auto_hide", "")
            if auto_hide is bool: value = "auto" if auto_hide else "always"
        var saved := {} if value == null else {key:value}
        var setting: Variant = Config.preferred(saved, DOCK_SECTION, key, DOCK_DEFAULTS[key],
            DOCK_CHOICES.get(key, []))
        _dock_preferences[key] = _valid_dock_preference(key, setting)
    _layout()
    _wake_rendering()
    tray.refresh_settings()


func _sync_desktop_room() -> Vector3:
    _syncing_room = true
    var fullscreen := desktop.is_fullscreen()
    var animation: String = _dock_preferences.animation
    var duration := 0. if fullscreen or reduced_motion or animation == "none" else (
        U.seconds(float(_dock_preferences.duration_ms) * .001))
    var view := desktop.frame(desktop.active)
    var visibility: String = _dock_preferences.visibility
    var show_automatically := not desktop.app_focused() or (view != null and view.maximized)
    var shown := not (fullscreen or builder.active) and (
        visibility == "always" or (visibility == "auto" and show_automatically))
    hud.visible = not fullscreen
    _builder_palette.set_suppressed(fullscreen)
    hud.show_dock(shown, animation, duration)
    _syncing_room = false
    return Vector3(0. if fullscreen else hud.top_inset(), bottom_inset(), duration)


func _world() -> void:
    add_child(camera)
    add_child(_field)
    navigation.setup(camera)
    var perspective: Variant = _interface.get_value("camera", "perspective", false)
    if perspective is bool and perspective: navigation.set_mode(Navigation.Mode.PERSPECTIVE)
    _ambience.set_effects(camera_effects)
    add_child(_ambience)
    _update_field(0.)


func _process(delta: float) -> void:
    var stats_start := Time.get_ticks_usec() if _local_stats.enabled else 0
    if stats_start: _local_stats.begin(stats_start)
    delta = minf(delta, .08)
    navigation.advance(delta, reduced_motion)
    if builder.placing:
        var over_field := not panel and _camera_button == MOUSE_BUTTON_NONE and _field_at(_pointer)
        builder.track(_pointer if over_field else Vector2.INF, Input.is_key_pressed(KEY_SHIFT))
    _update_field(delta)
    _instruments.update(navigation.focus_point, navigation.yaw, navigation.zoom)
    if panel and hud.dock_moving(): _menus.layout.call_deferred()
    _pace_rendering()
    if stats_start: _local_stats.end(stats_start, {})


func _configure_frame_limit() -> void:
    battery_saver.configure(Config.flag("preferences.display", "battery_saver", true),
        Config.integer("display.window", "battery_frame_cap", 60, 30, 120),
        Config.integer("preferences.display", "frame_limit", 0, 0, 240))


func _reload_world_pacing() -> void:
    world_rendering.configure()
    battery_saver.set_idle_poll_cap(0)


func _wake_rendering() -> void:
    world_rendering.wake()
    battery_saver.set_idle_poll_cap(0)


func _pace_rendering() -> void:
    battery_saver.poll()
    if not world_rendering.enabled(): return
    var still := _camera_button == MOUSE_BUTTON_NONE and not navigation.is_moving() \
        and not builder.dragging and not desktop.has_visible_clients() and not desktop.animating() \
        and not hud.dock_moving() \
        and not devices.has_visible_feed() and not band_stage.visible
    var animated_ground := ground_style == "grass" and not builder.active and not reduced_motion
    battery_saver.set_idle_poll_cap(world_rendering.pace(still, animated_ground))


func _update_field(delta: float) -> void:
    _field.update_field(delta, camera, navigation.view_height, navigation.focus_point, reduced_motion)


func set_device_footprints(footprints: PackedVector4Array) -> void:
    _field.set_device_footprints(footprints)


func bottom_inset() -> float:
    if not hud.visible: return 0.
    if builder.active: return _builder_palette.bottom_inset()
    return hud.bottom_inset() if _dock_preferences.placement == "reserve" else 0.


func menu_bottom_inset() -> float:
    if not hud.visible: return 0.
    return maxf(_builder_palette.bottom_inset(), maxf(hud.bottom_inset(), hud.visible_dock_inset()))


func _layout(snap := false) -> void:
    if _syncing_room or not desktop.sync_room.is_valid(): return
    var insets := _sync_desktop_room()
    desktop.set_insets(insets.x, insets.y, 0. if snap else insets.z)
    _menus.layout()


func _desktop_changed() -> void:
    _wake_rendering()
    if desktop.focused(): _stop_input()
    update_status()
    _menus.layout()
    _menus.request_refresh()


func update_status() -> void:
    var count := 0
    var entries := desktop.windows()
    for entry: Dictionary in entries:
        if entry.workspace == desktop.workspace: count += 1
    var can_minimize := desktop.can_minimize(desktop.frame(desktop.active))
    hud.set_status({"windows":count, "can_minimize":can_minimize, "workspace":desktop.workspace,
        "tiled":desktop.tiled, "panel":panel, "entries":entries, "active":desktop.active,
        "system":tray.status()})


func close_panel() -> void:
    if panel: _menus.dismiss()


func reopen_clock() -> void:
    if panel == "clock": _menus.open("clock")


func action(id: String) -> void:
    if id == "hide" and not desktop.can_minimize(desktop.frame(desktop.active)): return
    _wake_rendering()
    if id == "dismiss":
        _menus.dismiss(false)
        return
    if id == "fullscreen":
        tray.toggle_fullscreen()
        return
    if id == "stats":
        _toggle_stats()
        return
    if id in ["apps", "windows", "shortcuts"] or id in TRAY_PANELS:
        var opener := get_viewport().gui_get_focus_owner() if id == "shortcuts" else null
        devices.cancel_edit()
        _stop_input()
        desktop.release_focus()
        if panel == id: _menus.dismiss()
        else: _menus.open(id, opener)
    else:
        close_panel()
        if id.begins_with("workspace:"): desktop.go(int(id.get_slice(":", 1)))
        elif id.begins_with("focus:"): desktop.focus(id.trim_prefix("focus:"))
        elif id.begins_with("launch:"): desktop.launch(id.trim_prefix("launch:"))
        match id:
            "help": desktop.launch("controls")
            "settings": desktop.launch("settings")
            "next": desktop.cycle(1)
            "hide": desktop.minimize(desktop.active)
            "tile": desktop.set_tiled(not desktop.tiled)
            "left": navigation.orbit(-1)
            "right": navigation.orbit(1)
            "center": navigation.center()
            "in": navigation.magnify(1.)
            "out": navigation.magnify(-1.)
    hud.trigger(id)
    update_status()


func _toggle_stats() -> void:
    if desktop.host.feeds:
        desktop.host.feeds.toggle_stats()
    elif _local_stats.enabled:
        _local_stats.stop()
    else:
        var model := desktop.shortcuts.bindings
        var shortcut := model.hint("stats")
        if shortcut.is_empty(): shortcut = model.hint("desktop_stats")
        _local_stats.start({}, shortcut)


func _input(event: InputEvent) -> void:
    if not is_node_ready(): return
    _wake_rendering()
    if event is InputEventMouse: _pointer = event.position
    var handled := false
    if event is InputEventKey:
        handled = _keyboard(event)
    else:
        handled = _camera_drag_input(event) or devices.captured(event) or _builder_pointer(event)
        if not handled: handled = desktop.handle(event, not panel, _menus.launcher_ready())
        if not handled and event is InputEventMouseButton: handled = _menus.shortcut_pointer(event)
    if handled: get_viewport().set_input_as_handled()


func _builder_pointer(event: InputEvent) -> bool:
    if not builder.active: return false
    if not event is InputEventMouse: return builder.captured(event)
    if desktop.is_fullscreen(): return false
    if not panel and desktop.focused() and event is InputEventMouseButton and event.pressed \
            and event.button_index == MOUSE_BUTTON_LEFT and _builder_palette.has_point_at(event.position):
        desktop.release_focus()
    return builder.captured(event, not panel and _field_at(event.position))


func _start_camera_drag(event: InputEventMouseButton) -> void:
    desktop.release_focus()
    _camera_button = event.button_index
    _camera_pan = _camera_button == MOUSE_BUTTON_MIDDLE or event.shift_pressed
    _pan_anchor = event.position
    _previous_mouse_mode = Input.mouse_mode
    if DisplayServer.get_name() != "headless":
        # Relative motion keeps either drag usable at the edge of the window.
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end_camera_drag() -> void:
    if _camera_button == MOUSE_BUTTON_NONE: return
    _camera_button = MOUSE_BUTTON_NONE
    if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        Input.mouse_mode = _previous_mouse_mode


func _stop_input() -> void:
    _end_camera_drag()


func _window_unfocused() -> void:
    _title_keys.clear()
    devices.cancel_edit()
    if builder.active: builder.cancel_operation()
    _stop_input()


func _exit_tree() -> void:
    if _camera_unsaved: _save_camera()
    _end_camera_drag()
    world_rendering.stop()
    battery_saver.restore()


func _camera_drag_input(event: InputEvent) -> bool:
    if _camera_button == MOUSE_BUTTON_NONE: return false
    # A drag that starts in the field owns its motion and release even when
    # the pointer crosses an application or a HUD button.
    if event is InputEventMouseMotion:
        if _camera_pan: navigation.pan(event.relative, _pan_anchor)
        else: navigation.drag_view(event.relative)
    elif event is InputEventMouseButton:
        if not event.pressed and event.button_index == _camera_button:
            _end_camera_drag()
    else:
        return event is InputEventGesture or event is InputEventScreenTouch or event is InputEventScreenDrag
    return true


func _is_title_button(control: Control) -> bool:
    return control is Button and control.get_parent() is WindowTitle and control.is_visible_in_tree() \
        and control.get_focus_mode_with_override() == Control.FOCUS_ALL and not control.disabled


func _keyboard(event: InputEventKey) -> bool:
    var physical := event.physical_keycode if event.physical_keycode else event.keycode
    # A press owned by a title button stays local. Stop routing it to the
    # GUI after focus leaves the title so a held Tab cannot take it back.
    if _title_keys.has(physical):
        if not event.echo: _title_keys.erase(physical)
        if event.echo or not event.pressed:
            return not _is_title_button(get_viewport().gui_get_focus_owner())
    var enabled := not panel and (not builder.active or desktop.focused())
    if event.pressed and _menus.recording_shortcut():
        return desktop.claim_key(event) if _menus.shortcut_key(event) else false
    if desktop.command_key(event, enabled, _menus.launcher_ready()): return true
    if devices.captured(event): return true
    if not event.pressed: return enabled and desktop.handle(event)
    var key := event.keycode if event.keycode else event.physical_keycode
    var modifiers := event.get_modifiers_mask()
    if panel:
        if _menus.shortcut_key(event): return desktop.claim_key(event)
        if key == KEY_ESCAPE and not modifiers:
            _menus.dismiss()
            return desktop.claim_key(event)
        if key == KEY_TAB and modifiers in [0, KEY_MASK_SHIFT]:
            _menus.cycle_focus(event.shift_pressed)
            return desktop.claim_key(event)
        return false
    var owner := get_viewport().gui_get_focus_owner()
    var typing := owner is LineEdit or owner is TextEdit
    var digit := physical if physical >= KEY_0 and physical <= KEY_9 else key
    if not typing and desktop.shortcuts.bindings.prefix != KEY_MASK_CTRL \
            and modifiers in [KEY_MASK_CTRL, KEY_MASK_CTRL | KEY_MASK_SHIFT] \
            and digit >= KEY_0 and digit <= KEY_9:
        if not event.echo: desktop.go(10 if digit == KEY_0 else digit - KEY_0, event.shift_pressed)
        return desktop.claim_key(event)
    if enabled and not event.echo and _is_title_button(owner):
        for id: StringName in TITLE_KEY_ACTIONS:
            if event.is_action(id, true):
                _title_keys[physical] = true
                return false
    if enabled and desktop.handle(event): return true
    if typing or event.alt_pressed or event.meta_pressed or event.ctrl_pressed: return false
    if builder.active and not panel and not desktop.focused():
        if key == KEY_TAB and (not owner or _builder_palette.is_ancestor_of(owner)):
            _builder_palette.cycle_focus(event.shift_pressed)
            return true
        if key == KEY_ESCAPE:
            if not event.echo:
                _stop_input()
                if not builder.cancel_operation(): set_builder_active(false)
            return true
        if builder.captured(event): return true
    if key == KEY_TAB and not owner:
        var target: Control = hud.first_dock_button()
        if not target: target = hud.target("system")
        if desktop.focused():
            var active := desktop.frame(desktop.active)
            if active:
                for path: String in ["TitleBar/Minimize", "TitleBar/Close"]:
                    var button := active.get_node_or_null(path) as Button
                    if _is_title_button(button):
                        target = button
                        break
        if target and target.is_visible_in_tree() and target.focus_mode == Control.FOCUS_ALL:
            target.grab_focus()
            return desktop.claim_key(event)
    if not event.echo:
        if not modifiers and digit >= KEY_1 and digit <= KEY_8:
            var slot := dock_pins.slot_action(digit - KEY_1)
            if slot and (not slot.begins_with(DockPins.LAUNCH_PREFIX) or
                    dock_pins.app_available(slot.trim_prefix(DockPins.LAUNCH_PREFIX))):
                action(slot)
            return desktop.claim_key(event)
        if key == KEY_F1:
            action("help")
            return desktop.claim_key(event)
        if key == KEY_ESCAPE:
            _stop_input()
            if owner: owner.release_focus()
            return true
    if panel or desktop.focused(): return false
    match key:
        KEY_B:
            if owner: return false
            if not event.echo: set_builder_active(true)
        KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: action("in")
        KEY_MINUS, KEY_KP_SUBTRACT: action("out")
        KEY_HOME: action("center")
        KEY_P:
            if not event.echo: set_camera_projection(navigation.mode != Navigation.Mode.PERSPECTIVE, false)
        KEY_Q, KEY_R:
            if not event.echo: action("left" if key == KEY_Q else "right")
        _: return false
    return true


func _unhandled_input(event: InputEvent) -> void:
    if panel: return
    if event is InputEventScreenTouch and event.pressed:
        if not _field_at(event.position): return
        _focus_world()
    elif event is InputEventMouseButton and event.pressed:
        if not _field_at(event.position): return
        match event.button_index:
            MOUSE_BUTTON_LEFT:
                if builder.active:
                    _focus_world()
                    if builder.placing or builder.selected_id or not devices.press(event):
                        builder.press(event)
                elif not devices.press(event): _focus_world()
            MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE: _start_camera_drag(event)
            MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
                var steps := 1. if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.
                navigation.scroll(steps * (event.factor if event.factor > 0. else 1.), event.position)
            _: return
    elif event is InputEventPanGesture and _field_at(event.position):
        navigation.scroll(-event.delta.y / 48., event.position)
    elif event is InputEventMagnifyGesture and _field_at(event.position):
        navigation.pinch(event.factor, event.position)
    else: return
    get_viewport().set_input_as_handled()


func _field_at(point: Vector2) -> bool:
    if desktop.is_fullscreen() or point.y < hud.top_inset() or desktop.has_point_at(point) \
            or hud.dock_contains(point): return false
    if builder.active and (not get_viewport().get_visible_rect().has_point(point)
            or _builder_palette.has_point_at(point)): return false
    var hovered := get_viewport().gui_get_hovered_control()
    return not hovered or not hovered.get_global_rect().has_point(point)


func _notice(message: String) -> void:
    _clear_notice()
    _toast = Enamel.sheet(hud, U.LG, U.SM)
    _toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _toast.custom_maximum_size.x = U.px(U.PICKER) * 2.
    Enamel.label(U.wrap(U.txt(_toast, message, U.BODY, &"sandbox.readout")))
    U.anchor(_toast, Control.PRESET_CENTER_TOP, Vector2(_toast.custom_maximum_size.x, 0.),
        Vector2.DOWN * (hud.top_inset() + U.px(U.MD)))
    _notice_timeout.start(4.)


func _clear_notice() -> void:
    if _toast:
        _toast.queue_free()
        _toast = null
