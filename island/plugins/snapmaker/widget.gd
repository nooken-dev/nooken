extends Control
## A read-only glance at the paired printer, using the existing status poll.
const U := preload("res://ui/paint.gd")
const Reading := preload("res://plugins/snapmaker/reading.gd")
const Status := preload("res://plugins/snapmaker/status.gd")
const INK := &"hud_widgets.ink"
const MUTED := &"hud_widgets.muted"
const PRINTING := &"plugins.puffin.snapmaker.widget_progress"
const PAUSED := &"plugins.puffin.snapmaker.widget_paused"
const TROUBLE := &"plugins.puffin.snapmaker.widget_error"

var _app
var _status: Status
var _card: Button
var _progress: Label
var _printer_art: TextureRect
var _title: Label
var _state: Label
var _job: Label
var _spool: Label
var _swatches: Array[Panel] = []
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
    U.watch_draw(self)

    _printer_art = U.texture(self, U.Art.icon("printer"), 0)
    _progress = U.txt(self, "", U.BODY, INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    _progress.name = "PrinterWidgetProgress"
    U.watch_palette(self, _fit_gauge)
    _fit_gauge()

    var body := U.col(self, U.XXS, BoxContainer.ALIGNMENT_CENTER)
    U.fill(body)
    U.inset_x(body, U.WIDGET_LEADING, U.TOOL)
    _title = U.trim(U.txt(body, "", U.BODY, INK, U.HEAVY))
    _state = U.trim(U.txt(body, "", U.CAPTION, MUTED, U.STRONG))
    _state.name = "PrinterWidgetState"
    _job = U.trim(U.txt(body, "", U.CAPTION, MUTED))
    var filament := U.row(body, U.XS)
    for i in 4:
        var swatch := U.panel(filament)
        U.min_width(swatch, U.ICON_XS)
        U.min_height(swatch, U.ICON_XS)
        swatch.size_flags_vertical = U.MID
        swatch.add_theme_stylebox_override("panel",
            U.plate(U.CLEAR, U.R_CHIP, 0, 0, 0, &"plugins.puffin.snapmaker.widget_swatch_border", U.RULE))
        _swatches.append(swatch)
    _spool = U.trim(U.txt(filament, "", U.CAPTION, INK, U.STRONG))
    _spool.name = "PrinterWidgetSpool"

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
    U.font_color(_state, _state_paint())
    _job.text = s.filename.get_basename() if s.has_job() else ""
    _job.visible = not _job.text.is_empty()
    _progress.visible = s.has_job() and s.has_progress
    _progress.text = s.percent() if _progress.visible else ""
    _printer_art.visible = not _progress.visible

    var lines := PackedStringArray([_title.text, _state.text])
    if s.has_job(): lines.append(s.filename)
    if _progress.visible: lines.append(_progress.text + " complete")
    if s.working() and not s.has_progress: lines.append("Progress unavailable")
    var spool := _show_spool(s)
    if spool: lines.append(spool)
    if s.error: lines.append(s.error)
    if not _status.service.auto_query: lines.append("Manual refresh in Devices")
    _card.accessibility_name = ", ".join(lines)
    lines.append("Open in Devices")
    _card.tooltip_text = "\n".join(lines)
    queue_redraw()


func _show_spool(s: Reading) -> String:
    _spool.get_parent().visible = s.working()
    if not s.working(): return ""
    var colours := PackedStringArray()
    for i in _swatches.size():
        var swatch := _swatches[i]
        swatch.visible = i < s.spool_colours.size()
        if not swatch.visible: continue
        var shade := s.spool_colours[i]
        (swatch.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = shade
        colours.append("#" + shade.to_html(false).to_upper())
    if s.active_tool < 0:
        _spool.text = "Active spool unavailable"
    else:
        var detail := s.spool_material
        if s.spool_empty: detail = "No filament"
        elif s.spool_from_file: detail = "Slicer " + (detail if detail else "color")
        elif not detail and colours.is_empty(): detail = "Color unavailable"
        _spool.text = "Spool %d" % (s.active_tool + 1)
        if detail: _spool.text += " · " + detail
    return _spool.text + (" · " + " / ".join(colours) if not colours.is_empty() else "")


func _state_paint() -> StringName:
    match _snapshot.state:
        "printing", "complete": return PRINTING
        "paused": return PAUSED
        "offline", "not ready", "error": return TROUBLE
        _: return MUTED


func _fit_gauge() -> void:
    var diameter := U.px(U.WIDGET_RING) * 2
    var offset := Vector2((U.px(U.WIDGET_LEADING) - diameter) * .5, 0)
    U.anchor(_printer_art, Control.PRESET_CENTER_LEFT, Vector2.ONE * diameter, offset)
    U.anchor(_progress, Control.PRESET_CENTER_LEFT, Vector2(diameter, U.px(U.TOOL)), offset)


func _draw() -> void:
    if not is_instance_valid(_progress) or not _progress.visible: return
    var center := Vector2(U.px(U.WIDGET_LEADING) * .5, size.y * .5)
    var start := -PI * .5
    draw_arc(center, U.px(U.WIDGET_RING), start, start + TAU, 60, U.color(&"hud_widgets.track"), U.px(U.RIM), true)
    if _snapshot.progress > 0.:
        var paint := U.color(_state_paint())
        draw_arc(center, U.px(U.WIDGET_RING), start, start + TAU * _snapshot.progress, 60, paint, U.px(U.RIM), true)


func _open() -> void:
    if not _uid.is_empty(): _app.open("devices", {"device": _uid})
