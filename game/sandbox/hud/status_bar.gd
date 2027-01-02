extends RefCounted
## The HUD owns the status controls so the keyboard can
## move directly between workspaces, applications and the action shortcuts.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")

var height := 0.
var _hud: Control
var _request: Callable
var _workspace_hint: Callable
var _shortcut_hint: Callable
var _surface: Panel
var _spaces: Array[Button] = []
var _tabs: Array[Button] = []
var _overflow: Button
var _system: Button
var _clock: Button
var _help: Button
var _symbols: Array[String] = []
var _unit := 1.
var _side := 0.


func setup(hud: Control, request: Callable, refresh_clock: Callable,
        workspace_hint: Callable, shortcut_hint: Callable) -> void:
    _hud = hud
    _request = request
    _workspace_hint = workspace_hint
    _shortcut_hint = shortcut_hint
    _surface = U.panel(hud, &"sandbox.ink", 0)
    Enamel.panel(_surface, Enamel.Face.BAR)
    _surface.name = "StatusBar"
    _surface.mouse_filter = Control.MOUSE_FILTER_STOP
    _overflow = _button("StatusOverflow", "windows")
    _system = _button("System", "system", true)
    _system.draw.connect(_draw_system)
    _clock = _button("Clock", "clock", true)
    _clock.draw.connect(_draw_divider.bind(_clock))
    _help = _button("Help", "help")
    U.glyph_icon(_help, "help", &"sandbox.chrome_text")
    var timer := Timer.new()
    _surface.add_child(timer)
    timer.ignore_time_scale = true
    timer.timeout.connect(refresh_clock)
    timer.start(1.)


func add_workspaces(count: int) -> void:
    for i in range(1, count + 1):
        var space := _button("StatusWorkspace%d" % i, "workspace:%d" % i, true)
        space.text = str(i)
        space.draw.connect(_draw_marker.bind(space))
        _hud.move_child(space, _overflow.get_index())
        _spaces.append(space)


func set_time(value: String) -> void:
    if _clock and _clock.text != value:
        _clock.text = value
        _clock.accessibility_description = value


func _button(name: String, action: String, toggle := false) -> Button:
    var workspace := action.begins_with("workspace:")
    var inset: Variant = U.MD if action.is_empty() else 0
    var button := U.button(_hud, "", Callable(), U.CLEAR, &"sandbox.chrome_text",
        "", U.MINI, inset, 0, U.BODY)
    Enamel.typeface(button)
    U.type_size(button, U.CAPTION)
    button.name = name
    button.toggle_mode = toggle
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.add_theme_stylebox_override("focus", Enamel.Box.new(Enamel.Face.FOCUS))
    var hover := U.plate(&"sandbox.bar_hover", 0, inset)
    var pressed := Enamel.Box.new(Enamel.Face.TAB, inset)
    button.add_theme_stylebox_override("hover", hover)
    button.add_theme_stylebox_override("pressed", pressed)
    button.add_theme_stylebox_override("hover_pressed", pressed)
    if workspace: U.font_color(button, &"sandbox.bar_dim")
    U.font_color(button, &"sandbox.selected", &"font_pressed_color")
    U.font_color(button, &"sandbox.selected", &"font_hover_pressed_color")
    U.icon_width(button, U.ICON_SM)
    button.set_meta(&"action", action)
    button.pressed.connect(_activate.bind(button))
    return button


func _activate(button: Button) -> void:
    # Let the desktop decide what becomes selected, including a second
    # click on an already active workspace or an app that failed to focus.
    if button.toggle_mode: button.set_pressed_no_signal(not button.button_pressed)
    _request.call(button.get_meta(&"action"))


