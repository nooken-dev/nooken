extends Control
## Orbit input, rig projection and nondestructive draw-over. Reference images
## stay local to this session. The reference camera never follows a live edit.
const Studio := preload("studio.gd")
const Sheet := preload("sheet.gd")
const U := Sheet.U
const BONES := [["Head", "Neck", "Body"], ["Neck", "ArmL", "ForearmL", "HandL"],
    ["Neck", "ArmR", "ForearmR", "HandR"], ["Body", "ThighL", "CalfL", "FootL"],
    ["Body", "ThighR", "CalfR", "FootR"]]
const SIDES := [Color("fff5d2"), Color("42e7bb"), Color("ff965b")]

signal view_changed
signal reset_requested
signal pen_started

var studio := Studio.new()
var draw_over := false
var show_rig := false
var gesture := false
var marks: Array[PackedVector2Array] = []
var reference: Texture2D
var reference_name := ""
var comparison := "Single"
var wipe := .5
var _moving_wipe := false
var _inking := false
var _custom := false


func _ready() -> void:
    size_flags_vertical = SIZE_EXPAND_FILL
    size_flags_horizontal = SIZE_EXPAND_FILL
    mouse_default_cursor_shape = CURSOR_DRAG
    clip_contents = true
    add_child(studio)
    studio.setup()
    resized.connect(fit)
    fit()


func fit() -> void:
    var extent := Vector2(size.x * (.5 if comparison == "Pair" else 1.), size.y)
    studio.size = Vector2i(extent.round()).maxi(2)
    studio.frame_subject()
    queue_redraw()


func pin(title: String) -> bool:
    var still := studio.get_texture().get_image()
    if not still: return false
    reference = ImageTexture.create_from_image(still)
    reference_name = title
    _custom = false
    compare("Pair")
    return true


func open_file(path: String) -> Error:
    var picture := Image.new()
    var error := picture.load(path)
    if error != OK: return error
    if picture.is_empty() or max(picture.get_width(), picture.get_height()) > 8192: return ERR_INVALID_DATA
    reference = ImageTexture.create_from_image(picture)
    reference_name = path.get_file()
    _custom = true
    compare("Pair")
    return OK


func compare(which: String) -> void:
    comparison = which if reference else "Single"
    fit()


func ink(enabled: bool) -> void:
    draw_over = enabled
    _inking = false
    mouse_default_cursor_shape = CURSOR_CROSS if enabled else CURSOR_DRAG


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_LEFT:
            _moving_wipe = event.pressed and comparison == "Wipe" and absf(event.position.x - wipe * size.x) < U.px(U.MD)
            _inking = event.pressed and draw_over and not _moving_wipe
            if _inking:
                pen_started.emit()
                marks.append(PackedVector2Array([event.position / size]))
            elif event.double_click and not _moving_wipe:
                reset_requested.emit()
        if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var factor := 1.105 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1. / 1.105
            studio.magnification = clampf(studio.magnification * pow(factor, event.factor), .25, 12.)
            _moved()
        queue_redraw()
    elif event is InputEventMouseMotion:
        if _moving_wipe:
            wipe = clampf(event.position.x / size.x, .01, .99)
        elif _inking and not marks.is_empty():
            marks[-1].append(event.position / size)
        elif event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE) or event.shift_pressed and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            studio.translate_drag(event.relative)
            view_changed.emit()
        elif event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            studio.orbit.x = wrapf(studio.orbit.x - event.relative.x * .36, -180., 180.)
            studio.orbit.y = clampf(studio.orbit.y + event.relative.y * .31, -85., 85.)
            _moved()
        else:
            mouse_default_cursor_shape = CURSOR_CROSS if draw_over else CURSOR_DRAG
            if comparison == "Wipe" and absf(event.position.x - wipe * size.x) < U.px(U.MD):
                mouse_default_cursor_shape = CURSOR_HSIZE
            return
        queue_redraw()


func _moved() -> void:
    studio.frame_subject()
    view_changed.emit()


