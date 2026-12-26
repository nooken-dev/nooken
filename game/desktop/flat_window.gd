extends Control
## A second view of the existing GPU feed. The geometry here is in physical
## game-window pixels, independent of both canvas stretch and the 3D camera.
const U = preload("res://ui/paint.gd")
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
# Keep the chrome on the pointer while limiting app reflow and buffer allocation.
const LIVE_RESIZE_INTERVAL_MS := 33
const SETTLE_SECONDS := .24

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
var _bar_max := 32.
var _grip := GRIP
var _button_width := 30.
var _button_inset := 4.
var _corner_fraction := .8
var _ink: Variant = U.config_color(Appearance.SECTION, "active_frame_color", &"desktop.window_active_frame")
var _inactive: Variant = U.config_color(Appearance.SECTION, "inactive_frame_color", &"desktop.window_inactive_frame")
var _glyph: Variant = U.config_color(Appearance.SECTION, "button_icon_color", &"desktop.window_icon")
var _drag := false
var _drag_button := MOUSE_BUTTON_LEFT
var _frameless := false
var _edge := Vector2.ZERO
var _start := Vector2.ZERO
var _from := Rect2()
var _preview := Rect2()
var _button_down := false
var _warn_until := 0
var _warning := ""
var _requested := Vector2i.ZERO
var _waiting_until := 0
# Mac windows resize in another process. Keep the local frame and pointer
# mapping live even when the client is still rendering its previous size.
var _mac := OS.get_name() == "macOS"
var _mac_size := Vector2i.ZERO
var _mac_original := Vector2i.ZERO
var _mac_sent := Vector2i.ZERO
var _mac_next := 0
var _resize_timer: Timer
var _wayland_origin := Vector2i.ZERO
var _wayland_inset := Vector2i.ZERO
var _wayland_target := Vector2i.ZERO
var _wayland_next := 0
# In a workspace the layout owns the frame, the application owns its buffer.
# A fixed-size client is fitted without distorting its aspect or its input.
var allocated := Rect2()
# A VR click temporarily overrides the position, including during a client
# resize or a display change. A deliberate move or resize takes precedence.
var centered := false
var _restore_float := {}
var pending_place := {}
var _last_target := Vector2i.ZERO
var _selected := true
var _grabbing_tile := false
var _moved := false
var _free_drag := Rect2()
var _restore_on_drag := false
var _settle: Tween
var _settle_from := Rect2()
var _settle_progress := 1.

func _set_action_hint(button: Button, hint: String) -> void:
    button.tooltip_text = hint
    button.accessibility_name = hint


# Inset the paint without shrinking the clickable cell.
func _action(icon: String, hint: String, action: Callable, ink: Variant,
        hover := &"desktop.window_button_hover", pressed := &"desktop.window_button_pressed") -> Button:
    var button := U.button(_visual,"",Callable() if _read_only else action,U.CLEAR,ink,icon,0,0,BUTTON_RADIUS)
    for state in ["hover", "pressed", "hover_pressed"]:
        var style := U.plate(hover if state == "hover" else pressed, BUTTON_RADIUS)
        style.set_expand_margin_all(-BUTTON_PAINT_INSET)
        button.add_theme_stylebox_override(state,style)
    var focus := U.focus_ring(BUTTON_RADIUS, &"desktop.window_button_focus", U.RULE, true)
    focus.set_expand_margin_all(-BUTTON_PAINT_INSET)
    button.add_theme_stylebox_override("focus",focus)
    _set_action_hint(button,hint)
    return button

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
        draft: Dictionary, actual_size := false) -> void:
    assert(_read_only)
    _appearance = draft.duplicate()
    _apply_chrome()
    _caption.text = title
    _texture = image
    _has_frame = true
    source = region
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    allocated = Rect2(area.position.round(),area.size.round())
    _fit_frame(allocated, false, false, actual_size)
    show()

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
    var close_hint := L10n.text("Close file picker") if _close_dialog.is_valid() else (
        L10n.text("Return window to Mac desktop") if _mac else L10n.text("Disconnect and keep the app open"))
    _close = _action("close", close_hint, _close_dialog if _close_dialog.is_valid() else _disconnect,
        _glyph, &"desktop.window_close_hover", &"desktop.window_close_pressed")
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
    _bar_max = maxf(_bar_min, _appearance.max_title_height_px)
    _grip = _appearance.resize_grip_px
    _button_width = _appearance.button_width_px
    _button_inset = _appearance.button_inset_px
    _corner_fraction = _appearance.corner_radius_fraction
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
    U.glyph_icon(_maximize, "window_restore" if maximized else "window_maximize", _glyph)
    _set_action_hint(_maximize, (L10n.text("Restore window") if maximized else L10n.text("Maximize window")) + hint)


