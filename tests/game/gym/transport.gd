extends RefCounted
## Camera strip and 60 Hz transport. Both the timeline and the reference cards
## seek absolute samples, including on a backwards step.
const Sheet := preload("sheet.gd")
const U := Sheet.U
const Studio := preload("studio.gd")
const GLASS := [24, 35, 50, 65, 85, 105, 135]
const SPEED := [.125, .25, .5, 1., 1.5, 2.]

var desk
var sheet: Sheet
var studio: Studio

var rack := VBoxContainer.new()
var _play: Button
var _loop: Button
var _spin: Button
var _ortho: Button
var _lens: OptionButton
var _zoom: HSlider
var _stamp: Label
var _rail: HSlider
var _marks: Control
var _views := {}


func setup(workbench) -> void:
    desk = workbench
    sheet = desk.sheet
    studio = desk.studio
    desk.stage.add_child(rack)
    U.separation(rack, U.SM)


func build() -> void:
    desk._clear(rack)
    _views.clear()
    var float_bar := U.center(rack)
    var line := U.row(U.pad(sheet.panel(float_bar), U.XS, U.XS), U.XXS)
    for title: String in desk.CAMERAS:
        var preset: Vector2 = desk.CAMERAS[title]
        _views[title] = sheet.button(line, title, desk.camera_at.bind(preset))
    _spin = sheet.button(line, "", _spinning, "turn_axis", "Orbit the model")
    U.gap(line, U.XS)
    if not sheet.compact: sheet.label(line, "Lens", U.CAPTION, Sheet.MUTED)
    var names := GLASS.map(func(mm): return "%d mm" % mm)
    _lens = sheet.picker(line, "Camera focal length", names, GLASS.find(int(studio.lens)), _set_lens, true)
    _lens.custom_minimum_size.x = U.px(U.TOGGLE)
    _zoom = sheet.range_control(line, "Zoom", -2., log(12.) / log(2.), .01, .0, _set_zoom)
    _zoom.custom_minimum_size.x = U.px(U.SHORT if sheet.compact else U.NORMAL)
    _ortho = sheet.button(line, "Ortho", _projection, "", "Toggle orthographic projection")
    sheet.button(line, "", desk.reset_camera, "full", "Frame subject  ·  F")
    var row := U.row(rack, 0, BoxContainer.ALIGNMENT_CENTER)
    var frame := sheet.panel(row, true)
    var width: float = desk.size.x - desk._sidebar.custom_minimum_size.x - 2 * U.px(U.XL)
    frame.custom_minimum_size.x = minf(width, clampf(width * .82, 704., 1120.))
    var inset := U.pad(frame, U.MD if sheet.compact else U.XL, U.XS if sheet.compact else U.MD)
    var tray := U.col(inset, 0)
    var bar := U.row(tray, U.XS if sheet.compact else U.SM)
    _play = sheet.button(bar, "", desk.play, "play", "Play  ·  Space", "round")
    _play.custom_minimum_size = Vector2.ONE * U.px(U.COMPACT if sheet.compact else U.LARGE)
    _play.add_theme_constant_override("icon_max_width", U.px(U.ICON_MD))
    _play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var labels: Array = desk.takes.map(func(t): return t.label)
    var menu := sheet.picker(bar, "Animation", labels, desk.takes.find(desk.clip), _select, true)
    menu.add_theme_font_size_override("font_size", U.px(U.CAPTION if sheet.compact else U.SMALL))
    menu.add_theme_font_override("font", U.font(U.HEAVY))
    sheet.button(bar, "", _step.bind(-1), "previous", "Previous frame  ·  ←")
    sheet.button(bar, "", _step.bind(1), "next", "Next frame  ·  →")
    _loop = sheet.button(bar, "", _looping, "repeat", "Loop playback")
    var speeds := SPEED.map(func(s): return str(s) + "×")
    var rate := sheet.picker(bar, "Playback speed", speeds, SPEED.find(desk.speed), _speed, true)
    rate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    rate.custom_minimum_size.x = U.px(U.TOGGLE)
    _stamp = sheet.label(bar, "", U.MICRO if sheet.compact else U.CAPTION, Sheet.TEXT, sheet.mono)
    _rail = sheet.range_control(tray, "Frame", 0., desk.clip.frames - 1., 1., desk.tick, _seek, true)
    _marks = Control.new()
    _marks.custom_minimum_size.y = U.px(U.ICON_MD)
    _marks.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    _marks.draw.connect(_draw)
    _marks.gui_input.connect(_jump)
    tray.add_child(_marks)
    reflect()