func _draw() -> void:
    if not studio.is_inside_tree(): return
    var offset := Vector2(size.x * .5, 0.) if comparison == "Pair" else Vector2.ZERO
    var live := Rect2(offset, size - offset)
    draw_texture_rect(studio.get_texture(), live, false)
    if (show_rig or gesture) and not studio.prop and studio.model:
        _bones(offset)
    if comparison != "Single" and reference:
        var target := Rect2(Vector2.ZERO, live.size)
        var source := Rect2(Vector2.ZERO, reference.get_size())
        var factor := target.size.y / source.size.y
        if _custom: factor = minf(factor, target.size.x / source.size.x)
        if source.size.x * factor > target.size.x:
            var width := target.size.x / factor
            source.position.x += .5 * (source.size.x - width)
            source.size.x = width
        target.size = source.size * factor
        target.position = .5 * (live.size - target.size)
        var line := size.x * (wipe if comparison == "Wipe" else .5)
        if comparison == "Wipe":
            draw_rect(Rect2(Vector2.ZERO, Vector2(line, size.y)), Sheet.LINEN)
            var fraction := clampf((line - target.position.x) / target.size.x, .0, 1.)
            source.size.x *= fraction
            target.size.x *= fraction
        if target.has_area(): draw_texture_rect_region(reference, target, source)
        draw_line(Vector2(line, 0.), Vector2(line, size.y), Sheet.PINE, U.px(U.RULE))
        if comparison == "Wipe":
            var center := Vector2(line, size.y * .5)
            draw_circle(center, U.px(U.MD), Sheet.PINE, true, -1., true)
            for x in [-1., 1.]:
                var p := center + Vector2(x * U.px(U.XXS), 0.)
                draw_line(p - Vector2.DOWN * U.px(U.XS), p + Vector2.DOWN * U.px(U.XS), Sheet.WHITE, U.px(U.FOCUS), true)
        var at := Vector2(U.px(U.XL), U.px(U.XL))
        draw_string(U.font(), at, reference_name, HORIZONTAL_ALIGNMENT_LEFT, line - at.x * 2., U.px(U.CAPTION), Sheet.PINE)
    for mark in marks:
        var points := PackedVector2Array()
        for point in mark: points.append(point * size)
        if points.size() > 1:
            draw_polyline(points, Sheet.RUST, U.px(U.FOCUS), true)
        elif points.size() == 1:
            draw_circle(points[0], U.px(U.FOCUS), Sheet.RUST)


func _bones(offset: Vector2) -> void:
    var points := {}
    var rig := studio.motion.joints()
    for key in rig:
        if not studio.camera.is_position_behind(rig[key]):
            points[key] = offset + studio.camera.unproject_position(rig[key])
    if not points.has("Head") or not points.has("Body"): return
    for i in BONES.size():
        var line := PackedVector2Array()
        for key in BONES[i]:
            if points.has(key): line.append(points[key])
        if line.size() <= 1: continue
        var tint: Color = SIDES[0 if i == 0 else (1 if i % 2 else 2)]
        if show_rig:
            draw_polyline(line, Color(Sheet.TEXT, .65), U.px(U.XS), true)
            draw_polyline(line, tint, U.px(U.FOCUS), true)
            for joint in line:
                draw_circle(joint, U.px(U.XS), Sheet.TEXT, true, -1., true)
                draw_circle(joint, U.px(U.SNUG) * .5, tint, true, -1., true)
        if gesture and i > 0:
            if i > 2: line.insert(0, points.Head)
            _flow(line, tint)


func _flow(points: PackedVector2Array, pigment: Color) -> void:
    # Interpolate through each projected joint to reveal breaks in the arc.
    var curve := PackedVector2Array()
    for i in points.size() - 1:
        for step in 12:
            curve.append(points[i].cubic_interpolate(points[i + 1], points[maxi(0, i - 1)],
                points[mini(points.size() - 1, i + 2)], step / 12.))
    curve.append(points[-1])
    draw_polyline(curve, Color(Sheet.TEXT, .56), U.px(U.XS), true)
    draw_polyline(curve, pigment, U.px(U.FOCUS), true)