# Returning from the island can reuse a window without reopening its app.
func refresh_spatial_button() -> void:
    if not is_visible_in_tree() or not is_instance_valid(_world) or _close_dialog.is_valid(): return
    var wearing: bool = desk.wearing_visor()
    U.glyph_icon(_world, "cube" if wearing else "visor", &"desktop.window_vr_text")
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
    _last_target = Vector2i.ZERO
    allocated = Rect2()

func open(slot: int, screen, info: Dictionary) -> void:
    show_feed(slot)
    refresh(screen, info)
    refit()


func show_feed(slot: int) -> void:
    id = slot
    _mac_size = Vector2i.ZERO
    _mac_sent = Vector2i.ZERO
    _warn_until = 0
    _requested = Vector2i.ZERO
    _wayland_target = Vector2i.ZERO
    show()

func move_to_canvas(canvas: Control, manager, at: Variant = null) -> void:
    hide_view()
    allocated = Rect2()
    _last_target = Vector2i.ZERO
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
    return visible and _requested != Vector2i.ZERO and _requested != _full

func hide_view() -> void:
    cancel()
    _finish_settle()
    # The client can change size while this view is hidden.
    if visible and _resize_ok and source.has_area() and not allocated.has_area() and pending_place.is_empty():
        var pixels := _requested if _requested != Vector2i.ZERO else _full
        pending_place = {"pixels": pixels}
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
        title = Apps.window_name(info) if _caption.size.x < 162. else space.sessions.window_title(info)
    if _caption.text != title: _caption.text = title
    if changed or can_resize != _resize_ok:
        _resize_ok = can_resize
        source = region
        _full = pixels
        if source.has_area() and changed:
            # An earlier configure can produce a frame after a newer one
            # was sent. Keep tracking the newest requested size.
            if _wayland_target == Vector2i.ZERO or _requested == _full:
                _requested = Vector2i.ZERO
            if _restore_float and _restore_float.pixels == Vector2i.ZERO:
                _restore_float.pixels = _full
                var area := _room()
                _restore_float.at = ((area.size - Vector2(source.size) - _decoration_size()) * .5).max(Vector2.ZERO) + area.position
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
    if _requested != Vector2i.ZERO and now > _waiting_until:
        var applied := _requested == _full
        # A tiled client can enforce its own minimum size. Its complete live
        # surface already fits the tile, even when a dock change makes every
        # tile a few pixels taller. Keep warnings for manual or failed resizes.
        var fitted := _wayland_target == Vector2i.ZERO and _requested == _last_target \
            and allocated.has_area() and _has_frame and display_rect.has_area() \
            and content_area(allocated).encloses(display_rect)
        _requested = Vector2i.ZERO
        if _wayland_target != Vector2i.ZERO or not allocated.has_area():
            _wayland_target = Vector2i.ZERO
            refit(_drag)
        if not applied and not fitted: warn(L10n.text("The app kept its previous size."))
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
            var app_name := Apps.window_name(info) if info.get("kind", "") else title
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
    var margin := Vector2.ONE * Layout.margin()
    return Rect2(margin, (Vector2(get_window().size) - margin * 2.).max(Vector2(160, 120)))

func refit(keep_drag := false, refresh_size := false) -> void:
    if id == -1:
        return
    if not keep_drag: cancel()
    if refresh_size: _last_target = Vector2i.ZERO
    density = Vector2(get_window().size) / get_viewport().get_visible_rect().size
    _fit_frame(_room(), keep_drag, refresh_size)