func _place(button: Button, x: float, width: float) -> void:
    # Shape text at the target resolution. Scaling a rendered control blurs
    # the clock and tab titles on large screens. Round adjacent edges once.
    if _unit != button.get_meta(&"bar_scale", 1.) or _unit > 1.:
        button.set_meta(&"bar_scale", _unit)
        var token := U.CAPTION
        U.type_size(button, token if _unit == 1. else U.metric(token) * _unit)
        U.icon_width(button, U.ICON_SM if _unit == 1. else U.metric(U.ICON_SM) * _unit)
        U.separation(button, U.SM if _unit == 1. else U.metric(U.SM) * _unit, &"h_separation")
        if button.has_meta(&"window_id"):
            for state in ["normal", "hover", "pressed", "hover_pressed"]:
                var face := button.get_theme_stylebox(state)
                face.content_margin_left = roundf(U.px(U.MD) * _unit)
                face.content_margin_right = face.content_margin_left
    var left := roundf(x * _unit)
    button.position = Vector2(left, 0.)
    button.size = Vector2(roundf((x + width) * _unit) - left, height)
    button.queue_redraw()


func update(state: Dictionary) -> void:
    var viewport := _hud.size
    _side = U.px(U.SANDBOX_STATUS_COMPACT if Enamel.compact(viewport) else U.SANDBOX_STATUS)
    _side = maxf(_side, Enamel.font().get_height(U.px(U.CAPTION)) + U.px(U.XS))
    height = roundf(_side * maxf(1., minf(viewport.x / 1920., viewport.y / 1080.)))
    _unit = height / _side
    _surface.size = Vector2(viewport.x, height)
    var open: Array = []
    var occupied := {}
    for entry: Dictionary in state.entries:
        occupied[entry.workspace] = true
        if entry.workspace == state.workspace: open.append(entry)
    var x := float(U.px(U.XS))
    var bar_width := viewport.x / _unit - x
    # Reserve the clock, system, help and overflow before shrinking workspace tabs.
    var room := maxf(0., bar_width - x - _side * 5.)
    var space_width := minf(_side, maxf(U.px(U.ICON_SM), room / maxi(1, _spaces.size())))
    for i in _spaces.size():
        var space := _spaces[i]
        var active: bool = state.workspace == i + 1
        space.set_pressed_no_signal(active)
        space.set_meta(&"occupied", occupied.has(i + 1))
        space.accessibility_name = L10n.text("Workspace %d") % (i + 1)
        space.tooltip_text = _workspace_hint.call(i + 1)
        space.accessibility_description = space.tooltip_text
        _place(space, x, space_width)
        x += space_width
    var edge := _right(state.system, bar_width, x)
    _system.set_pressed_no_signal(state.panel in ["system", "sound", "power", "wifi", "bluetooth"])
    _clock.set_pressed_no_signal(state.panel == "clock")
    var pad := U.px(U.SM)
    _applications(open, state.active, x + pad, edge - x - pad * 2.)


func _right(system: Dictionary, width: float, occupied: float) -> float:
    _help.accessibility_name = L10n.text("Help")
    _help.tooltip_text = L10n.text("Show controls") + "  ·  F1"
    _clock.accessibility_name = L10n.text("Clock")
    _clock.tooltip_text = _shortcut_hint.call(_clock.accessibility_name, ["clock"])
    _system.accessibility_name = L10n.text("System")
    _system.tooltip_text = _shortcut_hint.call(_system.accessibility_name, ["system_panel"])
    _system.accessibility_description = _system.tooltip_text
    _symbols.clear()
    if system.get("windows", false) or system.has("wifi"):
        _symbols.append("wifi" if system.get("wifi", true) else "wifi_off")
    if system.get("windows", false) or system.has("volume"):
        _symbols.append("mute" if system.get("muted", false) or system.get("volume", 1) == 0 else "volume")
    if system.get("battery", -1) >= 0:
        var level: int = system.battery
        _symbols.append("battery_charging" if system.get("charging", false) else
            "battery_low" if level < 20 else "battery_half" if level < 70 else "battery")
    _symbols.append("sliders")
    var x := width - _side
    _place(_help, x, _side)
    var digits := Enamel.font().get_string_size("00:00", HORIZONTAL_ALIGNMENT_LEFT, -1, U.px(U.CAPTION))
    var time_width := maxf(_side, digits.x + U.px(U.LG))
    x -= time_width
    _place(_clock, x, time_width)
    var step := U.px(U.ICON_SM) + U.px(U.SM)
    while _symbols.size() > 1 and x - occupied < _side * 3. + step * (_symbols.size() - 1):
        _symbols.pop_front()
    var tools := _side + step * (_symbols.size() - 1)
    _place(_system, x - tools, tools)
    return x - tools


