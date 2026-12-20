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
var _diagram := Diagram.new()
var _progress: Label
var _meter: ProgressBar
var _progress_fills: Dictionary[StringName, StyleBoxFlat] = {}
var _title: Label
var _printer_name := ""
var _state: Label
var _slots := Control.new()
var _marker := Node2D.new()
var _swatch := Control.new()
var _spool: Label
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
    _diagram.anchor_right = ILLUSTRATION_WIDTH
    U.bind_appearance(_diagram, ^"offset_left", U.px.bind(U.XS))

    _body = U.col(self, U.XS, BoxContainer.ALIGNMENT_CENTER)
    U.fill(_body)
    _body.anchor_left = ILLUSTRATION_WIDTH
    U.inset_x(_body, U.XXS, U.LG)
    var heading := U.row(_body, U.SNUG)
    _title = U.trim(U.txt(heading, "", U.SMALL, MUTED, U.STRONG))
    _title.resized.connect(_fit_title)
    _build_slots(heading)
    _build_progress()
    var filament := U.row(_body, U.SM)
    filament.add_child(_swatch)
    U.min_width(_swatch, U.ICON_SM)
    _swatch.draw.connect(_draw_swatch)
    U.watch_draw(_swatch)
    _spool = U.wrap(U.txt(filament, "", U.SMALL, INK, U.STRONG))
    _spool.max_lines_visible = 2
    _spool.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    _spool.name = "PrinterWidgetSpool"
    _camera = U.button(filament, "", _open_camera, TRACK, INK, "camera", U.DENSE, U.SM, U.R_CONTROL)
    _camera.name = "PrinterWidgetCamera"
    _camera.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED
    _camera.mouse_filter = Control.MOUSE_FILTER_STOP
    U.min_width(_camera, U.DENSE)
    _camera.tooltip_text = "View printer camera"
    _app.ui.widgets._accept_drops(_camera)

    _body.minimum_size_changed.connect(_fit_card, CONNECT_DEFERRED)
    U.watch_palette(self, _fit_card)
    _fit_card()
    _app.applied_settings.connect(_motion)
    U.Config.watch(self, ["preferences.display", "profile", "ui.motion"], _motion)
    _motion()
    _status.updated.connect(_refresh)
    _refresh()
    return _card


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
    _camera.text = "" if s.working() else "View camera"
    _camera.expand_icon = s.working()
    _camera.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if s.working() else HORIZONTAL_ALIGNMENT_LEFT
    _state.text = s.status(_status.poll.jobs.has(_uid))
    var paint := _state_paint()
    U.font_color(_state, paint)
    _diagram.show_reading(s, paint)
    var progress_visible := s.has_job() and s.has_progress
    U.type_size(_state, U.SMALL if progress_visible or s.state == "error" else U.HEADING)
    _meter.visible = progress_visible
    _progress.visible = progress_visible
    _progress.text = s.percent() if progress_visible else ""
    _meter.value = s.progress * 100.
    _meter.add_theme_stylebox_override("fill", _progress_fills[paint])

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
    _spool.visible = s.working()
    _slots.queue_redraw()
    _marker.visible = active >= 0 and not s.spools[active].empty
    _marker.queue_redraw()
    _swatch.visible = active >= 0 and not s.spools[active].colours.is_empty()
    _swatch.queue_redraw()
    if s.working() and active < 0:
        _spool.text = "Active spool unavailable"
        lines.append(_spool.text)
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
        if index == active: _spool.text = caption
        if colors: caption += " · " + colors
        if index == active and not spool.empty: caption += " · In use"
        lines.append(caption)
    return lines