func _fit_frame(area: Rect2, keep_drag := false, refresh_size := false, actual_size := false) -> void:
    var live_drag := keep_drag and _wayland_drag()
    var previous_position := bounds.position
    var fixed := allocated.has_area() and not live_drag
    var available := allocated.size if fixed else area.size
    var bar_height := clampf(roundf(_bar_min * density.y), _bar_min, _bar_max)
    _frameless = not _read_only and _managed() and space.fullscreen_id == id
    var decorated := space != null or _read_only
    # Modal pickers have no app edge controls. Keep the title and Close
    # reachable even when ordinary desktop windows hide their title bars.
    var title_bar: bool = _close_dialog.is_valid() or not decorated or _appearance.show_title_bar
    _header = minf(bar_height, maxf(0., available.y - 1.)) if title_bar and not _frameless else 0.
    _border = 0.
    if decorated and _appearance.show_border and not _frameless:
        var limit := floorf((minf(available.x, available.y - _header) - 1.) * .5)
        _border = clampf(roundf(_appearance.border_width_px), 0., maxf(0., limit))
    var native := Vector2(source.size) if source.has_area() else Vector2(358., 240.)
    if _mac_size != Vector2i.ZERO: native = Vector2(_mac_size)
    if not fixed and resizing():
        native = Vector2(_requested - (_full - source.size)).max(Vector2.ONE)
    if live_drag: native = content_area(_preview).size.max(Vector2.ONE)
    var room := (available - _decoration_size()).max(Vector2.ONE)
    if actual_size:
        # Inspect the top-left client pixels at 1:1 without reconfiguring it.
        native = native.min(room.floor())
        source.size = Vector2i(native)
    var ratio := minf(1., minf(room.x / native.x, room.y / native.y))
    var extent := (native * ratio).round().max(Vector2.ONE)
    _visual.texture_filter = TEXTURE_FILTER_NEAREST if extent == Vector2(source.size) else TEXTURE_FILTER_LINEAR
    var frame := allocated.size if fixed else Vector2(extent.x if decorated else maxf(144., extent.x),extent.y) + _decoration_size()
    var center := (area.get_center() - frame * .5).round()
    bounds = allocated if fixed else Rect2(_places.get(id, center), frame)
    if centered: bounds.position = center
    if keep_drag: bounds.position = _preview.position if _edge != Vector2.ZERO else previous_position
    display_rect.size = extent
    size = frame + Vector2.ONE * _grip * 2.
    _place(bounds.position)
    var design_width := _title_design_width()
    var unit := minf(1., frame.x / design_width)
    var radius: float = _appearance.corner_radius_px if decorated else bar_height * _corner_fraction * unit
    _radius = 0. if _frameless else minf(radius, minf(frame.x, frame.y) * .5)
    _layout_effects(frame)
    _layout_title_bar(frame.x,design_width)
    _status.fit(content_area(Rect2(Vector2.ONE * _grip, frame)), _radius)
    if fixed and _resize_ok and source.has_area():
        var target := _client_size(allocated).clamp(Vector2i(64,64),Vector2i(8192,4320))
        if target != _last_target:
            _last_target = target
            _send_size(target, refresh_size)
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
    # Solve the frame's cubic corner at the top of the button row.
    var inner_radius := maxf(0., _radius - _border)
    var rise := maxf(0., inner_radius - TITLE_ROW_INSET)
    var corner_inset := inner_radius - pow(pow(inner_radius,3.) - pow(rise,3.),1. / 3.)
    var margin := _border + maxf(_button_inset,ceilf(corner_inset))
    var span := width - 2. * margin
    var visible_bar := _header >= 12. and span > 18.
    for item: Control in [_caption,_choose,_world,_minimize,_maximize,_close]: item.visible = visible_bar
    if not visible_bar:
        if _edge_actions: _layout_edge_actions(width)
        return
    if _edge_actions: _edge_actions.hide()
    var unit := minf(1., span / design_width)
    var height := _header - 2. * TITLE_ROW_INSET
    var line := Vector2(_grip + margin, _grip + _border + roundf((_header - height * unit) * .5))
    var leading: bool = _appearance.get("action_side", "trailing") == "leading"
    var x := 0. if leading else span
    var dialog := _close_dialog.is_valid()
    _choose.visible = not dialog
    _world.visible = not dialog and desk.spatial_available()
    _minimize.visible = not dialog and (space != null or _mac)
    _maximize.visible = _managed() or _resize_ok
    if _maximize.visible: _refresh_maximize_button()
    for button: Button in [_close,_maximize,_minimize,_world]:
        if not button.visible: continue
        var gap := SPATIAL_GAP * unit if button == _world else 0.
        var extent := _button_width * unit
        var start := x + gap if leading else x - gap - extent
        button.position = line + Vector2(start, 0.)
        button.size = Vector2(_button_width, height)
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
    if not _edge_actions or _header > 0. or _settle_progress < 1. or not _selected:
        hide_edge_actions()
        return
    var panel := _edge_actions.get_global_rect()
    var pixel := point * density
    # Reveal from the rim, keeping the app's own controls clickable farther down.
    var edge := Rect2(Vector2(panel.position.x * density.x,bounds.position.y - _grip),
        Vector2(panel.size.x * density.x,_grip + _border + U.px(U.XS) * 2.))
    if edge.has_point(pixel) or edge_actions_visible() and panel.has_point(point):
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
        _restore_float = {"at":at, "pixels":_requested if _requested != Vector2i.ZERO else _full}

