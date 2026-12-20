extends Control
## The hit strip belongs to the column and never consumes space inside a card.
const U := preload("res://ui/paint.gd")
var _column
var _limit := 0
var _drag := false
var _start := 0.
var _original := 0
var _readout: Label
var _hover := Vector2.ZERO
var _target := Vector2.ZERO
var _tween: Tween


func setup(column) -> void:
    name = "WidgetWidthHandle"
    _column = column
    focus_mode = Control.FOCUS_ALL
    mouse_default_cursor_shape = Control.CURSOR_HSIZE
    accessibility_description = "Drag to resize. Double-click to restore the default width."
    mouse_entered.connect(update_hover,CONNECT_DEFERRED)
    mouse_exited.connect(update_hover,CONNECT_DEFERRED)
    focus_entered.connect(update_hover,CONNECT_DEFERRED)
    focus_exited.connect(update_hover,CONNECT_DEFERRED)
    visibility_changed.connect(_cancel_if_hidden)
    get_window().focus_exited.connect(_cancel_drag)
    U.watch_draw(self)
    _readout = U.txt(self, "", U.SMALL, U.KEYCAP, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    _readout.add_theme_stylebox_override("normal", U.plate(U.FRAME_RIM, U.R_SMALL, U.MD, U.SM))
    _readout.z_index = 2
    _readout.hide()


func fit(maximum: int) -> void:
    _limit = maximum
    visible = maximum > _column.WIDTH_LIMITS.x and not U.Config.prefers_file(_column.PREFERENCES, "width_px")
    size = Vector2(U.px(U.ICON_MD), _column.size.y)
    position = Vector2(_column.size.x, 0.)
    accessibility_name = "Widget width, %d pixels. Use Left or Right to resize." % _column.actual_width
    _readout.text = "%d px" % _column.actual_width
    _readout.reset_size()
    # Keep the value above the stack, on the outside of the drag strip.
    # When a viewport edge is close, use the free side of the column.
    var gap := U.px(U.SM)
    var bounds := get_viewport_rect().grow(-gap)
    var at := global_position + Vector2(size.x+gap,-_readout.size.y-gap)
    if at.x+_readout.size.x > bounds.end.x:
        at.x = global_position.x-_readout.size.x-gap
    _readout.global_position = at.clamp(bounds.position,bounds.end-_readout.size).round()
    queue_redraw()


func _cancel_if_hidden() -> void:
    if not is_visible_in_tree(): _cancel_drag()


func _cancel_drag() -> void:
    if _drag: _finish(true)


func _finish(cancel: bool) -> void:
    _drag = false
    _readout.hide()
    release_focus()
    _column.set_width(_original if cancel else _column.actual_width, not cancel)
    update_hover()


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        if event.pressed and event.double_click:
            release_focus()
            _column.set_width(_column.DEFAULT_WIDTH)
        elif event.pressed:
            grab_focus()
            _drag = true
            _original = _column.width_px
            _start = event.position.x
            _readout.show()
        elif _drag:
            _finish(false)
        update_hover()
        accept_event()
    elif event is InputEventMouseMotion and _drag:
        if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            _finish(false)
            return
        var width := roundi(position.x + event.position.x - _start)
        _column.set_width(mini(width, _limit), false)
        accept_event()


func _input(event: InputEvent) -> void:
    # The island also uses Home to reset the camera. A focused edge gets
    # the resize keys before the world handles them.
    if not has_focus() or not event is InputEventKey or not event.pressed: return
    if event.alt_pressed or event.ctrl_pressed or event.meta_pressed: return
    var step := U.px(U.SECTION if event.shift_pressed else U.SM)
    var width: int = _column.actual_width
    match event.keycode:
        KEY_LEFT, KEY_DOWN: width -= step
        KEY_RIGHT, KEY_UP: width += step
        KEY_HOME: width = _column.WIDTH_LIMITS.x
        KEY_END: width = _limit
        KEY_ESCAPE:
            if _drag: _finish(true)
            else: release_focus()
            get_viewport().set_input_as_handled()
            return
        _: return
    _column.set_width(mini(width, _limit))
    get_viewport().set_input_as_handled()


func update_hover() -> void:
    if not is_inside_tree(): return
    var over := get_viewport().gui_get_hovered_control()
    var active := _drag or has_focus()
    _readout.visible = active
    var show_edge: bool = _column._dragged.is_empty() and (active or (over and _column.is_ancestor_of(over)))
    var target := Vector2(1. if active else 0.,1. if show_edge else 0.)
    if _target == target: return
    _target = target
    if _tween: _tween.kill()
    _tween = U.motion(self,_set_hover,_hover,target,.12,U.QUINT)


func _set_hover(value: Vector2) -> void:
    _hover = value
    self_modulate.a = value.y
    queue_redraw()


func _draw() -> void:
    if _hover.y <= 0.: return
    var height := lerpf(minf(U.px(U.HERO),size.y),size.y - U.px(U.MD),_hover.x)
    var thickness := U.px(U.SNUG)
    var bar := Rect2((size - Vector2(thickness, height)) * .5, Vector2(thickness, height))
    draw_style_box(U.plate(U.SUN if _hover.x > .5 else &"hud_widgets.ink", U.R_TRACK, 0, 0,
        0, U.NIGHT, U.RULE, false), bar)
