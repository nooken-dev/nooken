extends Control
## A read-only glance at the paired printer, using the existing status poll.
const U := preload("res://ui/paint.gd")
const Reading := preload("res://plugins/snapmaker/reading.gd")
const Status := preload("res://plugins/snapmaker/status.gd")
const Diagram := preload("res://plugins/snapmaker/printer_diagram.gd")
const INK := &"hud_widgets.ink"
const MUTED := &"hud_widgets.muted"
const PRINTING := &"plugins.puffin.snapmaker.widget_progress"
const PAUSED := &"plugins.puffin.snapmaker.widget_paused"
const TROUBLE := &"plugins.puffin.snapmaker.widget_error"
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
var _state: Label
var _job: Label
var _spool: Label
var _snapshot: Reading
var _uid := ""
var _show_controls := true


func attach(app, status: Status) -> Button:
    _app = app
    _status = status
    _card = app.ui.widgets.create_card("printer", "Printer", _open)
    _card.name = "PrinterWidget"
    _card.add_child(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    U.fill(self)
    _diagram.name = "PrinterDiagram"
    add_child(_diagram)
    U.fill(_diagram)
    _diagram.anchor_right = ILLUSTRATION_WIDTH
    U.bind_appearance(_diagram, ^"offset_left", U.px.bind(U.XS))

    _body = U.col(self, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.fill(_body)
    _body.anchor_left = ILLUSTRATION_WIDTH
    U.inset_x(_body, U.XS, U.MD)
    var heading := U.row(_body, U.XXS)
    _title = U.trim(U.txt(heading, "", U.BODY, INK, U.HEAVY))
    var grip_space := U.gap(heading, 1.)
    U.min_width(grip_space, U.MINI)
    _state = U.trim(U.txt(_body, "", U.CAPTION, MUTED, U.STRONG))
    _state.name = "PrinterWidgetState"
    _build_progress()
    _job = U.trim(U.txt(_body, "", U.CAPTION, MUTED))
    _spool = U.trim(U.txt(_body, "", U.CAPTION, INK, U.STRONG))
    _spool.name = "PrinterWidgetSpool"

    _body.minimum_size_changed.connect(_fit_card, CONNECT_DEFERRED)
    U.watch_palette(self, _fit_card)
    _fit_card()
    _status.updated.connect(_refresh)
    _refresh()
    return _card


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
    _title.text = chosen.name
    _state.text = s.status(_status.poll.jobs.has(_uid))
    if s.working() and s.layer > 0:
        _state.text += " · " + ("Layer %d/%d" % [s.layer, s.layers] if s.layers > 0 else s.layer_caption())
    var paint := _state_paint()
    U.font_color(_state, paint)
    _diagram.show_reading(s, paint)
    _job.text = s.filename.get_basename() if s.has_job() else ""
    _job.visible = not _job.text.is_empty()
    var progress_visible := s.has_job() and s.has_progress
    _progress.get_parent().visible = progress_visible
    _progress.visible = progress_visible
    _progress.text = s.percent() if progress_visible else ""
    _meter.value = s.progress * 100.
    _meter.add_theme_stylebox_override("fill", _progress_fills[paint])

    var lines := PackedStringArray([_title.text, _state.text])
    if s.has_job() and s.filename: lines.append(s.filename)
    if progress_visible: lines.append(_progress.text + " complete")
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
    if s.working() and active < 0:
        _spool.text = "Active spool unavailable"
        lines.append(_spool.text)
    for index in s.spools.size():
        var spool := s.spools[index]
        var colors := spool.colour_codes()
        if index != active and not spool.empty and not spool.material and not colors: continue
        var detail := spool.material
        if spool.empty: detail = "No filament"
        elif spool.from_file: detail = "Slicer " + (detail if detail else "color")
        elif not detail and not colors: detail = "Color unavailable"
        var caption := "Spool %d" % (index + 1)
        if detail: caption += " · " + detail
        if index == active: _spool.text = caption
        if colors: caption += " · " + colors
        if index == active: caption += " · In use"
        lines.append(caption)
    return lines


func _build_progress() -> void:
    var row := U.row(_body, U.SNUG)
    _meter = ProgressBar.new()
    _meter.show_percentage = false
    _meter.size_flags_vertical = U.MID
    U.stretch(_meter)
    U.min_height(_meter, U.RIM)
    _meter.add_theme_stylebox_override("background", U.plate(&"hud_widgets.track", U.R_TRACK))
    for paint: StringName in [PRINTING, PAUSED, TROUBLE, MUTED]:
        _progress_fills[paint] = U.plate(paint, U.R_TRACK)
    row.add_child(_meter)
    _progress = U.txt(row, "", U.CAPTION, INK, U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT)
    _progress.name = "PrinterWidgetProgress"


func _state_paint() -> StringName:
    match _snapshot.state:
        "printing", "complete": return PRINTING
        "paused": return PAUSED
        "offline", "not ready", "error": return TROUBLE
        _: return MUTED


func _fit_card() -> void:
    var height := maxf(U.metric(U.WIDGET_HEIGHT), U.px(U.WIDGET_HEIGHT))
    _card.custom_minimum_size.y = maxf(height, _body.get_combined_minimum_size().y + U.px(U.MD))


func _open() -> void:
    if not _uid.is_empty(): _app.open("devices", {"device": _uid})
