extends Node3D
## A self-contained desktop and camera experiment. Unlike the island scene
## this has no island database, construction, travel or onboarding.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Platform := preload("res://desktop/platform.gd")
const Windows := preload("res://runtime/window_layout.gd")
const Hud := preload("res://sandbox/hud/sandbox_hud.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const Navigation := preload("res://sandbox/navigation.gd")

signal started

var qa_path := ""
var camera := Camera3D.new()
var pilot := preload("res://sandbox/character/pilot.gd").new()
var navigation := Navigation.new()
var devices := preload("res://sandbox/devices/youtube_devices.gd").new()
var desktop := preload("res://sandbox/desktop/desktop.gd").new()
var tray := preload("res://sandbox/tray.gd").new()
var hud := Hud.new()
var panel := ""
var reduced_motion := false:
    set(value):
        reduced_motion = value
        U.reduced_motion = value
var _field := preload("res://sandbox/field/meadow.gd").new()
var _instruments := preload("res://sandbox/instruments.gd").new()
var _menus := preload("res://sandbox/menus.gd").new()
var _toast: PanelContainer
var _notice_timeout: Timer
var _camera_button := MOUSE_BUTTON_NONE
var _camera_pan := false
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    var directory := Platform.session_folder(qa_path).path_join("Sandbox")
    var config := Config.active()
    if not config:
        config = Config.new()
        config.use_profile(directory)
        add_child(config)
    L10n.start(directory)
    var window := get_window()
    window.title = L10n.text("Nooken · White sandbox")
    window.min_size = Windows.configured_minimum()
    window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
    window.theme = Enamel.theme()
    window.focus_exited.connect(_window_unfocused)
    _configure()
    Config.watch(self, ["preferences.display", "sandbox.navigation"], _configure)
    U.watch_appearance(self)
    _world()
    var canvas := CanvasLayer.new()
    add_child(canvas)
    canvas.add_child(desktop)
    canvas.add_child(_menus)
    _menus.setup(self)
    canvas.add_child(hud)
    hud.action_requested.connect(action)
    hud.resized.connect(_layout)
    U.watch_palette(hud, _layout)
    _notice_timeout = Timer.new()
    _notice_timeout.one_shot = true
    _notice_timeout.timeout.connect(_clear_notice)
    add_child(_notice_timeout)
    desktop.notice.connect(_notice)
    desktop.setup(directory)
    add_child(devices)
    devices.setup(self)
    add_child(tray)
    tray.setup(self)
    _layout()
    _instruments.register(self)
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


func _world() -> void:
    var sky := Environment.new()
    sky.background_mode = Environment.BG_COLOR
    sky.background_color = Color.WHITE
    sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    sky.ambient_light_color = Color.WHITE
    sky.ambient_light_energy = .68
    camera.environment = sky
    add_child(camera)
    var sun := DirectionalLight3D.new()
    add_child(sun)
    sun.look_at_from_position(Vector3(-4., 7., 4.), Vector3.ZERO)
    sun.light_energy = 1.05
    add_child(_field)
    pilot.name = "Pilot"
    pilot.rotation.y = deg_to_rad(-24.)
    add_child(pilot)
    navigation.setup(pilot, camera)
    _update_field(0.)


func _process(delta: float) -> void:
    # A slow frame during native app startup must not teleport the pilot.
    delta = minf(delta, .08)
    navigation.advance(delta, reduced_motion)
    pilot.animate(delta, navigation.speed, reduced_motion)
    _update_field(delta)
    _instruments.update(pilot.position, navigation.yaw, navigation.zoom)


func _update_field(delta: float) -> void:
    var view := get_viewport().get_visible_rect().size
    _field.update_field(delta, pilot.position, navigation.view_center,
        view * (camera.size / maxf(1., view.y)), reduced_motion)


func set_device_footprints(footprints: PackedVector4Array) -> void:
    _field.set_device_footprints(footprints)


func _layout() -> void:
    desktop.set_insets(hud.top_inset(), hud.bottom_inset())


func _desktop_changed() -> void:
    if desktop.focused(): _stop_input()
    update_status()
    _menus.request_refresh()


func update_status() -> void:
    var count := 0
    var showing := 0
    var entries := desktop.windows()
    for entry: Dictionary in entries:
        if entry.workspace == desktop.workspace:
            count += 1
            if not entry.minimized: showing += 1
    hud.set_status({"windows":count, "visible":showing, "workspace":desktop.workspace,
        "tiled":desktop.tiled, "panel":panel, "entries":entries, "active":desktop.active,
        "system":tray.status()})


func close_panel() -> void:
    if panel: _menus.dismiss()


func reopen_clock() -> void:
    if panel == "clock": _menus.open("clock")


func action(id: String) -> void:
    if id in ["apps", "windows", "system", "clock"]:
        devices.cancel_edit()
        devices.clear_hover()
        _stop_input()
        desktop.release_focus()
        if panel == id: _menus.dismiss()
        else: _menus.open(id)
    else:
        close_panel()
        if id.begins_with("workspace:"): desktop.go(int(id.get_slice(":", 1)))
        elif id.begins_with("focus:"): desktop.focus(id.trim_prefix("focus:"))
        match id:
            "help": desktop.launch("controls")
            "next": desktop.cycle(1)
            "hide": desktop.minimize(desktop.active)
            "tile": desktop.set_tiled(not desktop.tiled)
            "left": navigation.orbit(-1)
            "right": navigation.orbit(1)
            "center": navigation.center()
            "in": navigation.magnify(1.)
            "out": navigation.magnify(-1.)
            "return":
                desktop.release_focus()
                navigation.walk_to(Vector3.ZERO)
    hud.trigger(id)
    update_status()


func _input(event: InputEvent) -> void:
    if not is_node_ready(): return
    var handled := _camera_drag_input(event) or devices.captured(event)
    if handled:
        get_viewport().set_input_as_handled()
        return
    if event is InputEventKey:
        handled = _keyboard(event)
    elif event is InputEventScreenDrag:
        handled = navigation.drag(event.index, event.position)
    elif event is InputEventScreenTouch and not event.pressed:
        handled = navigation.release(event.index, event.position)
    elif event is InputEventMouseMotion and navigation.drag(Navigation.MOUSE, event.position):
        handled = true
    elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
            and navigation.release(Navigation.MOUSE, event.position):
        handled = true
    elif not panel:
        handled = desktop.handle(event)
    if event is InputEventMouseMotion and not _field_at(event.position):
        devices.clear_hover()
    if handled: get_viewport().set_input_as_handled()


func _start_camera_drag(event: InputEventMouseButton) -> void:
    desktop.release_focus()
    devices.clear_hover()
    navigation.stop_steering()
    _camera_button = event.button_index
    _camera_pan = _camera_button == MOUSE_BUTTON_MIDDLE or event.shift_pressed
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
    navigation.cancel()


func _window_unfocused() -> void:
    devices.cancel_edit()
    devices.clear_hover()
    _stop_input()


func _exit_tree() -> void:
    _end_camera_drag()


func _camera_drag_input(event: InputEvent) -> bool:
    if _camera_button == MOUSE_BUTTON_NONE: return false
    # A drag that starts in the field owns its motion and release even when
    # the pointer crosses an application or a HUD button.
    if event is InputEventMouseMotion:
        if _camera_pan: navigation.pan(event.relative)
        else: navigation.drag_view(event.relative)
    elif event is InputEventMouseButton:
        if not event.pressed and event.button_index == _camera_button:
            _end_camera_drag()
    else:
        return event is InputEventGesture or event is InputEventScreenTouch or event is InputEventScreenDrag
    return true


func _keyboard(event: InputEventKey) -> bool:
    var key := event.keycode if event.keycode else event.physical_keycode
    if not event.pressed:
        navigation.key(event)
        return not panel and desktop.handle(event)
    if panel:
        if key == KEY_ESCAPE:
            _menus.dismiss()
            return true
        if key == KEY_TAB:
            _menus.cycle_focus(event.shift_pressed)
            return true
        # Let the search field own its letters, digits and editing shortcuts.
        if panel == "apps": return false
    if event.ctrl_pressed and key >= KEY_1 and key <= KEY_4:
        if not event.echo: desktop.go(key - KEY_1 + 1, event.shift_pressed)
        return true
    if not panel and desktop.handle(event): return true
    if event.alt_pressed or event.meta_pressed or event.ctrl_pressed: return false
    if key == KEY_TAB and not get_viewport().gui_get_focus_owner():
        var target := hud.target("apps")
        if desktop.focused():
            var active = desktop.frame(desktop.active)
            if active: target = active.get_node("TitleBar/Minimize")
        target.grab_focus()
        return true
    if not event.echo:
        if key >= KEY_1 and key <= KEY_8:
            action(Hud.ACTIONS[key - KEY_1])
            return true
        if key == KEY_F1:
            action("help")
            return true
        if key == KEY_F11:
            tray.toggle_fullscreen()
            return true
        if key == KEY_ESCAPE:
            _stop_input()
            var owner := get_viewport().gui_get_focus_owner()
            if owner: owner.release_focus()
            return true
    if panel or desktop.focused(): return false
    match key:
        KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: action("in")
        KEY_MINUS, KEY_KP_SUBTRACT: action("out")
        KEY_HOME: action("center")
        KEY_Q, KEY_R:
            if not event.echo: action("left" if key == KEY_Q else "right")
        _: return navigation.key(event)
    return true


func _unhandled_input(event: InputEvent) -> void:
    if panel: return
    if (event is InputEventMouse or event is InputEventPanGesture) and _field_at(event.position):
        if devices.pointer(event):
            get_viewport().set_input_as_handled()
            return
    if event is InputEventScreenTouch and event.pressed:
        if not _field_at(event.position): return
        desktop.release_focus()
        navigation.press(event.index, event.position)
    elif event is InputEventMouseButton and event.pressed:
        if not _field_at(event.position): return
        match event.button_index:
            MOUSE_BUTTON_LEFT:
                desktop.release_focus()
                navigation.press(Navigation.MOUSE, event.position)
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
    if point.y < hud.top_inset() or desktop.has_point_at(point): return false
    var hovered := get_viewport().gui_get_hovered_control()
    return not hovered or not hovered.get_global_rect().has_point(point)


func _notice(message: String) -> void:
    _clear_notice()
    _toast = Enamel.sheet(hud, U.LG, U.SM)
    _toast.custom_maximum_size.x = U.px(U.PICKER) * 2.
    Enamel.label(U.wrap(U.txt(_toast, message, U.BODY, &"sandbox.readout")))
    U.anchor(_toast, Control.PRESET_CENTER_TOP, Vector2(_toast.custom_maximum_size.x, 0.),
        Vector2.DOWN * (hud.top_inset() + U.px(U.MD)))
    _notice_timeout.start(4.)


func _clear_notice() -> void:
    if _toast:
        _toast.queue_free()
        _toast = null