func reflect() -> void:
    if not is_instance_valid(_play) or not _play.is_inside_tree(): return
    var glyph := "pause" if desk.running else "play"
    if _play.get_meta(&"symbol") != glyph:
        _play.set_meta(&"symbol", glyph)
        _play.tooltip_text = ("Pause" if desk.running else "Play") + "  ·  Space"
        _play.accessibility_name = _play.tooltip_text
        sheet.paint(_play)
    _stamp.text = "F%03d  ·  %4.2f s" % [desk.tick, desk.tick / desk.RATE]
    _rail.set_value_no_signal(desk.tick)
    _zoom.set_value_no_signal(log(studio.magnification) / log(2.))
    _lens.select(GLASS.find(int(studio.lens)))
    _lens.disabled = studio.orthographic
    _state(_ortho, studio.orthographic)
    _state(_spin, desk.spin)
    _state(_loop, desk.loop)
    for title: String in _views:
        var angle: Vector2 = desk.CAMERAS[title]
        _state(_views[title], absf(wrapf(studio.orbit.x - angle.x, -180., 180.)) < .1)
    _marks.queue_redraw()


func _state(node: Button, active: bool) -> void:
    if node.get_meta(&"lit", false) == active: return
    node.set_meta(&"lit", active)
    sheet.paint(node, active)


func _projection() -> void:
    studio.orthographic = not studio.orthographic
    _update()


func _spinning() -> void:
    desk.spin = not desk.spin
    if desk.spin and desk.clip.id == "turn": desk.stop()
    if not desk.spin: desk._dragging()
    reflect()


func _set_lens(i: int) -> void:
    studio.lens = GLASS[i]
    _update()


func _set_zoom(value: float) -> void:
    studio.magnification = pow(2., value)
    _update()


func _update() -> void:
    studio.frame_subject()
    desk.canvas.queue_redraw()
    reflect()


func _step(delta: int) -> void:
    desk.seek(desk.tick + delta)


func _looping() -> void:
    desk.loop = not desk.loop
    reflect()


func _speed(i: int) -> void:
    desk.speed = SPEED[i]


func _select(i: int) -> void:
    desk.choose(desk.takes[i].id, 0 if desk.running else -1, desk.running)


func _seek(value: float) -> void:
    desk.seek(roundi(value))


func marker(direction: int) -> void:
    var keys: Array = desk.clip.markers.keys()
    if direction < 0: keys.reverse()
    for key: int in keys:
        if (key - desk.tick) * direction > 0:
            desk.seek(key)
            return
    if keys: desk.seek(keys[0])


func _x(frame: int) -> float:
    var edge := U.px(U.SM)
    return edge + (_marks.size.x - edge * 2.) * frame / (desk.clip.frames - 1.)


func _jump(e: InputEvent) -> void:
    if not e is InputEventMouseButton or not e.pressed or e.button_index != MOUSE_BUTTON_LEFT: return
    var closest := 0
    var distance := INF
    for frame: int in desk.clip.markers:
        var d := absf(_x(frame) - e.position.x)
        if d < distance:
            distance = d
            closest = frame
    desk.seek(closest)


func _draw() -> void:
    var font := U.font(U.STRONG)
    var px := U.px(U.MICRO)
    var latest := -1
    for frame: int in desk.clip.markers:
        if frame <= desk.tick: latest = frame
    var last := -1.
    for frame: int in desk.clip.markers:
        var words: String = desk.clip.markers[frame]
        var x := _x(frame)
        var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
        var start := clampf(x - width * .5, .0, _marks.size.x - width)
        var ink := Sheet.RUST if frame == latest else Sheet.MUTED
        _marks.draw_line(Vector2(x, 0.), Vector2(x, U.px(U.XS)), ink, U.px(U.RULE))
        if start > last:
            _marks.draw_string(font, Vector2(start, _marks.size.y - U.px(U.XXS)), words,
                HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)
            last = start + width + U.px(U.SM)
