extends Control
## A read-only glance at the paired printer, using the existing status poll.
const U := preload("res://ui/paint.gd")
const Reading := preload("res://plugins/snapmaker/reading.gd")
const Status := preload("res://plugins/snapmaker/status.gd")
const Diagram := preload("res://plugins/snapmaker/printer_diagram.gd")
const SURFACE := &"plugins.puffin.snapmaker.widget_surface"
const EDGE := &"plugins.puffin.snapmaker.widget_edge"
const INK := &"plugins.puffin.snapmaker.widget_ink"
const MUTED := &"plugins.puffin.snapmaker.widget_muted"
const PRINTING := &"plugins.puffin.snapmaker.widget_progress"
const PAUSED := &"plugins.puffin.snapmaker.widget_paused"
const TROUBLE := &"plugins.puffin.snapmaker.widget_error"
const TRACK := &"plugins.puffin.snapmaker.widget_track"
const ILLUSTRATION_WIDTH := .43

var _app
var _status: Status
var _card: Button
var _body: VBoxContainer
var _job := BoxContainer.new()
var _diagram := Diagram.new()
var _progress: Label
var _title: Label
var _printer_name := ""
var _state: Label
var _slots := Control.new()
var _marker := Node2D.new()
var _camera: Button
var _snapshot: Reading
var _uid := ""
var _show_controls := true


