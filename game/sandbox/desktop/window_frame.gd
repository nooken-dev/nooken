extends Control
## The same frame hosts a sandbox tool or one client of the native compositor.
## Its geometry is in viewport coordinates. FrameAppearance fits the decorations
## in physical pixels while the hosted surface owns its buffer and resize queue.
signal motion_finished

const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const FrameAppearance := preload("res://sandbox/desktop/frame_appearance.gd")
const HudMotion := preload("res://ui/hud_motion.gd")
const Surface := preload("res://sandbox/desktop/surface.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

# Respect the cubic mask when dispatching a press to the client. The frame
# can still receive a resize gesture in the clipped corners.
class Client extends Control:
    var appearance: FrameAppearance

    func _has_point(at: Vector2) -> bool:
        return Rect2(Vector2.ZERO, size).has_point(at) and not appearance.cut_corner(at + position, appearance.border)


var desk
var id: String
var title: String
var kind: String
var slot := -1
var workspace := 1
var transient := false:
    set(value):
        if transient == value: return
        transient = value
        if _bar: _layout()
var minimized := false
var maximized := false
var fullscreen := false:
    set(value):
        if fullscreen == value: return
        fullscreen = value
        if _bar: _layout()
var floating := Rect2()
var has_device := false
var in_world := false
var client: Client
var _caption: Label
var _bar: Control
var _maximize: Button
var _place: Button
var _focused := false
var _motion = ClassDB.instantiate(&"NookenWindowMotion") if ClassDB.class_exists(&"NookenWindowMotion") else null
var _target := Rect2()
var _presented := Rect2()
var _pan := Vector2.ZERO
var _motion_target := Rect2()
var _started := 0
var _duration := 0.
var _from_alpha := 1.
var _to_alpha := 1.
var _moving := false
var _following_room := false
var _opening := true
var _leaving := false
var _expanding := false
var _surface: Surface
var _appearance := FrameAppearance.new()
var _overlay := U.plate(&"sandbox.chrome", U.R_CHIP)
var _decoration := Vector2.ZERO


func _ready() -> void:
    set_process(false)
    set_process_input(false)


static func transition_seconds(preferences: Dictionary, returning := true) -> float:
    if U.reduced_motion or preferences.style == "instant": return 0.
    return U.seconds(HudMotion.seconds(preferences, returning, false))


func setup(manager, key: String, app_kind: String, caption: String, body: Control, native_slot := -1) -> void:
    desk = manager
    id = key
    kind = app_kind
    slot = native_slot
    name = "Window" + id.capitalize().replace(" ", "")
    mouse_filter = MOUSE_FILTER_STOP
    add_child(_appearance)
    client = Client.new()
    client.appearance = _appearance
    client.mouse_filter = MOUSE_FILTER_IGNORE
    add_child(client)
    client.name = "Client"
    client.clip_contents = true
    client.add_child(body)
    _surface = body as Surface
    if _surface: _surface.gui_input.connect(_surface_input)
    U.fill(body)
    _bar = U.row(self, U.XS)
    _bar.name = "TitleBar"
    # Clip the title and the client independently so the frame can cast a shadow.
    _bar.clip_contents = true
    _bar.mouse_filter = MOUSE_FILTER_STOP
    _bar.mouse_default_cursor_shape = CURSOR_MOVE
    _bar.gui_input.connect(_title_input)
    visibility_changed.connect(_hide_overlay)
    _bar.draw.connect(_draw_overlay)
    var icon := U.texture(_bar, null, U.ICON_SM)
    U.bind_icon(icon, Enamel.app_icon.bind(kind, &"sandbox.selected"))
    _caption = Enamel.label(U.trim(U.txt(_bar, "", U.LEAD, &"sandbox.bar_dim", U.HEAVY)), true)
    rename_window(caption)
    if slot >= 0:
        _place = _action("ShowOnDevice", L10n.text("Show on device"), "location", desk.show_in_world)
        _place.hide()
    _action("Minimize", L10n.text("Minimize"), "minus", desk.minimize)
    _maximize = _action("Maximize", L10n.text("Maximize"), "window_maximize", desk.maximize)
    _action("Close", L10n.text("Close"), "close", desk.close_window)
    resized.connect(_layout)
    get_viewport().size_changed.connect(_layout)
    Config.watch(self, [FrameAppearance.Appearance.SECTION, "ui.sizing"], _refresh_appearance)
    U.watch_palette(self, _refresh_appearance)
    _refresh_appearance()


func _refresh_appearance() -> void:
    _appearance.refresh(_focused)
    var style := _appearance.settings
    _bar.layout_direction = LAYOUT_DIRECTION_RTL if style.action_side == "leading" else LAYOUT_DIRECTION_LTR
    _caption.horizontal_alignment = ["left", "center", "right"].find(style.title_alignment)
    if _surface:
        _caption.add_theme_font_size_override("font_size", style.title_text_px)
        for item in _bar.get_children():
            if item is Button:
                item.custom_minimum_size.x = style.button_width_px
                item.add_theme_constant_override("icon_max_width", style.button_icon_px)
    _layout()


func _action(key: String, label: String, icon: String, action: Callable) -> Button:
    var button := U.button(_bar, "", action.bind(id), U.CLEAR, &"sandbox.chrome_text", icon, U.COMPACT, 0, 0)
    Enamel.window_button(button)
    button.name = key
    button.tooltip_text = label
    button.accessibility_name = label
    return button


func set_device(value: bool) -> void:
    has_device = value
    if not has_device: in_world = false
    if _place: _place.visible = has_device
    _layout()


func rename_window(caption: String) -> void:
    title = caption
    _caption.text = caption
    accessibility_name = caption


func present(area: Rect2, focused: bool, animate := true, pan := Vector2.ZERO, work_seconds := -1.) -> void:
    _present_chrome(focused)
    set_interactive(true)
    if visible and not _leaving and _target == area:
        pan_to(pan)
        if (not animate or (work_seconds == 0. and _following_room)) and in_transition(): _finish_motion()
        return
    var first := presented_frame()
    var was_visible := visible
    var entering := not was_visible and _opening
    _pan = pan
    var preferences := HudMotion.preferences(null)
    var seconds := 0.
    if animate and (was_visible or entering):
        seconds = work_seconds if work_seconds >= 0. else transition_seconds(preferences)
    if _surface and work_seconds >= 0. and area.size != _target.size:
        _surface.defer_work_area_resize()
    _target = area
    _opening = false
    _leaving = false
    size = area.size
    show()
    first.position -= pan
    if entering:
        first = area if preferences.style == "fade" else _small_frame(area)
        modulate.a = 0. if seconds > 0. else 1.
    _following_room = work_seconds > 0. and seconds > 0.
    _start_motion(first, area, 1., seconds)


func resize_preview(area: Rect2, focused: bool, pan: Vector2, moving_room: bool) -> void:
    if not moving_room or not _moving:
        present(area, focused, false, pan)
        return
    # Keep the running work area offset while the pointer changes the tile.
    var drawn := Rect2(_presented.position + area.position - _target.position,
        (_presented.size + area.size - _target.size).max(Vector2.ONE))
    _pan = pan
    _target = area
    _motion_target = area
    size = area.size
    _paint_frame(drawn)


func _present_chrome(focused: bool) -> void:
    if focused != _focused:
        _focused = focused
        _appearance.highlight(focused)
        U.font_color(_caption, &"sandbox.chrome_text" if focused else &"sandbox.bar_dim")
        if not focused: _hide_overlay()
    var label := L10n.text("Restore") if maximized else L10n.text("Maximize")
    if _maximize.accessibility_name != label:
        _maximize.tooltip_text = label
        _maximize.accessibility_name = label
        U.glyph_icon(_maximize, "window_restore" if maximized else "window_maximize", &"sandbox.chrome_text")
        Enamel.window_button(_maximize)
        _refresh_appearance()


func prepare_open() -> void:
    _opening = true


func dismiss() -> void:
    _opening = true
    if not visible or _leaving: return
    _leaving = true
    _expanding = false
    _following_room = false
    set_interactive(false)
    var preferences := HudMotion.preferences(null)
    var target := _presented if preferences.style == "fade" else _small_frame(_presented)
    _start_motion(_presented, target, 0., transition_seconds(preferences, false))


func hide_frame() -> void:
    _stop_motion()
    _leaving = false
    modulate.a = 1.
    hide()


func set_interactive(enabled: bool) -> void:
    mouse_behavior_recursive = MOUSE_BEHAVIOR_INHERITED if enabled else MOUSE_BEHAVIOR_DISABLED
    focus_behavior_recursive = FOCUS_BEHAVIOR_INHERITED if enabled else FOCUS_BEHAVIOR_DISABLED


func accepts_input() -> bool:
    return visible and mouse_behavior_recursive != MOUSE_BEHAVIOR_DISABLED


func target_frame() -> Rect2:
    return Rect2(_target.position + _pan, _target.size)


func presented_frame() -> Rect2:
    # Pointer and drag routing use the last surface that was drawn.
    return Rect2(_presented.position + _pan, _presented.size)


func capture_frame() -> Rect2:
    var frame := presented_frame()
    _stop_motion()
    _target = _presented
    size = _presented.size
    modulate.a = 1.
    _paint_frame(_presented)
    return frame


func pan_to(pan: Vector2) -> void:
    if _pan == pan: return
    _pan = pan
    position = _presented.position + pan


func expand_from(origin: Rect2) -> void:
    var seconds := transition_seconds(HudMotion.preferences(null))
    if seconds <= 0. or not origin.has_area(): return
    var first := Rect2(origin.position.round() - _pan, origin.size)
    _expanding = true
    _following_room = false
    modulate.a = 1.
    _start_motion(first, _target, 1., seconds)


func is_expanding() -> bool:
    return _expanding


func in_transition() -> bool:
    return is_processing()


func holds_resize() -> bool:
    return _expanding or (_moving and not _presented.size.is_equal_approx(_target.size))


func _small_frame(frame: Rect2) -> Rect2:
    # Match the in-game opening and closing scale while keeping the center still.
    var extent := frame.size * .985
    return Rect2(frame.get_center() - extent * .5, extent)


func _start_motion(first: Rect2, destination: Rect2, opacity: float, seconds: float) -> void:
    _motion_target = destination
    _started = desk.motion_time()
    _duration = seconds * 1000000.
    _from_alpha = modulate.a
    _to_alpha = opacity
    _moving = _motion != null and _motion.begin_frame(first, destination, _started, seconds)
    if not _moving and (seconds <= 0. or _from_alpha == opacity):
        _finish_motion()
        return
    set_process(true)
    _paint_frame(first if _moving else destination)


func _process(_delta: float) -> void:
    var now: int = desk.motion_time()
    var progress := clampf((now - _started) / _duration, 0., 1.)
    if progress >= 1. or U.reduced_motion:
        _finish_motion()
        return
    var frame: Rect2 = _motion.frame_at(now, _motion_target) if _moving else _motion_target
    modulate.a = lerpf(_from_alpha, _to_alpha, U.ease(progress, U.QUART if _leaving else U.QUINT))
    _paint_frame(frame)


func finish_work_area_motion() -> void:
    if _following_room: _finish_motion()


func _finish_motion() -> void:
    var notify := in_transition()
    _stop_motion()
    if _leaving:
        hide_frame()
    else:
        modulate.a = 1.
        _paint_frame(_target)
    if notify: motion_finished.emit()


func _stop_motion() -> void:
    set_process(false)
    if _motion: _motion.stop()
    _moving = false
    _following_room = false
    _expanding = false


func _paint_frame(frame: Rect2) -> void:
    _presented = frame
    position = frame.position + _pan
    scale = Vector2.ONE if not _moving and frame == _target else frame.size / size.max(Vector2.ONE)
    if _surface: _surface.present_scale(scale)


func _layout() -> void:
    var density: Vector2 = desk._density()
    # Tools, dialogs and the return-to-device action always need a title.
    var available: Vector2 = size if size.x and size.y else desk.room().size
    var bounds := _appearance.fit(available, density,
        fullscreen, slot < 0 or transient or has_device, _surface)
    _decoration = available - bounds.size
    client.position = bounds.position
    client.size = (size - _decoration).max(Vector2.ZERO)
    set_process_input(false)
    _bar.visible = _appearance.header > 0.
    _bar.queue_redraw()
    if fullscreen: return
    var style := _appearance.settings
    var inset := float(U.px(U.FOCUS))
    var margin := _appearance.title_margin(inset)
    var span := maxf(0., _appearance.extent.x - 2. * margin)
    var height := _appearance.header if _appearance.header else float(style.title_height_px)
    # Fit the entire action row even in a narrow tile. Its unscaled minimum
    # keeps icon targets stable when just the caption needs to ellipsize.
    var minimum := _bar.get_combined_minimum_size().max(Vector2.ONE)
    var unit := minf(1., minf(span / minimum.x, height / minimum.y))
    if unit <= 0.:
        _bar.hide()
        return
    _bar.scale = Vector2.ONE * unit / density
    _bar.position = Vector2(margin, _appearance.border if _appearance.header else 0.) / density
    _bar.size = Vector2(span, height) / unit


func decoration() -> Vector2:
    return _decoration


func _draw_overlay() -> void:
    if not _appearance.header:
        _bar.draw_style_box(_overlay, Rect2(Vector2.ZERO, _bar.size))


func _hide_overlay() -> void:
    if not _appearance.header:
        _bar.hide()
        set_process_input(false)


func _input(event: InputEvent) -> void:
    # A child button can own hover instead of the row. Track only the open
    # overlay and close it on leaving the whole group, including its buttons.
    if event is InputEventMouseMotion and not _bar.get_global_rect().has_point(event.position):
        _hide_overlay()


func _surface_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion: _hover_title(client.position + event.position, event.button_mask)


func _hover_title(at: Vector2, buttons: int) -> void:
    if buttons or _bar.visible or fullscreen or not _focused or in_transition(): return
    # Reveal only on the rim. The rest of the app's own toolbar stays live.
    if _bar.get_rect().has_point(at) and _appearance.title_hover(at):
        _bar.show()
        set_process_input(true)


func _title_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        if event.double_click: desk.maximize(id)
        else: desk.begin_drag(self, _bar.get_global_transform_with_canvas() * event.position)


func _can_resize() -> bool:
    return not maximized and not fullscreen and not desk.is_tiled(self)


func _has_point(at: Vector2) -> bool:
    if not desk or not _appearance.settings: return false
    if _can_resize():
        var area := Rect2(Vector2.ZERO, _appearance.extent)
        return area.grow(_appearance.settings.resize_grip_px).has_point(at * _appearance.density)
    return Rect2(Vector2.ZERO, size).has_point(at) and not _appearance.cut_corner(at)


func contains_point(point: Vector2) -> bool:
    return _has_point((point - presented_frame().position) / scale)


func _edges(at: Vector2) -> Vector2:
    return _appearance.edge_at(at) if _can_resize() else Vector2.ZERO


func _get_cursor_shape(at: Vector2) -> CursorShape:
    var edge := _edges(at)
    if edge.x and edge.y: return CURSOR_FDIAGSIZE if edge.x == edge.y else CURSOR_BDIAGSIZE
    if edge.x: return CURSOR_HSIZE
    if edge.y: return CURSOR_VSIZE
    return CURSOR_ARROW


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion: _hover_title(event.position, event.button_mask)
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        var edges := _edges(event.position)
        if edges: desk.begin_drag(self, get_global_transform_with_canvas() * event.position, edges)