func assign(frame: Rect2, animate := false) -> void:
    if frame == allocated: return
    var first := presented_frame()
    _finish_settle()
    if not allocated.has_area() and frame.has_area() and _restore_float.is_empty():
        remember_floating(_restore_position())
    allocated = frame
    _last_target = Vector2i.ZERO
    if not frame.has_area() and _restore_float:
        _places[id] = _restore_float.at
        if _restore_float.pixels != Vector2i.ZERO: _send_size(_restore_float.pixels)
        _restore_float.clear()
    refit()
    if animate: settle_from(first)

func presented_frame() -> Rect2:
    if _settle_progress >= 1.: return bounds
    var start := _settle_from.position
    if _drag and _edge == Vector2.ZERO: start += bounds.position - _from.position
    return Rect2(start.lerp(bounds.position,_settle_progress),_settle_from.size.lerp(bounds.size,_settle_progress))

func settle_from(first: Rect2) -> void:
    var duration := U.seconds(SETTLE_SECONDS)
    if U.reduced_motion or duration <= 0. or not visible or not _has_frame or not first.has_area() or first == bounds: return
    _finish_settle()
    _settle_from = first
    _settle_frame(0.)
    _settle = create_tween().set_ignore_time_scale(true).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
    _settle.tween_method(_settle_frame,0.,1.,duration)

func _settle_frame(progress: float) -> void:
    _settle_progress = progress
    _present_frame()

func _finish_settle() -> void:
    if _settle: _settle.kill()
    if _settle_progress < 1.: _settle_frame(1.)

func _present_frame() -> void:
    # Keep the client's configure and saved geometry at the destination.
    var frame := presented_frame()
    scale = Vector2.ONE / density if _settle_progress >= 1. else (frame.size / bounds.size) / density
    position = frame.position / density - Vector2.ONE * _grip * scale

# Moving an allocated tile only changes its screen position. Its native
# buffer and the requested size stay the same throughout a scroll.
func move_frame(at: Vector2) -> void:
    allocated.position = at
    _place(at)


func needs_offset() -> bool:
    return not centered and not _places.has(id) and source.has_area() and not allocated.has_area()

func offset_initial(delta: Vector2) -> void:
    if needs_offset():
        _place(bounds.position + delta)
        _places[id] = bounds.position

func _place(at: Vector2) -> void:
    bounds.position = at.round()
    if not allocated.has_area():
        var room := _room()
        bounds.position = Vector2.ZERO if _frameless else bounds.position.clamp(room.position,room.end - bounds.size)
    _present_frame()
    var content := content_area(bounds)
    display_rect.position = content.position + ((content.size - display_rect.size) * .5).floor()

func _decoration_size() -> Vector2:
    return Vector2(2. * _border, 2. * _border + _header)

func content_area(frame: Rect2) -> Rect2:
    return Rect2(frame.position + Vector2(_border,_border + _header),frame.size - _decoration_size())

func viewport_bounds() -> Rect2:
    var frame := presented_frame()
    return Rect2(frame.position / density, frame.size / density)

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
        _surface.draw_texture_rect_region(_texture, Rect2(display_rect.position - bounds.position, display_rect.size), Rect2(source))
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
        var outline := Rect2(_preview.position - bounds.position + panel.position, _preview.size)
        _visual.draw_style_box(_outline, outline)
        var px := _client_size(_preview)
        var chip := Rect2((outline.get_center() - Vector2(69, 16)).round(), Vector2(138, 32))
        _visual.draw_style_box(_plate, chip)
        var ink := &"desktop.window_title_text" if _selected else &"desktop.window_title_inactive_text"
        _visual.draw_string(U.font(U.STRONG), chip.position + Vector2(0, 22), L10n.text("%d × %d") % [px.x, px.y], HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, U.px(U.SMALL), U.foreground(ink))