func attach(app, status: Status) -> Button:
    _app = app
    _status = status
    _card = app.ui.widgets.create_card("printer", "Printer", _open)
    _card.name = "PrinterWidget"
    U.min_width(_card, U.WIDGET_ILLUSTRATED_WIDTH)
    U.style_button(_card, SURFACE, INK, U.R_GROUP, 0, EDGE)
    _card.add_child(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    U.fill(self)
    _diagram.name = "PrinterDiagram"
    add_child(_diagram)
    U.fill(_diagram)
    _diagram.anchor_right = 0.
    U.bind_appearance(_diagram, ^"offset_left", U.px.bind(U.XS))

    _body = U.col(self, U.SM)
    U.fill(_body)
    _body.anchor_left = ILLUSTRATION_WIDTH
    _body.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    U.inset_x(_body, U.XXS, U.LG)
    _body.item_rect_changed.connect(_fit_artwork)
    _build_header()

    _body.add_child(_job)
    U.separation(_job, U.SM)
    U.stretch(_job, true)
    var details := U.col(_job, U.SM, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(details, true)
    _state = U.txt(details, "", U.LEAD, MUTED, U.HEAVY)
    _state.name = "PrinterWidgetState"
    _build_slots(details)
    _progress = U.txt(_job, "", U.LEAD, INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    _progress.name = "PrinterWidgetProgress"
    _progress.size_flags_vertical = U.MID
    _progress.draw.connect(_draw_progress)
    U.watch_draw(_progress)

    _body.minimum_size_changed.connect(_fit_card, CONNECT_DEFERRED)
    resized.connect(_fit_progress)
    U.watch_palette(self, _fit_card)
    _fit_card()
    _app.applied_settings.connect(_motion)
    U.Config.watch(self, ["preferences.display", "profile", "ui.motion"], _motion)
    _motion()
    _status.updated.connect(_refresh)
    _refresh()
    return _card


func _build_header() -> void:
    var heading := U.row(_body, U.XS)
    _title = U.trim(U.txt(heading, "", U.SMALL, INK, U.STRONG))
    _title.name = "PrinterWidgetTitle"
    _title.resized.connect(_fit_title)
    _camera = U.round_btn(heading, "video_camera", "View printer camera", _open_camera, U.DENSE, EDGE, INK)
    _camera.name = "PrinterWidgetCamera"
    U.icon_width(_camera, U.ICON_MD)
    _camera.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
    _camera.mouse_filter = Control.MOUSE_FILTER_STOP
    _app.ui.widgets._accept_drops(_camera)
    var grip := _card.get_node("WidgetGrip") as Button
    var room := U.gap(heading, U.MINI)
    room.visible = grip.visible
    grip.visibility_changed.connect(func(): room.visible = grip.visible)


func _motion() -> void:
    _diagram.set_motion(U.Config.preferred(_app.db.settings, "preferences.display", "reduced_motion", false))


func show_controls(show: bool) -> void:
    _show_controls = show
    _app.ui._reveal(_card, show and not _uid.is_empty())


func _refresh() -> void:
    var chosen := {}
    var priority := -1
    # Follow a running print even when a different printer was paired first.
    for record: Dictionary in _status.links.items("printer"):
        var reading: Reading = _status.readings.get(record.id, _status.empty)
        var rank := 2 if reading.state == "printing" else (1 if reading.working() else 0)
        if rank > priority:
            chosen = record
            _snapshot = reading
            priority = rank
    _uid = chosen.get("id", "")
    show_controls(_show_controls)
    _app.ui.widgets.reflow()
    if _uid.is_empty(): return

    var s := _snapshot
    _printer_name = chosen.name
    _fit_title()
    _camera.accessibility_name = "View camera on " + chosen.name
    _state.text = s.status(_status.poll.jobs.has(_uid))
    var paint := _state_paint()
    U.font_color(_state, paint)
    _diagram.show_reading(s, paint)
    var progress_visible := s.has_job() and s.has_progress
    U.type_size(_state, U.LEAD if progress_visible else U.HEADING)
    _progress.visible = progress_visible
    _progress.text = s.percent() if progress_visible else ""
    _progress.queue_redraw()
    _fit_progress()

    var lines := PackedStringArray([_printer_name, _state.text])
    if s.has_job() and s.filename: lines.append(s.filename)
    if progress_visible: lines.append(_progress.text + " complete")
    if s.has_job() and s.layer_caption(): lines.append(s.layer_caption())
    if s.working() and not s.has_progress: lines.append("Progress unavailable")
    lines.append_array(_spool_details(s))
    if s.error: lines.append(s.error)
    if not _status.service.auto_query: lines.append("Manual refresh in Devices")
    _card.accessibility_name = ", ".join(lines)
    lines.append("Open in Devices")
    _card.tooltip_text = "\n".join(lines)


func _spool_details(s: Reading) -> PackedStringArray:
    var active := s.active_tool if s.working() else -1
    var lines := PackedStringArray()
    _slots.queue_redraw()
    _marker.visible = active >= 0 and not s.spools[active].empty
    _marker.queue_redraw()
    if s.working() and active < 0:
        lines.append("Active spool unavailable")
    for index in s.spools.size():
        var spool := s.spools[index]
        var colors := spool.colour_codes()
        if index != active and not spool.detected and not spool.empty and not spool.material and not colors: continue
        var detail := spool.material
        if spool.empty: detail = "No filament"
        elif spool.from_file: detail = "Slicer " + (detail if detail else "color")
        elif not detail and not colors: detail = "Color unavailable"
        var caption := "Spool %d" % (index + 1)
        if detail: caption += " · " + detail
        if colors: caption += " · " + colors
        if index == active and not spool.empty: caption += " · In use"
        lines.append(caption)
    return lines


func _build_slots(details: VBoxContainer) -> void:
    _slots.name = "PrinterWidgetSlots"
    details.add_child(_slots)
    _slots.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    _slots.size_flags_vertical = U.MID
    U.bind_appearance(_slots, ^"custom_minimum_size", func(): return Vector2(4, 1) * U.px(U.ICON_MD))
    _slots.draw.connect(_draw_slots)
    U.watch_draw(_slots)
    _slots.add_child(_marker)
    _marker.draw.connect(_draw_marker)
    U.watch_draw(_marker)
    _diagram.turned.connect(func(angle: float): _marker.rotation = angle)


func _draw_slots() -> void:
    if not _snapshot: return
    var step := _slots.size.x / 4.
    for index in _snapshot.spools.size():
        var spool := _snapshot.spools[index]
        var center := Vector2(step * (index + .5), _slots.size.y * .5)
        if index == _snapshot.active_tool: _marker.position = center
        var radius := step * .35
        if not spool.colours.is_empty():
            _draw_colour(center, radius, spool.colours)
        elif spool.detected or spool.material:
            _slots.draw_circle(center, radius, U.color(Diagram.UNKNOWN), true, -1., true)
        else:
            _slots.draw_circle(center, radius, U.color(MUTED if spool.empty else TRACK), false, U.px(U.RULE), true)


func _draw_marker() -> void:
    var radius := _slots.size.y * .46
    _marker.draw_arc(Vector2.ZERO, radius, .4, TAU - .4, 32, U.color(INK), U.px(U.RULE), true)


func _draw_colour(center: Vector2, radius: float, shades: PackedColorArray) -> void:
    _slots.draw_circle(center, radius, U.color(MUTED), true, -1., true)
    for i in shades.size():
        _slots.draw_arc(center, radius * .59, TAU * i / shades.size(), TAU * (i + 1) / shades.size(),
            32, shades[i], radius * .59, true)
    _slots.draw_circle(center, radius * .28, U.color(SURFACE), true, -1., true)


func _fit_progress() -> void:
    # Reserve the printing layout while idle so the camera stays in place.
    var font := _progress.get_theme_font("font")
    var px := _progress.get_theme_font_size("font_size")
    var digits := font.get_string_size("100%", HORIZONTAL_ALIGNMENT_LEFT, -1, px)
    var printing := font.get_string_size(Reading.STATES.printing, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
    var stroke := U.px(U.SNUG)
    var gap := U.px(U.SM)
    var diameter := maxf(U.px(U.WIDGET_RING) * 2 + stroke, digits.x + stroke * 2 + U.px(U.GAP))
    var info := maxf(ceilf(printing.x), _slots.custom_minimum_size.x)
    if _progress.visible: info = maxf(info, _state.get_minimum_size().x)
    var width := info + gap + diameter
    _job.vertical = width > size.x * (1. - ILLUSTRATION_WIDTH) - U.px(U.XXS)
    var stacked_height := 2 * (ceilf(digits.y) + gap) + _slots.custom_minimum_size.y
    _job.custom_minimum_size = Vector2(0., stacked_height) if _job.vertical else Vector2(width, diameter)
    _progress.custom_minimum_size = Vector2.ZERO if _job.vertical else Vector2.ONE * diameter
    _progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _job.vertical else HORIZONTAL_ALIGNMENT_CENTER


func _draw_progress() -> void:
    if not _snapshot: return
    var center := _progress.size * .5
    var stroke := U.px(U.SNUG)
    var ink := U.color(_state_paint())
    if _job.vertical:
        # At large type sizes keep the illustration and the lettering at full size.
        var length := _progress.size.x - _progress.get_minimum_size().x - U.px(U.SM)
        var bar := Rect2(0., center.y - stroke * .5, length, stroke)
        _progress.draw_style_box(U.plate(TRACK, U.R_TRACK, 0, 0, 0, U.CLEAR, 0, false), bar)
        bar.size.x *= _snapshot.progress
        if bar.size.x > 0.: _progress.draw_style_box(U.plate(ink, U.R_TRACK, 0, 0, 0, U.CLEAR, 0, false), bar)
        return
    var radius := minf(center.x, center.y) - stroke * .5
    var start := -PI * .5
    _progress.draw_arc(center, radius, start, start + TAU, 80, U.color(TRACK), stroke, true)
    if _snapshot.progress <= 0.: return
    var finish := start + TAU * _snapshot.progress
    _progress.draw_arc(center, radius, start, finish, 80, ink, stroke, true)
    for angle in [start, finish]:
        _progress.draw_circle(center + Vector2.from_angle(angle) * radius, stroke * .5, ink, true, -1., true)


func _state_paint() -> StringName:
    match _snapshot.state:
        "printing", "complete", "standby": return PRINTING
        "paused": return PAUSED
        "offline", "not ready", "error": return TROUBLE
        _: return MUTED


func _fit_title() -> void:
    # Make room for the stack's reorder handle without dropping the model number.
    var label := _printer_name
    if label.nocasecmp_to("Snapmaker U1") == 0:
        var width := _title.get_theme_font("font").get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT,
            -1, _title.get_theme_font_size("font_size")).x
        if width > _title.size.x: label = "U1"
    _title.text = label


func _fit_artwork() -> void:
    # Let larger lettering borrow horizontal space from the illustration.
    _diagram.offset_right = _body.position.x - U.px(U.XXS)


func _fit_card() -> void:
    _fit_title()
    _fit_progress()
    _fit_artwork()
    # Reserve space for the tubes in the stack, but let them rise above the glass.
    var crown := U.px(U.SECTION)
    var top := U.px(U.GAP)
    var bottom := U.px(U.MD)
    var height := maxf(U.px(U.TILE_LG), _body.get_combined_minimum_size().y + top + bottom)
    _card.custom_minimum_size.y = height + crown
    _body.offset_top = crown + top
    _body.offset_bottom = -bottom
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
        var plate := _card.get_theme_stylebox(state) as StyleBoxFlat
        plate.expand_margin_top = -crown + (U.px(U.FOCUS) if state == "focus" else 0)
    var grip := _card.get_node("WidgetGrip") as Button
    grip.position.y = crown + top + (_camera.get_combined_minimum_size().y - grip.size.y) * .5


func _open() -> void:
    if not _uid.is_empty(): _app.open("devices", {"device": _uid})


func _open_camera() -> void:
    if not _uid.is_empty(): _app.open("printer_camera", {"device": _uid})
