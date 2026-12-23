extends Control
## A second view of the existing GPU feed. The geometry here is in physical
## game-window pixels, independent of both canvas stretch and the 3D camera.
signal motion_finished

const U = preload("res://ui/paint.gd")
const HudMotion = preload("res://ui/hud_motion.gd")
const Config = preload("res://config/game_config.gd")
const Appearance = preload("res://desktop/window_appearance.gd")
const Layout = preload("res://desktop/window_layout.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const WindowStatus = preload("res://desktop/window_status.gd")
const CORNERS = preload("res://desktop/window_corners.gdshader")
const SHADOW = preload("res://desktop/window_shadow.gdshader")
const GRIP := 8.
const TITLE_ROW_INSET := 2.
const BUTTON_PAINT_INSET := 2.
const BUTTON_RADIUS := U.R_CHIP
const SPATIAL_GAP := 4.

var desk
var window_space
var space:
    get: return window_space if is_instance_valid(window_space) else desk.workspace
var id := -1
var density := Vector2.ONE
var bounds := Rect2()
var display_rect := Rect2()
var source := Rect2i()
var _full := Vector2i.ZERO
var _texture: Texture2D
var _places := {}
var _restore := {}
var _caption: Label
var _choose: Button
var _world: Button
var _minimize: Button
var _maximize: Button
var _close: Button
var _edge_actions: Panel
var _status := WindowStatus.new()
var _has_frame := false
var _read_only := false
var _close_dialog: Callable
var _visual := Control.new()
var _shadow := Node2D.new()
var _surface := Node2D.new()
var _corners := ShaderMaterial.new()
var _shadow_style := ShaderMaterial.new()
var _appearance := {}
var _window_recipe := {}
var _border := 0.
var _shadow_size := 0.
var _radius := 0.
var _plate := StyleBoxFlat.new()
var _outline := U.plate(&"desktop.resize_preview", U.R_CONTROL, 0, 0, 0, &"desktop.resize_preview_edge", U.FOCUS)
var _resize_ok := false
var _header := 28.
var _bar_min := 28.
var _grip := GRIP
var _button_width := 30.
var _button_face := 0
var _button_gap := 0
var _button_inset := 4.
var _ink: Variant = U.config_color(Appearance.SECTION, "active_frame_color", &"desktop.window_active_frame")
var _inactive: Variant = U.config_color(Appearance.SECTION, "inactive_frame_color", &"desktop.window_inactive_frame")
var _glyph: Variant = U.config_color(Appearance.SECTION, "button_icon_color", &"desktop.window_icon")
var _interaction = ClassDB.instantiate("NookenWindowInteraction")
var _drag: bool:
    get: return _interaction.dragging()
var _edge: Vector2:
    get: return _interaction.edge()
var _preview: Rect2:
    get: return _interaction.preview()
var _frameless := false
var _button_down := false
var _warn_until := 0
var _warning := ""
var _requested: Vector2i:
    get: return _interaction.requested()
var _mac := OS.get_name() == "macOS"
var _resize_timer: Timer
# In a workspace the layout owns the frame, the application owns its buffer.
# A fixed-size client is fitted without distorting its aspect or its input.
var allocated := Rect2()
# A VR click temporarily overrides the position, including during a client
# resize or a display change. A deliberate move or resize takes precedence.
var centered := false
var _restore_float := {}
var pending_place := {}
var _selected := true
var _frame_motion = ClassDB.instantiate("NookenWindowMotion")
var _presented := Rect2()
var _presented_client := Rect2()
var _texture_rect := Rect2()

func _ready() -> void:
    set_process(false)

static func transition_seconds(controller) -> float:
    if U.reduced_motion: return 0.
    var settings: Variant = controller.app.db.get("settings")
    var preferences := HudMotion.preferences(settings.get("hud_animation") if settings is Dictionary else null)
    return 0. if preferences.style == "instant" else U.seconds(HudMotion.seconds(preferences, true, false))

func _set_action_hint(button: Button, hint: String) -> void:
    if button.tooltip_text != hint: button.tooltip_text = hint
    if button.accessibility_name != hint: button.accessibility_name = hint


# Paint keeps the glyph and its state colors live across theme changes.
# Refitting the frame only needs a new binding when the symbol changes.
func _set_action_symbol(button: Button, symbol: String, ink: Variant) -> void:
    if button.get_meta(&"button_symbol") == symbol: return
    button.set_meta(&"button_symbol", symbol)
    U.glyph_icon(button, symbol, ink)


# Inset the paint without shrinking the clickable cell.
func _action(icon: String, hint: String, action: Callable, ink: Variant,
        hover := &"desktop.window_button_hover", pressed := &"desktop.window_button_pressed") -> Button:
    var button := U.button(_visual,"",Callable() if _read_only else action,U.CLEAR,ink,icon,0,0,BUTTON_RADIUS)
    _stock_action_paint(button,hover,pressed)
    _set_action_hint(button,hint)
    return button


func _stock_action_paint(button: Button, hover := &"desktop.window_button_hover",
        pressed := &"desktop.window_button_pressed") -> void:
    for state in ["hover", "pressed", "hover_pressed"]:
        var style := U.plate(hover if state == "hover" else pressed, BUTTON_RADIUS)
        style.set_expand_margin_all(-BUTTON_PAINT_INSET)
        button.add_theme_stylebox_override(state,style)
    var focus := U.focus_ring(BUTTON_RADIUS, &"desktop.window_button_focus", U.RULE, true)
    focus.set_expand_margin_all(-BUTTON_PAINT_INSET)
    button.add_theme_stylebox_override("focus",focus)


func _paint_window_controls() -> void:
    for button: Button in [_minimize, _maximize, _close]:
        if _button_face:
            U.style_button(button, &"desktop.window_button_hover", _glyph, _button_face * .5,
                0, U.CLEAR, true, 0, 0, U.WINDOW_CONTROL)
            # Keep the input cell square and inset the circular face on each side.
            for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
                var style := button.get_theme_stylebox(state) as StyleBoxFlat
                style.set_expand_margin_all((_button_face - _button_width) * .5)
        else:
            U.style_button(button, U.CLEAR, _glyph, BUTTON_RADIUS)
            if button == _close:
                _stock_action_paint(button, &"desktop.window_close_hover", &"desktop.window_close_pressed")
            else:
                _stock_action_paint(button)
    U.glyph_icon(_minimize, "window_minimize" if _button_face else "minus", _glyph)
    U.glyph_icon(_close, "close", _glyph)
    _refresh_maximize_button()

# A preview borrows the texture only. It has no slot, client resize timer,
# input callbacks or workspace membership, even if the source disappears.
func setup_preview(controller) -> void:
    _read_only = true
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    setup(controller)
    name = "PreviewWindow"
    _status.hide()

func present_preview(area: Rect2, image: Texture2D, region: Rect2i, title: String,
        draft: Dictionary, actual_size := false, animate := false) -> void:
    assert(_read_only)
    var first := presented_frame()
    var client := _presented_client
    _appearance = draft.duplicate()
    _apply_chrome()
    _caption.text = title
    _texture = image
    _has_frame = true
    source = region
    _interaction.set_buffer(_full, source, false)
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    var target := Rect2(area.position.round(), area.size.round())
    var moved := target != allocated
    if moved and not animate: _finish_settle()
    allocated = target
    _fit_frame(allocated, false, false, actual_size)
    show()
    if moved and animate: settle_from(first, client)

func setup(controller, close_dialog := Callable()) -> void:
    desk = controller
    _close_dialog = close_dialog
    name = "FlatWindow"
    hide()
    mouse_filter = MOUSE_FILTER_STOP
    _visual.mouse_filter = MOUSE_FILTER_IGNORE
    _visual.draw.connect(_draw_frame_controls)
    add_child(_visual)
    if _managed() and not _read_only:
        _edge_actions = U.panel(_visual,_ink,U.R_CHIP)
        _edge_actions.name = "WindowEdgeActions"
        _edge_actions.hide()
    _interaction.set_backend(_mac, not _read_only and desk.feeds.nested)
    if not _read_only and desk.feeds.nested:
        _resize_timer = Timer.new()
        _resize_timer.one_shot = true
        _resize_timer.ignore_time_scale = true
        _resize_timer.timeout.connect(_flush_live_resize)
        add_child(_resize_timer)
    _choose = _action("grid", L10n.text("Choose a window    F8"), _pick, _glyph)
    _caption = U.trim(U.txt(_visual, "", U.MICRO, &"desktop.window_title_text", U.REGULAR))
    _world = _action("visor", L10n.text("View this screen on the island"), _spatial_view, &"desktop.window_vr_text")
    _world.name = "ShowInWorld"
    visibility_changed.connect(refresh_spatial_button)
    _minimize = _action("minus", L10n.text("Back to the island    ·    F8 to return"), _minimize_app, _glyph)
    _minimize.name = "Minimize"
    _maximize = _action("window_maximize", L10n.text("Maximize window"), _toggle_size, _glyph)
    _maximize.name = "MaximizeWindow"
    var close_hint := L10n.text("Close file picker") if _close_dialog.is_valid() else (
        L10n.text("Return window to Mac desktop") if _mac else L10n.text("Disconnect and keep the app open"))
    _close = _action("close", close_hint, _close_dialog if _close_dialog.is_valid() else _disconnect,
        _glyph, &"desktop.window_close_hover", &"desktop.window_close_pressed")
    _close.name = "CloseHostedWindow"
    refresh_keys()
    _visual.add_child(_status)
    if space: _header = 0.
    for child: Control in _visual.get_children():
        child.texture_filter = TEXTURE_FILTER_LINEAR
    # Only the frame and live feed share the mask. Leave the grip and
    # resize preview free to extend beyond the outline.
    _corners.shader = CORNERS
    _shadow_style.shader = SHADOW
    _shadow.material = _shadow_style
    _shadow.show_behind_parent = true
    _shadow.draw.connect(_draw_shadow)
    _shadow.hide()
    _visual.add_child(_shadow)
    _surface.show_behind_parent = true
    _surface.draw.connect(_draw_surface)
    _visual.add_child(_surface)
    _plate.set_corner_radius_all(U.px(U.R_CHIP))
    _plate.corner_detail = 12
    refresh_chrome()
    for button: Button in [_choose, _world, _minimize, _maximize, _close]:
        U.bind_appearance(button, ^"theme_override_constants/icon_max_width", func() -> int: return _appearance.button_icon_px)
    var config_sections := [Appearance.SECTION, "ui.sizing"]
    if not space: config_sections.append("desktop.layout")
    if not _read_only: Config.watch(self, config_sections, refresh_chrome)
    U.watch_palette(self, _refresh_theme)

func refresh_chrome() -> void:
    _window_recipe = U.Interface.layout("window")
    _appearance = Appearance.settings()
    _apply_chrome()
    if id != -1 and visible: refit()

func _apply_chrome() -> void:
    # Size the decorations in physical pixels, like the client frame.
    _bar_min = _appearance.title_height_px
    _grip = _appearance.resize_grip_px
    var previous_width := _button_width
    _button_width = _appearance.button_width_px
    var face := mini(_appearance.button_face_px, floori(_button_width))
    if face != _button_face or (face and _button_width != previous_width):
        _button_face = face
        _paint_window_controls()
    _button_gap = _appearance.button_gap_px
    _button_inset = _appearance.button_inset_px
    # A modal picker needs its own Close button even when app titles are hidden.
    var show_title: bool = _close_dialog.is_valid() or _appearance.show_title_bar
    _interaction.set_style(_grip, Vector2(_bar_min, _appearance.max_title_height_px), show_title,
        _appearance.border_width_px if _appearance.show_border else 0., _appearance.corner_radius_px, _appearance.corner_radius_fraction)
    _caption.add_theme_font_size_override("font_size", _appearance.title_text_px)
    _caption.horizontal_alignment = ["left", "center", "right"].find(_appearance.get("title_alignment", "left"))
    var icon_size: int = _appearance.button_icon_px
    for button: Button in [_choose, _world, _minimize, _maximize, _close]:
        button.add_theme_constant_override("icon_max_width", icon_size)
    _surface.position = Vector2.ONE * _grip
    _shadow.position = _surface.position
    _refresh_paint()

func _refresh_theme() -> void:
    if not _read_only and _window_recipe != U.Interface.layout("window"):
        refresh_chrome()
    else:
        _refresh_paint()

func _refresh_paint() -> void:
    if not _read_only:
        _appearance.border_color = Appearance.border_color()
    _highlight_paint()
    _shadow.queue_redraw()

func _highlight_paint() -> void:
    var border: Color = _appearance.border_color
    _corners.set_shader_parameter("border_color", border if _selected else Appearance.inactive_border(border))
    _plate.bg_color = U.color(_ink if _selected else _inactive)
    if _edge_actions:
        _edge_actions.add_theme_stylebox_override("panel", U.plate(_ink,U.R_CHIP,0,0,0,&"desktop.window_border",U.RULE))
    U.font_color(_caption, &"desktop.window_title_text" if _selected else &"desktop.window_title_inactive_text")
    _surface.queue_redraw()
    _visual.queue_redraw()

func refresh_keys() -> void:
    if not _managed(): return
    var keys = space.keys
    _set_action_hint(_choose, L10n.text("Choose a window    ") + keys.prefix_hint("desktop_screens","F8"))
    _set_action_hint(_minimize, L10n.text("Minimize to dock    ") + keys.hint("minimize",L10n.text("Super + M")))
    _set_action_hint(_close, L10n.text("Close app    ") + keys.hint("close",L10n.text("Super + W")))
    _refresh_maximize_button()


func _refresh_maximize_button() -> void:
    var maximized := _restore.has(id)
    var hint := ""
    if _managed():
        maximized = id >= 0 and space.zoomed == id and not space.compact_agent(id)
        hint = "    " + space.keys.hint("maximize",L10n.text("Super + Alt + F"))
    _set_action_symbol(_maximize, "window_restore" if maximized else "window_maximize", _glyph)
    _set_action_hint(_maximize, (L10n.text("Restore window") if maximized else L10n.text("Maximize window")) + hint)


# Returning from the island can reuse a window without reopening its app.
func refresh_spatial_button() -> void:
    if not is_visible_in_tree() or not is_instance_valid(_world) or _close_dialog.is_valid(): return
    var wearing: bool = desk.wearing_visor()
    _set_action_symbol(_world, "cube" if wearing else "visor", &"desktop.window_vr_text")
    _set_action_hint(_world, L10n.text("View this screen on the island") if wearing else L10n.text("Put on the VR headset and view this screen on the island"))
    _layout_title_bar(bounds.size.x, _title_design_width())

func _spatial_view() -> void:
    if window_space: desk.app.companions.bring_home(id, false)
    desk.show_in_world(id)

func _pick() -> void:
    if window_space: window_space.open_launcher()
    else: desk.pick_window(id)

func _minimize_app() -> void:
    if space: space.minimize(id)
    else: desk.leave()

func _disconnect() -> void:
    if space:
        space.close_app(id)
        return
    var slot := id
    desk.leave()
    desk.feeds.release(slot)
    desk.screens[slot].present({}, null)
    forget(slot)

func forget(slot: int) -> void:
    pending_place.clear()
    _places.erase(slot)
    _restore.erase(slot)
    _restore_float.clear()
    _interaction.invalidate()
    allocated = Rect2()

func open(slot: int, screen, info: Dictionary) -> void:
    show_feed(slot)
    refresh(screen, info)
    refit()


func show_feed(slot: int) -> void:
    id = slot
    _interaction.reset_client()
    _warn_until = 0
    show()

func move_to_canvas(canvas: Control, manager, at: Variant = null) -> void:
    hide_view()
    allocated = Rect2()
    _interaction.invalidate()
    _restore_float.clear()
    pending_place.clear()
    centered = false
    window_space = manager
    reparent(canvas, false)
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    _places.erase(id)
    if at is Vector2: _places[id] = at * density
    show()
    refit()
    refresh_keys()

func resizing() -> bool:
    var requested := _requested
    return visible and requested != Vector2i.ZERO and requested != _full

func hide_view() -> void:
    cancel()
    _finish_settle()
    # The client can change size while this view is hidden.
    if visible and _resize_ok and source.has_area() and not allocated.has_area() and pending_place.is_empty():
        pending_place = {"pixels": _saved_pixels()}
    hide()

func clear() -> void:
    centered = false
    if id == -1:
        return
    cancel()
    _finish_settle()
    hide()
    id = -1
    _texture = null
    _has_frame = false
    _full = Vector2i.ZERO
    source = Rect2i()
    _resize_ok = false
    _interaction.set_buffer(_full, source, false)
    _status.hide()
    _surface.queue_redraw()

func warn(words: String) -> void:
    _warn_until = Time.get_ticks_msec() + 3700
    _warning = words
    _status.present("", _warning, null, 0., _has_frame)

func refresh(screen, info: Dictionary) -> void:
    refresh_feed(screen.state, screen.pixels, screen.region, screen.video.albedo_texture, info)


func refresh_feed(state: String, pixels: Vector2i, region: Rect2i, texture: Texture2D,
        info: Dictionary) -> void:
    var now := Time.get_ticks_msec()
    var live := state == "live"
    var can_resize: bool = live and info.get("resizable", false)
    var changed := pixels != _full or region != source
    var has_frame := live and texture != null and region.has_area()
    if _texture != texture or _has_frame != has_frame:
        _texture = texture
        _has_frame = has_frame
        _surface.queue_redraw()
    var title: String = str(info.get("title", "")) if info.get("title", "") else str(info.get("exe", "Screen %d" % (id + 1)))
    if space and info.has("kind"):
        title = Apps.name_of(info) if _caption.size.x < 162. else space.sessions.window_title(info)
    if _caption.text != title: _caption.text = title
    if changed or can_resize != _resize_ok:
        _resize_ok = can_resize
        source = region
        _full = pixels
        _interaction.set_buffer(_full, source, _resize_ok)
        if source.has_area() and changed and _restore_float and _restore_float.pixels == Vector2i.ZERO:
            _restore_float.pixels = _full
            _restore_float.at = _interaction.restore_center(_room())
        refit(_drag and (_mac or _resize_timer != null))
    # Wait for a live buffer. Tiled and snapped windows keep their floating
    # placement for a later switch to Floating.
    if pending_place and live and source.has_area():
        var place := pending_place
        pending_place = {}
        if allocated.has_area():
            _restore_float.merge(place, true)
        else:
            if place.has("at"): _places[id] = place.at
            # Replace any resize that the client has yet to apply.
            if _resize_ok: _send_size(place.pixels, true)
            refit()
    var expired: Variant = _interaction.expire(now, _has_frame)
    if expired:
        if expired.refit: refit(_drag)
        if expired.warn: warn(L10n.text("The app kept its previous size."))
    if now < _warn_until:
        _status.present("", _warning, null, 0., _has_frame)
        return
    if _has_frame:
        _status.hide()
        return
    match state:
        "closed":
            _status.present(L10n.text("Window closed"), L10n.text("Press %s to choose another window.") % desk.app.ui.key_hint("screens","F8"))
        "error":
            _status.present(L10n.text("Window unavailable"), info.get("error", ""))
        "minimized", "paused":
            _status.present(L10n.text("Window minimized") if state == "minimized" else L10n.text("Capture paused"),
                L10n.text("Restore the app on your desktop to resume."))
        _:
            var app_name := Apps.name_of(info) if info.get("kind", "") else title
            var heading := L10n.text("Opening %s…") % app_name if state == "starting" else L10n.text("Connecting…")
            var art: Texture2D = desk.controls.window_icon(info)
            if _close_dialog.is_valid():
                heading = L10n.text("Opening file picker…")
                art = U.glyph_texture("folder", WindowStatus.ACCENT)
            var settings: Variant = desk.app.db.get("settings")
            var reduced: bool = Config.preferred(settings if settings is Dictionary else {},
                "preferences.display", "reduced_motion", false)
            _status.present(heading, "", art, 0. if reduced else U.seconds(1.4))

func _room() -> Rect2:
    if space: return space.room()
    return _interaction.capture_room(get_window().size, Layout.margin())

func refit(keep_drag := false, refresh_size := false) -> void:
    if id == -1:
        return
    if not keep_drag: cancel()
    if refresh_size: _interaction.invalidate()
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    _fit_frame(_room(), keep_drag, refresh_size)

func _fit_frame(area: Rect2, keep_drag := false, refresh_size := false, actual_size := false) -> void:
    _frameless = not _read_only and _managed() and space.fullscreen_id == id
    var design_width := _title_design_width()
    _interaction.set_output(allocated, density, space != null or _read_only, _frameless, design_width, centered)
    var fit: Dictionary = _interaction.fit_frame(area, _places.get(id, Vector2.INF), keep_drag, actual_size, visible)
    if fit.target != Vector2i.ZERO: _send_size(fit.target, refresh_size)
    var client: Rect2 = _interaction.client_rect()
    var new_buffer: bool = bounds == fit.bounds and display_rect.size != client.size
    bounds = fit.bounds
    display_rect = client
    source = fit.source
    _header = fit.header
    _border = fit.border
    _radius = fit.radius
    _visual.texture_filter = TEXTURE_FILTER_NEAREST if display_rect.size == Vector2(source.size) else TEXTURE_FILTER_LINEAR
    size = bounds.size + Vector2.ONE * _grip * 2.
    if new_buffer and in_transition():
        _frame_motion.begin_content(_presented_client, display_rect, desk.feeds.frame_time_usec())
    _present_frame()
    _layout_effects(bounds.size)
    _layout_title_bar(bounds.size.x, design_width)
    _status.fit(content_area(Rect2(Vector2.ONE * _grip, bounds.size)), _radius)
    _visual.queue_redraw()

func _layout_effects(frame: Vector2) -> void:
    _surface.material = _corners if _radius > 0. or _border > 0. else null
    if _surface.material:
        _corners.set_shader_parameter("half_size", frame * .5)
        _corners.set_shader_parameter("radius", _radius)
        _corners.set_shader_parameter("border_width", _border)
    _surface.queue_redraw()
    var shadow_on: bool = (space != null or _read_only) and not _frameless and _appearance.show_shadow
    _shadow_size = roundf(_appearance.shadow_size_px) if shadow_on else 0.
    _shadow.visible = _shadow_size > 0. and _appearance.shadow_opacity > 0.
    if _shadow.visible:
        _shadow_style.set_shader_parameter("half_size", frame * .5)
        _shadow_style.set_shader_parameter("radius", _radius)
        _shadow_style.set_shader_parameter("spread", _shadow_size)
        _shadow_style.set_shader_parameter("quality", Appearance.SHADOW_QUALITIES.find(_appearance.shadow_quality))
        _shadow.queue_redraw()

func _title_design_width() -> float:
    var controls_width := _button_width * (5. if space or _mac else 4.) + SPATIAL_GAP
    return maxf(256.,controls_width + 64.) if space else maxf(180.,controls_width + 42.)

func _layout_title_bar(width: float, design_width: float) -> void:
    var margin: float = _interaction.title_margin(TITLE_ROW_INSET, _button_inset)
    var span := width - 2. * margin
    var visible_bar := _header >= 12. and span > 18.
    for item: Control in [_caption,_choose,_world,_minimize,_maximize,_close]: item.visible = visible_bar
    if not visible_bar:
        if _edge_actions: _layout_edge_actions(width)
        return
    if _edge_actions: _edge_actions.hide()
    var dialog := _close_dialog.is_valid()
    _choose.visible = not dialog
    _world.visible = not dialog and desk.spatial_available()
    _minimize.visible = not dialog and (space != null or _mac)
    _maximize.visible = _managed() or _resize_ok
    if _maximize.visible: _refresh_maximize_button()
    var unit := minf(1., span / design_width)
    var height := _header - 2. * TITLE_ROW_INSET
    if _button_face or _button_gap:
        var separators := int(_maximize.visible) + int(_minimize.visible)
        var cells := 1 + separators + int(_choose.visible) + int(_world.visible)
        var controls_width := _button_width * cells + _button_gap * separators + SPATIAL_GAP * int(_world.visible)
        unit = minf(1., span / controls_width)
    if _button_face: unit = minf(unit, height / _button_width)
    var line := Vector2(_grip + margin, _grip + _border + roundf((_header - height * unit) * .5))
    var leading: bool = _appearance.get("action_side", "trailing") == "leading"
    var x := 0. if leading else span
    for button: Button in [_close,_maximize,_minimize,_world]:
        if not button.visible: continue
        var gap := 0.
        if button == _world: gap = SPATIAL_GAP * unit
        elif button != _close: gap = _button_gap * unit
        var extent := _button_width * unit
        var start := x + gap if leading else x - gap - extent
        var cell_height := _button_width if _button_face and button != _world else height
        button.position = line + Vector2(start, floorf((height - cell_height) * unit * .5))
        button.size = Vector2(_button_width, cell_height)
        x = start + extent if leading else start
    _choose.position = line + Vector2(span - _button_width * unit if leading else 0., 0.)
    _choose.size = Vector2(_button_width, height)
    var picker_width := 2. if dialog else _button_width + 4.
    var caption_start := x / unit + 8. if leading else picker_width
    var caption_end := span / unit - picker_width if leading else x / unit - 8.
    _caption.position = line + Vector2(caption_start * unit, 0.)
    _caption.size = Vector2(maxf(0., caption_end - caption_start), height)
    _caption.visible = _caption.size.x >= 20.
    for child: Control in [_choose,_caption,_world,_minimize,_maximize,_close]:
        child.scale = Vector2.ONE * unit

func _layout_edge_actions(width: float) -> void:
    var padding := float(U.px(U.XS))
    var inset := _border + padding
    var leading: bool = _appearance.get("action_side", "trailing") == "leading"
    var unit := clampf((width - 2. * inset) / (3. * _button_width), .1, 1.)
    var cell := Vector2(_button_width,_bar_min - 2. * TITLE_ROW_INSET)
    _edge_actions.size = cell * Vector2(3.,1.) * unit
    var left := inset if leading else width - _edge_actions.size.x - inset
    _edge_actions.position = Vector2(_grip + left,_grip + inset)
    var buttons := [_close,_maximize,_minimize] if leading else [_minimize,_maximize,_close]
    for i in buttons.size():
        var button: Button = buttons[i]
        button.position = _edge_actions.position + Vector2(i * cell.x * unit,0.)
        button.size = cell
        button.scale = Vector2.ONE * unit
        button.visible = _edge_actions.visible
    _refresh_maximize_button()

func edge_actions_visible() -> bool:
    return is_instance_valid(_edge_actions) and _edge_actions.visible

func hover_edge_actions(point: Vector2) -> void:
    if not _edge_actions or _header > 0. or in_transition() or not _selected:
        hide_edge_actions()
        return
    if _interaction.show_actions(point, _edge_actions.get_global_rect(), U.px(U.XS), _edge_actions.visible):
        _edge_actions.show()
        _minimize.show()
        _maximize.show()
        _close.show()
    else:
        hide_edge_actions()

func hide_edge_actions() -> void:
    if not edge_actions_visible(): return
    _edge_actions.hide()
    _minimize.hide()
    _maximize.hide()
    _close.hide()

func highlight(active: bool) -> void:
    if _selected == active: return
    _selected = active
    if not active: hide_edge_actions()
    _highlight_paint()

func _restore_position() -> Vector2:
    return _places.get(id,bounds.position) if centered else bounds.position

func remember_floating(at: Vector2) -> void:
    if not allocated.has_area():
        _restore_float = {"at": at, "pixels": _saved_pixels()}

func assign(frame: Rect2, animate := false) -> void:
    if frame == allocated: return
    var first := presented_frame()
    var client := _presented_client
    if not animate: _finish_settle()
    if not allocated.has_area() and frame.has_area() and _restore_float.is_empty():
        remember_floating(_restore_position())
    allocated = frame
    _interaction.invalidate()
    if not frame.has_area() and _restore_float:
        _places[id] = _restore_float.at
        if _restore_float.pixels != Vector2i.ZERO: _send_size(_restore_float.pixels)
        _restore_float.clear()
    refit()
    if animate: settle_from(first, client)

func in_transition() -> bool:
    return is_processing()

func presented_frame() -> Rect2:
    # Hit tests must read the last displayed frame even between display ticks.
    return _presented if in_transition() else bounds

func settle_from(first: Rect2, client: Rect2) -> void:
    if not is_visible_in_tree() or not _has_frame or first == bounds or not first.has_area():
        _finish_settle()
        return
    var now: int = desk.feeds.frame_time_usec()
    if not _frame_motion.begin_frame(first, bounds, now, transition_seconds(desk)):
        _finish_settle()
        return
    _frame_motion.begin_content(client, display_rect, now)
    hide_edge_actions()
    set_process(true)
    _apply_frame(first, client)

func _process(_delta: float) -> void:
    _present_frame()
    # Companion canvases redraw on demand, including the final settled sample.
    if is_instance_valid(window_space): window_space.request_frame()

func _finish_settle() -> void:
    if not in_transition(): return
    _frame_motion.stop()
    set_process(false)
    _surface.texture_filter = TEXTURE_FILTER_PARENT_NODE
    _apply_frame(bounds, display_rect)
    motion_finished.emit()

func _present_frame() -> void:
    if not in_transition():
        _apply_frame(bounds, display_rect)
        return
    if not is_visible_in_tree() or not _has_frame or U.reduced_motion:
        _finish_settle()
        return
    var now: int = desk.feeds.frame_time_usec()
    var frame: Rect2 = _frame_motion.frame_at(now, bounds)
    var client: Rect2 = _frame_motion.content_at(now, display_rect)
    if frame == bounds and client == display_rect: _finish_settle()
    else: _apply_frame(frame, client)

func _apply_frame(frame: Rect2, client: Rect2) -> void:
    # The window and the visible part of a letterboxed buffer can move by
    # different amounts. Draw in frame-local pixels and route input in screen pixels.
    _presented = frame
    _presented_client = client
    var stretch := frame.size / bounds.size if in_transition() else Vector2.ONE
    var texture: Rect2 = _interaction.present(frame, client, stretch)
    if _texture_rect != texture:
        _texture_rect = texture
        _surface.queue_redraw()
    if in_transition():
        _surface.texture_filter = TEXTURE_FILTER_NEAREST if client.size == Vector2(source.size) else TEXTURE_FILTER_LINEAR
    scale = stretch / density
    position = frame.position / density - Vector2.ONE * _grip * scale

# Moving an allocated tile only changes its screen position. Its native
# buffer and the requested size stay the same throughout a scroll.
func move_frame(at: Vector2, animate := false) -> void:
    if allocated.position == at: return
    var first := presented_frame()
    var client := _presented_client
    allocated.position = at
    _place(at)
    if animate: settle_from(first, client)


func needs_offset() -> bool:
    return not centered and not _places.has(id) and source.has_area() and not allocated.has_area()

func offset_initial(delta: Vector2) -> void:
    if needs_offset():
        _place(bounds.position + delta)
        _places[id] = bounds.position

func _place(at: Vector2) -> void:
    _interaction.place(at, allocated)
    _apply_position()

func _apply_position() -> void:
    bounds.position = _interaction.frame_position()
    display_rect = _interaction.client_rect()
    _present_frame()

func content_area(frame: Rect2) -> Rect2:
    return _interaction.content_area(frame)

func viewport_bounds() -> Rect2:
    var frame := presented_frame()
    return Rect2(frame.position / density, frame.size / density)


# Only trust physical frame coordinates while both surfaces are still on
# the ordinary canvas. A panel capture reparents the visual to a SubViewport.
func settled_surface() -> bool:
    if not _has_frame or _drag or in_transition() or resizing() or pending_place or allocated.has_area(): return false
    if _read_only or is_instance_valid(window_space) or is_queued_for_deletion(): return false
    if not _surface.is_visible_in_tree() or _visual.get_parent() != self or _surface.get_parent() != _visual: return false
    if not display_rect.has_area() or not bounds.encloses(display_rect): return false
    if top_level or _visual.top_level or _surface.top_level or show_behind_parent: return false
    if z_index or _visual.z_index or _surface.z_index or not z_as_relative \
            or not _visual.z_as_relative or not _surface.z_as_relative: return false
    if visibility_layer != 1 or _visual.visibility_layer != 1 or _surface.visibility_layer != 1: return false
    var expected := Transform2D(0., Vector2.ONE / density, 0., bounds.position / density)
    return _surface.get_global_transform_with_canvas().is_equal_approx(expected) and desk.feeds.current_image(id, _texture)


func opaque_interior() -> Rect2:
    # The app itself can have transparent pixels. Only _draw_surface's fill
    # underneath it can guarantee opacity, including after a live theme edit.
    if clip_children or _visual.clip_children or _surface.clip_children or clip_contents or _visual.clip_contents: return Rect2()
    if _surface.use_parent_material or (_surface.material and (_surface.material != _corners or _corners.shader != CORNERS)):
        return Rect2()
    if _frameless or _plate.bg_color.a != 1. or modulate.a != 1. or _visual.modulate.a != 1. \
            or _surface.modulate.a != 1. or _surface.self_modulate.a != 1.: return Rect2()
    # Stay inside the straight, fully opaque part of window_corners.gdshader,
    # with two physical pixels for the AA footprint and fractional placement.
    return bounds.grow(-ceilf(_radius) - 2.)


# Render the existing controls and client into the same texture for the
# perspective transition. The window itself stays in its desktop layout.
func begin_capture() -> SubViewport:
    _finish_settle()
    var capture := SubViewport.new()
    capture.disable_3d = true
    capture.transparent_bg = true
    capture.gui_disable_input = true
    capture.world_2d = World2D.new()
    capture.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    add_child(capture)
    _visual.reparent(capture, false)
    return capture

func capture_bounds(capture: SubViewport) -> Rect2:
    var rect := bounds.grow(ceilf(maxf(_grip, _shadow_size)))
    capture.size = Vector2i(rect.size)
    _visual.position = bounds.position - rect.position - Vector2.ONE * _grip
    return rect

func end_capture(capture: SubViewport) -> void:
    _visual.reparent(self, false)
    _visual.position = Vector2.ZERO
    capture.queue_free()

func _draw_surface() -> void:
    var frame := Rect2(Vector2.ZERO, bounds.size)
    var chrome := U.color(&"desktop.window_letterbox") if _frameless else _plate.bg_color
    if _has_frame:
        _surface.draw_rect(frame, chrome)
        _surface.draw_texture_rect_region(_texture, _texture_rect, Rect2(source))
        return
    # The same rounded mask clips the placeholder and title bar.
    var top := _header + _border
    if top > 0.:
        _surface.draw_rect(Rect2(0., 0., frame.size.x, top), chrome)
    _surface.draw_rect(Rect2(0., top, frame.size.x, frame.size.y - top), U.background(WindowStatus.SURFACE))

func _draw_shadow() -> void:
    var spread := _shadow_size
    var frame := bounds.size
    var cap := minf(ceilf(_radius),floorf(frame.y * .5))
    var shade := U.color(&"desktop.window_shadow")
    shade.a *= float(_appearance.get("shadow_opacity", 0.))
    # The opaque center needs no shadow draw. The top and bottom bands
    # include the clipped corners. The side bands connect them.
    _shadow.draw_rect(Rect2(-spread,-spread,frame.x + 2. * spread,cap + spread),shade)
    _shadow.draw_rect(Rect2(-spread,frame.y - cap,frame.x + 2. * spread,cap + spread),shade)
    var height := frame.y - 2. * cap
    if height > 0.:
        _shadow.draw_rect(Rect2(-spread,cap,spread,height),shade)
        _shadow.draw_rect(Rect2(frame.x,cap,spread,height),shade)

func _draw_frame_controls() -> void:
    var panel := Rect2(Vector2.ONE * _grip, bounds.size)
    if _resize_ok and _can_resize_edges():
        # Trace the curve in the resize gutter, outside the sampled pixels.
        var r := _radius * .7
        for extra in [3., 6.]:
            _visual.draw_arc(panel.end - Vector2.ONE * r, r + extra, PI * .14, PI * .36, 12, U.color(&"desktop.window_resize_handle"), 1.6, true)
    if _drag and _edge != Vector2.ZERO and not _mac and not _wayland_drag():
        var preview := _preview
        var outline := Rect2(preview.position - bounds.position + panel.position, preview.size)
        _visual.draw_style_box(_outline, outline)
        var px := _client_size(preview)
        var chip := Rect2((outline.get_center() - Vector2(69, 16)).round(), Vector2(138, 32))
        _visual.draw_style_box(_plate, chip)
        var ink := &"desktop.window_title_text" if _selected else &"desktop.window_title_inactive_text"
        _visual.draw_string(U.font(U.STRONG), chip.position + Vector2(0, 22), L10n.text("%d × %d") % [px.x, px.y], HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, U.px(U.SMALL), U.foreground(ink))

func _cut_corner(at: Vector2, border := 0.) -> bool:
    return _interaction.cut_corner(at, border)

func _companion_grip() -> bool:
    return _header == 0. and _border > 0. and _managed() and not _frameless and desk.app.displays.has_companions()

func _on_bar(at: Vector2) -> bool:
    return _interaction.on_bar(at, _companion_grip())

func _frame_point(point: Vector2) -> Vector2:
    return _interaction.frame_point(point)

func title_hover(point: Vector2, height: float) -> bool:
    return _interaction.title_hover(point, height)


func hit(point: Vector2, drag := false) -> Dictionary:
    return _interaction.hit(id, point, drag, _locked())

func point_for(pixel: Vector2) -> Vector2:
    return _interaction.point_for(pixel)

func wants_gui(event: InputEventMouse) -> bool:
    if _drag:
        return false
    if _button_down:
        if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
            _button_down = false
        return true
    if not edge_actions_visible() and not _on_bar(_frame_point(event.position)): return false
    for button: Button in [_choose, _world, _minimize, _maximize, _close]:
        if button.visible and button.get_global_rect().has_point(event.position):
            if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
                _button_down = true
            return true
    return false

func _managed() -> bool:
    return space != null and not _close_dialog.is_valid()


func _locked() -> bool:
    return _managed() and (space.is_tile(id) or space.zoomed == id)

func _can_resize_edges() -> bool:
    return not _locked() or space.can_restore_drag(id)

func _edge_at(at: Vector2) -> Vector2:
    return _interaction.edge_at(at, _can_resize_edges(), _companion_grip())

# Resolve in local pixels without recursively updating hover during input.
func _get_cursor_shape(point: Vector2) -> Control.CursorShape:
    return _interaction.cursor(point, _can_resize_edges(), _companion_grip())

func handle(event: InputEventMouse) -> bool:
    var at := event.position * density
    if _drag:
        if event is InputEventMouseMotion:
            _motion(at)
        if event is InputEventMouseButton and not event.pressed and _interaction.release_matches(event.button_index):
            _motion(at)
            _release_drag(at)
        return true
    var frame_at := _frame_point(event.position)
    var edge := _edge_at(frame_at)
    var bar := _on_bar(frame_at)
    if not bar and edge == Vector2.ZERO:
        return false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        if bar and edge == Vector2.ZERO and event.double_click and (_managed() or _resize_ok):
            _toggle_size()
        else:
            begin_drag(at,edge,MOUSE_BUTTON_LEFT)
    # Let Godot update the cursor on motion, without forwarding to Windows.
    return event is InputEventMouseButton

func begin_drag(at: Vector2, edge: Vector2, button: MouseButton) -> void:
    var restore: bool = _managed() and space.can_restore_drag(id)
    var locked := _locked()
    if edge != Vector2.ZERO:
        _finish_settle()
    elif in_transition() and not locked and not restore:
        var first := presented_frame()
        var client := _presented_client
        _place(_interaction.anchored_position(at, first))
        settle_from(first, client)
    _interaction.begin_drag(at, edge, button, _managed(), locked, restore)
    if _wayland_drag(): _resize_timer.stop()

func _release_drag(at: Vector2) -> void:
    var result: Dictionary = _interaction.release()
    if _resize_timer: _resize_timer.stop()
    if result.has("title"):
        var displays = desk.app.companions
        displays.clear_app_drag()
        if result.moved:
            var target := _app_drop(at, result.anchor)
            if not target.is_empty() and displays.move_app(id, target.output, target.at): return
        if result.unpin: centered = false
        if result.moved: space.drop_title(id, at, result.tile, result.origin)
        if not centered and not allocated.has_area(): _places[id] = bounds.position
        if result.moved and not result.tile and not _locked():
            space.save_floating(id, bounds.position, _saved_pixels())
    elif result.has("revert"):
        if result.revert != Vector2i.ZERO: _send_size(result.revert, true, true)
        refit()
    elif result.has("pixels"):
        centered = false
        if _managed(): space.unsnap(id)
        allocated = Rect2()
        _restore_float.clear()
        _restore.erase(id)
        _request(result.pixels, result.at, result.live)
        if _managed(): space.save_floating(id, _places.get(id, bounds.position), _saved_pixels())
    _visual.queue_redraw()

func _motion(at: Vector2) -> void:
    var step: String = _interaction.motion(at, Time.get_ticks_msec())
    if step == "Restore":
        # Detach before reflow so a synchronous refit cannot cancel the new grab.
        var previous := presented_frame()
        var client := _presented_client
        var press: Dictionary = _interaction.detach()
        space.restore_drag(id)
        if press.edge == Vector2.ZERO: _place(_interaction.anchored_position(press.point, press.original))
        begin_drag(press.point, press.edge, press.button)
        if press.edge == Vector2.ZERO: settle_from(previous, client)
        step = _interaction.motion(at, Time.get_ticks_msec())
    match step:
        "Move", "Swap":
            if _managed():
                var target := _app_drop(at, _interaction.anchor())
                desk.app.companions.preview_app_drag(self, target)
                if target.is_empty(): space.preview_title(id, at, step == "Swap")
                else: space.cancel_preview()
            if step == "Move": _apply_position()
        "Live":
            refit(true)
            _flush_live_resize()
        "Mac", "MacSend":
            refit(true)
            if step == "MacSend": _send_size(_interaction.local_size())
            _visual.queue_redraw()
        "Outline":
            _visual.queue_redraw()

func _app_drop(at: Vector2, anchor: Vector2) -> Dictionary:
    return desk.app.companions.app_drop_target(get_window(), at / density, anchor, bounds.size / density)

func _wayland_drag() -> bool:
    return _interaction.live_drag()

func _flush_live_resize() -> void:
    var delay: int = _interaction.resize_delay(Time.get_ticks_msec())
    if delay < 0: return
    if delay > 0:
        if _resize_timer.is_stopped(): _resize_timer.start(delay * .001)
        return
    _resize_timer.stop()
    _send_size(_interaction.drag_pixels(), false, true)

func cancel() -> bool:
    _button_down = false
    hide_edge_actions()
    if not _drag: return false
    var rollback: Dictionary = _interaction.cancel()
    if is_instance_valid(window_space): window_space.frame_cancelled(id)
    if _resize_timer: _resize_timer.stop()
    desk.app.companions.clear_app_drag()
    _finish_settle()
    allocated = rollback.allocated
    if _managed(): space.cancel_preview()
    if rollback.pixels != Vector2i.ZERO: _send_size(rollback.pixels, rollback.live, rollback.live)
    if rollback.refit: refit()
    _place(rollback.at)
    _visual.queue_redraw()
    return true

# Programmatic placement uses the same resize requests and per-profile storage
# as an edge drag. The actual app may apply stricter minimum dimensions.
func place_floating(at: Vector2, pixels: Vector2i, animate := false) -> bool:
    if not space or not source.has_area() or _drag or allocated.has_area(): return false
    if pixels != Vector2i.ZERO and (not _resize_ok or not _send_size(pixels)): return false
    centered = false
    var first := presented_frame()
    var client := _presented_client
    _places[id] = at
    if not animate: _finish_settle()
    if pixels != Vector2i.ZERO: refit()
    else: _place(at)
    if animate: settle_from(first, client)
    space.save_floating(id, at, _saved_pixels())
    return true

func _saved_pixels() -> Vector2i:
    var requested := _requested
    return requested if requested != Vector2i.ZERO else _full

func _client_size(frame: Rect2) -> Vector2i:
    return _interaction.client_size(frame)

func _toggle_size() -> void:
    if _managed():
        space.zoom(id)
        return
    var first := presented_frame()
    var client := _presented_client
    if _restore.has(id):
        var old: Dictionary = _restore[id]
        _restore.erase(id)
        _request(old.pixels, old.at)
    else:
        _restore[id] = {"pixels": _interaction.local_size(), "at": _restore_position()}
        var room := _room()
        _request(_client_size(room), room.position)
    settle_from(first, client)

func _request(pixels: Vector2i, at: Vector2, live := false) -> void:
    if not _send_size(pixels, false, live): return
    _interaction.set_local_size(pixels)
    if not centered: _places[id] = at
    refit()

func _send_size(pixels: Vector2i, refresh_size := false, live := false) -> bool:
    if not _interaction.needs_request(pixels, refresh_size, live): return true
    var reply: Dictionary = desk.feeds.resize_client(id, pixels)
    if reply.has("error"):
        if not _mac: _restore.erase(id)
        warn(reply.error)
        return false
    var target := pixels if _mac else Vector2i(reply.get("width", pixels.x), reply.get("height", pixels.y))
    _interaction.accepted(target, live, Time.get_ticks_msec())
    if not _mac and not space and not _close_dialog.is_valid(): desk.await_resize()
    return true