# Match window_corners.gdshader without changing the app's rectangular UVs.
func _cut_corner(at: Vector2, border := 0.) -> bool:
    var radius := _radius - border
    if radius <= 0.: return false
    var inset := (at - bounds.position).min(bounds.end - at) - Vector2.ONE * border
    if inset.x >= radius or inset.y >= radius: return false
    var q := Vector2.ONE - inset / radius
    return (q * q).dot(q) > 1.

func _on_bar(at: Vector2) -> bool:
    var has_handle: bool = _header > 0. or (_border > 0. and _managed() and not _frameless and desk.app.displays.has_companions())
    return has_handle and at.y < bounds.position.y + _border + _header and bounds.has_point(at) and not _cut_corner(at)

func _frame_point(point: Vector2) -> Vector2:
    # Route through the frame the player sees while the motion is in progress.
    var at := point * density
    if _settle_progress >= 1.: return at
    var frame := presented_frame()
    return bounds.position + (at - frame.position) * bounds.size / frame.size

func hit(point: Vector2, drag := false) -> Dictionary:
    var at := _frame_point(point)
    if not drag and not bounds.grow(0. if _locked() else _grip).has_point(at):
        return {}
    var clipped := not drag and _cut_corner(at)
    if clipped and (not _resize_ok or _locked()): return {}
    var uv := (at - display_rect.position) / display_rect.size
    var inside := not clipped and display_rect.has_point(at) and (_border <= 0. or not _cut_corner(at,_border))
    var pixel := Vector2i(-1, -1)
    if source.has_area() and (inside or drag):
        var relative := Vector2i((uv * Vector2(source.size)).floor())
        if not drag or not desk.feeds.nested:
            relative = relative.clamp(Vector2i.ZERO, source.size - Vector2i.ONE)
        pixel = source.position + relative
    return {"id":id, "uv":uv, "inside":inside, "pixel":pixel}

func point_for(pixel: Vector2) -> Vector2:
    var uv := (pixel + Vector2(.5, .5) - Vector2(source.position)) / Vector2(source.size)
    var point := display_rect.position + display_rect.size * uv
    if _settle_progress < 1.:
        var frame := presented_frame()
        point = frame.position + (point - bounds.position) * frame.size / bounds.size
    return point / density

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
    if not _can_resize_edges() or not _resize_ok or not bounds.grow(_grip).has_point(at):
        return Vector2.ZERO
    if _cut_corner(at):
        return (at - bounds.get_center()).sign()
    var edge := Vector2.ZERO
    # Do not steal the first or last row of actual app pixels.
    if at.x < bounds.position.x + _border: edge.x = -1.
    elif at.x >= bounds.end.x - _border: edge.x = 1.
    # When the title is hidden, keep the actual top border available as a move handle.
    if at.y < bounds.position.y + _border + minf(3., _header) and not (_header == 0. and _on_bar(at)): edge.y = -1.
    elif at.y >= bounds.end.y - _border: edge.y = 1.
    if edge.y and minf(absf(at.x - bounds.position.x), absf(at.x - bounds.end.x)) < 16.:
        edge.x = signf(at.x - bounds.get_center().x)
    if edge.x and minf(absf(at.y - bounds.position.y), absf(at.y - bounds.end.y)) < 16.:
        edge.y = signf(at.y - bounds.get_center().y)
    return edge

# Resolve in local pixels. Changing a Control's default cursor during
# _input would recursively update hover, including on inactive windows.
func _get_cursor_shape(point: Vector2) -> Control.CursorShape:
    var at := point + bounds.position - Vector2.ONE * _grip
    var edge := _edge if _drag else _edge_at(at)
    if edge.x and edge.y: return CURSOR_FDIAGSIZE if edge.x == edge.y else CURSOR_BDIAGSIZE
    if edge.x: return CURSOR_HSIZE
    if edge.y: return CURSOR_VSIZE
    if _drag or _on_bar(at): return CURSOR_MOVE
    return CURSOR_ARROW

