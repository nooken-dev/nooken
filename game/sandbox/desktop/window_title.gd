extends Control
## The frame supplies a physical-pixel strip. Keep every gesture on that strip
## at full height, even when the caption or an oversized symbol has to shrink.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

var caption: Label
var _icon: TextureRect
var _device: Button
var _minimize: Button
var _maximize: Button
var _actions: Array[Button] = []


func setup(frame) -> void:
    name = "TitleBar"
    clip_contents = true
    set_notify_transform(true)
    mouse_filter = MOUSE_FILTER_STOP
    mouse_default_cursor_shape = CURSOR_MOVE
    _icon = U.texture(self, null, 0.)
    _icon.name = "AppIcon"
    U.bind_icon(_icon, Enamel.app_icon.bind(frame.kind, &"sandbox.selected"))
    caption = U.trim(U.txt(self, "", U.SMALL, &"sandbox.bar_dim"))
    U.interface_text(caption)
    caption.name = "Caption"
    caption.max_lines_visible = 1
    if frame.slot >= 0:
        _device = _action("ShowOnDevice", L10n.text("Show on device"), "location", frame.desk.show_in_world.bind(frame.id))
        _device.hide()
    _minimize = _action("Minimize", L10n.text("Minimize"), "sandbox_minimize", frame.desk.minimize.bind(frame.id))
    _maximize = _action("Maximize", L10n.text("Maximize"), "sandbox_maximize", frame.desk.maximize.bind(frame.id))
    _action("Close", L10n.text("Close"), "sandbox_close", frame.desk.close_window.bind(frame.id))


func _action(key: String, label: String, symbol: String, action: Callable) -> Button:
    var button := U.button(self, "", action, U.CLEAR, &"sandbox.bar_dim", symbol, 0, 0, U.R_CHIP)
    button.name = key
    button.tooltip_text = label
    button.accessibility_name = label
    _actions.append(button)
    # At 18 px the artwork uses an exact quarter of the Ink raster. Sample
    # full pixel coverage so the diagonals stay smooth next to the square.
    button.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    var hover: Variant = &"sandbox.bar_hover"
    if key == "Close": hover = U.blend(hover, &"sandbox.close_hover", .55)
    for state in U.BUTTON_STATES:
        var ink := &"sandbox.selected"
        var face: StyleBoxFlat
        if state == &"focus":
            face = U.focus_ring(U.R_CHIP, &"sandbox.hover", U.FOCUS, true)
        else:
            var fill: Variant = &"sandbox.bar_active"
            if state == &"normal":
                ink = &"sandbox.bar_dim"
                fill = U.alpha(hover, 0.)
            elif state == &"hover":
                ink = &"sandbox.chrome_text"
                fill = hover
            face = U.plate(fill, U.R_CHIP, 0, 0, 0, U.CLEAR, 0, true, "", state)
        button.add_theme_stylebox_override(state, face)
        U.font_color(button, ink, StringName("icon_" + state + "_color"))
    return button


func set_device(available: bool) -> void:
    if _device: _device.visible = available


func present(minimize: bool, maximize: bool, maximized: bool, style: Dictionary) -> void:
    if _minimize.visible != minimize or _maximize.visible != maximize:
        _minimize.visible = minimize
        _maximize.visible = maximize
        arrange(style)
    var label := L10n.text("Restore") if maximized else L10n.text("Maximize")
    if _maximize.accessibility_name != label:
        _maximize.tooltip_text = label
        _maximize.accessibility_name = label
        var symbol := "sandbox_restore" if maximized else "sandbox_maximize"
        _maximize.set_meta(&"button_symbol", symbol)
        # Replace only the mask. Keep the state colors, focus and hit area.
        U.bind_appearance(_maximize, ^"icon", U.Ink.line.bind(symbol, Color.WHITE))


func refresh(style: Dictionary, native: bool) -> void:
    caption.horizontal_alignment = ["left", "center", "right"].find(style.title_alignment)
    if native: caption.add_theme_font_size_override("font_size", style.title_text_px)
    # Keep the face inside the frame and the click target edge to edge.
    var inset := U.px(U.XXS)
    for button in _actions:
        for state in U.BUTTON_STATES:
            var face := button.get_theme_stylebox(state) as StyleBoxFlat
            face.set_expand_margin_all(-inset)


func arrange(style: Dictionary) -> void:
    var count := 0
    for button in _actions:
        if button.visible: count += 1
    var leading: bool = style.action_side == "leading"
    var gap := U.px(U.SM)
    var inset := U.px(U.XS)
    var art := minf(U.px(U.ICON_MD), maxf(0., size.y - inset))
    # The icon passes presses through to the draggable strip. Reserve its
    # width first, sharing space evenly with the actions in tiny dialogs.
    var drag := minf(inset + art, size.x / (count + 1))
    var width := minf(roundf(style.button_width_px), floorf((size.x - drag) / count))
    var action_width := count * width
    var x := size.x - action_width if not leading else action_width
    var glyph := maxi(1, mini(style.button_icon_px, int(minf(width, size.y)) - inset))
    for button in _actions:
        if not button.visible: continue
        if leading: x -= width
        button.position = Vector2(x, 0.)
        button.size = Vector2(width, size.y)
        if button.get_theme_constant("icon_max_width") != glyph:
            button.add_theme_constant_override("icon_max_width", glyph)
        if not leading: x += width
    var start := action_width if leading else 0.
    var room := size.x - action_width
    _icon.visible = room >= inset + art
    if _icon.visible:
        _icon.position = Vector2(start + inset, roundf((size.y - art) * .5))
        _icon.size = Vector2.ONE * art
        start += inset + art
        room -= inset + art
    caption.visible = room >= gap * 2 + U.px(U.ICON_XS)
    if caption.visible:
        var unit := minf(1., size.y / maxf(1., caption.get_minimum_size().y))
        caption.position = Vector2(start + gap, 0.)
        caption.scale = Vector2.ONE * unit
        caption.size = Vector2(room - gap * 2, size.y) / unit
    _sync_focus()


func _notification(what: int) -> void:
    if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_VISIBILITY_CHANGED:
        if is_visible_in_tree(): _sync_focus()


func _sync_focus() -> void:
    # Niri can leave one end of a window offscreen. A clipped button still
    # counts as visible to Godot's Tab traversal until we exclude it.
    var clip := get_parent_control()
    while clip and not clip.clip_contents: clip = clip.get_parent_control()
    var area := clip.get_global_rect() if clip else Rect2()
    for button in _actions:
        var outside := clip != null and not area.intersects(button.get_global_rect())
        button.focus_mode = FOCUS_NONE if outside else FOCUS_ALL


func _get_tooltip(_at: Vector2) -> String:
    if not caption.visible: return caption.text
    var font := caption.get_theme_font("font")
    var pixels := caption.get_theme_font_size("font_size")
    var width := font.get_string_size(caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
    return caption.text if width > caption.size.x else ""