func _build_slots(heading: HBoxContainer) -> void:
    _slots.name = "PrinterWidgetSlots"
    heading.add_child(_slots)
    _slots.size_flags_vertical = U.MID
    U.bind_appearance(_slots, ^"custom_minimum_size", func(): return Vector2(4, 1) * U.px(U.ICON_SM))
    _slots.draw.connect(_draw_slots)
    U.watch_draw(_slots)
    _slots.add_child(_marker)
    _marker.draw.connect(_draw_marker)
    U.watch_draw(_marker)
    _diagram.turned.connect(func(angle: float): _marker.rotation = angle)
    var grip := _card.get_node("WidgetGrip") as Button
    var room := U.gap(heading, U.MINI)
    room.visible = grip.visible
    grip.visibility_changed.connect(func(): room.visible = grip.visible)


func _draw_slots() -> void:
    if not _snapshot: return
    var step := _slots.size.x / 4.
    for index in _snapshot.spools.size():
        var spool := _snapshot.spools[index]
        var center := Vector2(step * (index + .5), _slots.size.y * .5)
        if index == _snapshot.active_tool: _marker.position = center
        var radius := step * .35
        if not spool.colours.is_empty():
            _draw_colour(_slots, center, radius, spool.colours)
        elif spool.detected or spool.material:
            _slots.draw_circle(center, radius, U.color(Diagram.UNKNOWN), true, -1., true)
        else:
            _slots.draw_circle(center, radius, U.color(MUTED if spool.empty else TRACK), false, U.px(U.RULE), true)


func _draw_marker() -> void:
    var radius := U.px(U.ICON_SM) * .46
    _marker.draw_arc(Vector2.ZERO, radius, .4, TAU - .4, 32, U.color(INK), U.px(U.RULE), true)


func _draw_swatch() -> void:
    if not _snapshot or _snapshot.active_tool < 0: return
    var center := _swatch.size * .5
    _draw_colour(_swatch, center, minf(center.x, center.y), _snapshot.spools[_snapshot.active_tool].colours)


func _draw_colour(canvas: Control, center: Vector2, radius: float, shades: PackedColorArray) -> void:
    canvas.draw_circle(center, radius, U.color(MUTED), true, -1., true)
    for i in shades.size():
        canvas.draw_arc(center, radius * .59, TAU * i / shades.size(), TAU * (i + 1) / shades.size(),
            32, shades[i], radius * .59, true)
    canvas.draw_circle(center, radius * .28, U.color(SURFACE), true, -1., true)


func _build_progress() -> void:
    var row := HFlowContainer.new()
    _body.add_child(row)
    U.separation(row, U.GAP, &"h_separation")
    U.separation(row, 0, &"v_separation")
    _progress = U.txt(row, "", U.DISPLAY, INK, U.HEAVY)
    _progress.name = "PrinterWidgetProgress"
    _state = U.txt(row, "", U.SMALL, MUTED, U.STRONG)
    _state.size_flags_vertical = U.MID
    _state.name = "PrinterWidgetState"
    _meter = ProgressBar.new()
    _meter.show_percentage = false
    U.min_height(_meter, U.SM)
    _meter.add_theme_stylebox_override("background", U.plate(TRACK, U.R_TRACK))
    for paint: StringName in [PRINTING, PAUSED, TROUBLE, MUTED]:
        _progress_fills[paint] = U.plate(paint, U.R_TRACK)
    _body.add_child(_meter)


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


func _fit_card() -> void:
    _fit_title()
    # Reserve space for the tubes in the stack, but let them rise above the glass.
    var crown := U.px(U.SECTION)
    var height := maxf(U.px(U.TILE_LG), _body.get_combined_minimum_size().y + U.px(U.XXL))
    _card.custom_minimum_size.y = height + crown
    _body.offset_top = crown
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
        var plate := _card.get_theme_stylebox(state) as StyleBoxFlat
        plate.expand_margin_top = -crown + (U.px(U.FOCUS) if state == "focus" else 0)
    var grip := _card.get_node("WidgetGrip") as Button
    grip.position.y = crown + U.px(U.GAP)


func _open() -> void:
    if not _uid.is_empty(): _app.open("devices", {"device": _uid})


func _open_camera() -> void:
    if not _uid.is_empty(): _app.open("printer_camera", {"device": _uid})