func handle(event: InputEventMouse) -> bool:
    var at := event.position * density
    if _drag:
        if event is InputEventMouseMotion:
            _motion(at)
        if event is InputEventMouseButton and event.button_index == _drag_button and not event.pressed:
            _motion(at)
            var live := _wayland_drag()
            if _edge == Vector2.ZERO and _settle_progress < 1.:
                _settle_from.position += bounds.position - _from.position
            _drag = false
            if live: _resize_timer.stop()
            if _edge == Vector2.ZERO:
                var displays = desk.app.companions
                displays.clear_app_drag()
                if _managed() and _moved:
                    var target := _app_drop(at)
                    if not target.is_empty() and displays.move_app(id, target.output, target.at):
                        return true
                if not _grabbing_tile and (_moved or bounds.position != _from.position): centered = false
                if _managed() and _moved:
                    space.drop_title(id, at, _grabbing_tile, _from.position)
                if not centered and not allocated.has_area(): _places[id] = bounds.position
                if _managed() and _moved and not _grabbing_tile and not _locked():
                    space.save_floating(id,bounds.position,_requested if _requested != Vector2i.ZERO else _full)
            elif live and _preview == _from:
                _restore_live_resize()
            elif _preview != _from or (_mac and _mac_sent != Vector2i.ZERO):
                centered = false
                if _managed(): space.unsnap(id)
                allocated = Rect2()
                _restore_float.clear()
                _restore.erase(id)
                _request(_drag_client_size() if live else _client_size(_preview), _preview.position, live)
                if _managed():
                    space.save_floating(id,_places.get(id,bounds.position),_requested if _requested != Vector2i.ZERO else _full)
            _visual.queue_redraw()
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
    _restore_on_drag = _managed() and space.can_restore_drag(id)
    var first := presented_frame()
    _finish_settle()
    _mac_original = _mac_size
    _mac_sent = Vector2i.ZERO
    _mac_next = 0
    _drag = true
    _drag_button = button
    _edge = edge
    _start = at
    _grabbing_tile = _locked()
    _moved = false
    _free_drag = allocated
    _from = first if _restore_on_drag else bounds
    _preview = bounds
    if _wayland_drag():
        _resize_timer.stop()
        _wayland_origin = _requested if _requested != Vector2i.ZERO else _full
        _wayland_inset = _full - source.size
        if _requested == Vector2i.ZERO: _wayland_target = Vector2i.ZERO
        _wayland_next = 0

func _motion(at: Vector2) -> void:
    var delta := (at - _start).round()
    if _restore_on_drag:
        if delta.length_squared() < 9.: return
        # Map the press across the restored frame so the drag keeps its grip.
        var previous := _from
        var anchor := ((_start - _from.position) / _from.size.max(Vector2.ONE)).clamp(Vector2.ZERO,Vector2.ONE)
        var start := _start
        var edge := _edge
        _drag = false
        space.restore_drag(id)
        if edge == Vector2.ZERO: _place(start - bounds.size * anchor)
        begin_drag(start,edge,_drag_button)
        if edge == Vector2.ZERO: settle_from(previous)
    if _edge == Vector2.ZERO:
        if _managed():
            if not _moved and delta.length_squared() < 9.: return
            _moved = true
            var target := _app_drop(at)
            desk.app.companions.preview_app_drag(self, target)
            if target.is_empty(): space.preview_title(id,at,_grabbing_tile)
            else: space.cancel_preview()
        if not _grabbing_tile: _place(_from.position + delta)
        return
    var min_size := Vector2(160., 90.) + _decoration_size()
    var room := _room()
    var first := (_from.position + _edge.min(Vector2.ZERO).abs() * delta).clamp(room.position, _from.end - min_size)
    var last := (_from.end + _edge.max(Vector2.ZERO) * delta).clamp(first + min_size, room.end)
    var frame := Rect2(first, last - first)
    if _wayland_drag():
        if frame == _preview: return
        _preview = frame
        refit(true)
        var delay := _wayland_next - Time.get_ticks_msec()
        if delay <= 0: _flush_live_resize()
        elif _resize_timer.is_stopped(): _resize_timer.start(delay * .001)
        return
    _preview = frame
    if _mac and (_preview != _from or _mac_sent != Vector2i.ZERO):
        _mac_size = _client_size(_preview)
        refit(true)
        var now := Time.get_ticks_msec()
        if now >= _mac_next and _mac_size != _mac_sent:
            _mac_next = now + 50
            _send_size(_mac_size)
    _visual.queue_redraw()