func _applications(open: Array, active: String, x: float, available: float) -> void:
    # Keep the current app in view even when the remaining tabs overflow.
    var count := open.size()
    var more := count * U.px(U.SHORT) > available
    if more:
        count = maxi(0, floori((available - _side) / U.px(U.SHORT)))
        for i in range(count, open.size()):
            if count > 0 and open[i].id == active: open[count - 1] = open[i]
    var limit := minf(U.px(U.PICKER), floorf((available - (_side if more else 0.)) / maxi(1, count)))
    while _tabs.size() < count:
        var tab := _button("StatusApp%d" % _tabs.size(), "", true)
        tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
        tab.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
        if _tabs.is_empty(): tab.draw.connect(_draw_divider.bind(tab))
        _hud.move_child(tab, _overflow.get_index())
        _tabs.append(tab)
    for i in _tabs.size():
        var tab := _tabs[i]
        tab.visible = i < count
        if not tab.visible: continue
        var entry: Dictionary = open[i]
        var selected: bool = entry.id == active and not entry.minimized
        tab.set_pressed_no_signal(selected)
        tab.set_meta(&"window_id", entry.id)
        tab.set_meta(&"action", "focus:" + entry.id)
        tab.text = entry.title
        tab.tooltip_text = entry.title
        tab.accessibility_name = entry.title
        var ink := &"sandbox.bar_dim" if entry.minimized else &"sandbox.chrome_text"
        U.font_color(tab, ink)
        U.bind_icon(tab, Enamel.app_icon.bind(entry.kind, &"sandbox.selected" if selected else ink))
        var px := roundi(U.px(U.CAPTION) * _unit)
        var span := Enamel.font().get_string_size(tab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
        span += 2. * roundf(U.px(U.MD) * _unit) + roundf(U.px(U.ICON_SM) * _unit) + roundf(U.px(U.SM) * _unit)
        var width := minf(limit, ceilf(span / _unit))
        _place(tab, x, width)
        x += width
    _overflow.visible = more and available >= _side
    if _overflow.visible:
        _overflow.text = "+%d" % (open.size() - count)
        _overflow.accessibility_name = L10n.text("Windows")
        _overflow.tooltip_text = _shortcut_hint.call(L10n.text("Show windows and workspaces"),
            ["screens", "desktop_screens"], _hud.slot_hint("windows"))
        _place(_overflow, x, _side)


func _draw_divider(button: Button) -> void:
    var inset := roundf(height * .3)
    button.draw_rect(Rect2(0., inset, U.px(U.RULE), height - inset * 2.), U.color(&"sandbox.bar_rule"))


func _draw_marker(space: Button) -> void:
    if space.get_meta(&"occupied", false):
        var corner := U.px(U.SNUG) * _unit
        space.draw_circle(Vector2(space.size.x - corner, corner), U.px(U.RULE) * 1.5 * _unit,
            U.color(&"sandbox.selected"), true, -1., true)


func _draw_system() -> void:
    var extent := roundf(U.px(U.ICON_SM) * _unit)
    var x := (height - extent) * .5
    var color := &"sandbox.selected" if _system.button_pressed else &"sandbox.chrome_text"
    for symbol in _symbols:
        var rect := Rect2(x, (height - extent) * .5, extent, extent)
        _system.draw_texture_rect(U.glyph_texture(symbol, color), rect, false)
        x += extent + roundf(U.px(U.SM) * _unit)