func _app_drop(at: Vector2) -> Dictionary:
    var anchor := ((_start - _from.position) / _from.size.max(Vector2.ONE)).clamp(Vector2.ZERO, Vector2.ONE)
    return desk.app.companions.app_drop_target(get_window(), at / density, anchor, bounds.size / density)

func _wayland_drag() -> bool:
    return _resize_timer != null and _drag and _edge != Vector2.ZERO and not _restore_on_drag

func _drag_client_size() -> Vector2i:
    return Vector2i(content_area(_preview).size) + _wayland_inset

func _flush_live_resize() -> void:
    if not _wayland_drag() or not _resize_ok: return
    var now := Time.get_ticks_msec()
    if now < _wayland_next:
        _resize_timer.start((_wayland_next - now) * .001)
        return
    _resize_timer.stop()
    _wayland_next = now + LIVE_RESIZE_INTERVAL_MS
    _send_size(_drag_client_size(), false, true)

func _restore_live_resize() -> void:
    _resize_timer.stop()
    if _wayland_target != Vector2i.ZERO and _wayland_target != _wayland_origin:
        _send_size(_wayland_origin, true, true)
    refit()

func cancel() -> bool:
    _button_down = false
    hide_edge_actions()
    if not _drag:
        return false
    var live := _wayland_drag()
    _drag = false
    desk.app.companions.clear_app_drag()
    _finish_settle()
    allocated = _free_drag
    if _managed(): space.cancel_preview()
    if _mac and _edge != Vector2.ZERO:
        _mac_size = _mac_original
        if _mac_sent != Vector2i.ZERO: _send_size(_client_size(_from))
        refit()
    if live: _restore_live_resize()
    _place(allocated.position if _restore_on_drag else _from.position)
    _visual.queue_redraw()
    return true

# Programmatic placement uses the same resize requests and per-profile storage
# as an edge drag. The actual app may apply stricter minimum dimensions.
func place_floating(at: Vector2, pixels: Vector2i, animate := false) -> bool:
    if not space or not source.has_area() or _drag or allocated.has_area(): return false
    if pixels != Vector2i.ZERO and (not _resize_ok or not _send_size(pixels)): return false
    centered = false
    var first := presented_frame()
    _places[id] = at
    _place(at)
    if animate: settle_from(first)
    space.save_floating(id,at,_requested if _requested != Vector2i.ZERO else _full)
    return true

func _client_size(frame: Rect2) -> Vector2i:
    return Vector2i(content_area(frame).size) + _full - source.size

func _toggle_size() -> void:
    if _managed():
        space.zoom(id)
        return
    if _restore.has(id):
        var old: Dictionary = _restore[id]
        _restore.erase(id)
        _request(old.pixels, old.at)
    else:
        _restore[id] = {"pixels": _mac_size if _mac_size != Vector2i.ZERO else _full, "at": _restore_position()}
        var room := _room()
        _request(_client_size(room), room.position)

func _request(pixels: Vector2i, at: Vector2, live := false) -> void:
    if not _send_size(pixels, false, live): return
    if _mac: _mac_size = pixels
    if not centered: _places[id] = at
    refit()

func _send_size(pixels: Vector2i, refresh_size := false, live := false) -> bool:
    if _mac:
        if pixels == _mac_sent: return true
        var result: Dictionary = desk.feeds.resize_client(id,pixels)
        if result.has("error"):
            warn(result.error)
            return false
        _mac_sent = pixels
        return true
    if live and pixels == _wayland_target: return true
    if not live: _wayland_target = Vector2i.ZERO
    if refresh_size or pixels != _full or (_requested != Vector2i.ZERO and _requested != pixels):
        var waiting := _requested != Vector2i.ZERO
        var reply: Dictionary = desk.feeds.resize_client(id, pixels)
        if reply.has("error"):
            _restore.erase(id)
            warn(reply.error)
            return false
        _requested = Vector2i(reply.get("width", pixels.x), reply.get("height", pixels.y))
        if live: _wayland_target = _requested
        if _requested == _full and not (live and waiting):
            _requested = Vector2i.ZERO
        _waiting_until = Time.get_ticks_msec() + 1800
        if not space and not _close_dialog.is_valid(): desk.await_resize()
    return true
