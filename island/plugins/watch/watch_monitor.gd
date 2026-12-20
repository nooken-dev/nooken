extends Control
## The island HUD presents the profile's selected system readings.
const U := preload("res://ui/paint.gd")
const Art := preload("res://plugins/watch/watch_art.gd")
const Data := Art.Data
const SURFACE := &"watch.widget_surface"
const BORDER := &"watch.widget_outline"
const INK := &"watch.widget_ink"

var _watch
var _widgets
var _card: Button
var _style_mode: Variant
var _row: HBoxContainer
var _grid: GridContainer
var _dial := Control.new()
var _ids: Array[String] = []
var _rings: Array[String] = []
var _glyphs: Dictionary[String, TextureRect] = {}
var _values: Dictionary[String, Label] = {}


func attach(watch, card: Button) -> void:
    _watch = watch
    _widgets = watch.app.ui.widgets
    _card = card
    name = "SystemMonitor"
    card.add_child(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    U.fill(self)
    _row = U.row(self, U.LG)
    U.fill(_row)
    _row.add_child(_dial)
    _dial.name = "MonitorDial"
    _dial.size_flags_vertical = U.MID
    _dial.draw.connect(_draw_dial)
    U.watch_draw(_dial)
    _grid = U.grid(_row, 1, U.SM)
    _grid.name = "Readings"
    U.stretch(_grid)
    _grid.size_flags_vertical = U.MID
    resized.connect(_fit)
    _widgets.presentation_changed.connect(_fit)
    _watch.updated.connect(_refresh)
    _style()
    _refresh()


func _layout(width: int, compact: bool) -> Dictionary:
    var narrow := compact or width < U.px(U.WIDGET_WIDTH)
    var pad := U.px(U.SM if narrow else U.LG)
    var dial := 0 if narrow or _rings.is_empty() else 2 * (U.px(U.WIDGET_RING) + U.px(U.SNUG))
    var gap := U.px(U.SM)
    var available := width - 2 * pad - (dial + U.px(U.LG) if dial else 0)
    var cell := U.px(U.SHORT) - (U.px(U.MD) if narrow else 0)
    var count := maxi(1, _ids.size())
    var capacity := clampi(floori(float(available + gap) / maxi(1, cell + gap)), 1, count)
    var rows := ceili(float(count) / capacity)
    var columns := ceili(float(count) / rows)
    return {
        "pad": pad, "vertical": U.px(U.SM if narrow else U.MD),
        "dial": dial, "columns": columns, "gap": gap,
        "value_size": U.SMALL if narrow else U.LEAD,
    }


func height_for(width: int, compact: bool) -> int:
    var layout := _layout(width, compact)
    var rows := ceili(float(_ids.size()) / layout.columns)
    var font := U.font(U.STRONG)
    var cell := U.px(U.ICON_MD) + U.px(U.XXS) + ceili(font.get_height(U.px(layout.value_size)))
    var content: int = maxi(layout.dial, rows * cell + maxi(0, rows - 1) * layout.gap)
    return maxi(U.px(U.HERO if compact else U.ROW_LG), content + 2 * int(layout.vertical))


func _fit() -> void:
    var layout := _layout(_widgets.actual_width, _widgets.compact)
    _row.offset_left = layout.pad
    _row.offset_right = -layout.pad
    _row.offset_top = layout.vertical
    _row.offset_bottom = -layout.vertical
    _dial.custom_minimum_size = Vector2.ONE * layout.dial
    _dial.visible = layout.dial > 0
    _grid.columns = layout.columns
    for value: Label in _values.values(): U.type_size(value, layout.value_size)
    _style()
    _dial.queue_redraw()


func _style() -> void:
    var themed: bool = _widgets.game_style
    var ink := U.INK if themed else INK
    if _style_mode != themed:
        _style_mode = themed
        U.style_button(_card, U.FACE if themed else SURFACE, ink, U.R_GROUP, 0,
            U.CONTROL_OUTLINE if themed else BORDER, true, U.RULE, U.XXS)
    for id in _ids:
        U.glyph_icon(_glyphs[id], Data.HUD_METRICS[id].icon, U.PINE if themed else _accent(id))
        U.font_color(_values[id], ink)


func _accent(id: String) -> StringName:
    return StringName("watch.widget_" + str(Data.HUD_METRICS[id].accent))


func _refresh() -> void:
    if _ids != _watch.hud_metrics:
        _ids.assign(_watch.hud_metrics)
        _rebuild_readings()
        _fit()
    var data: Data = _watch.readings
    var tip: String = "System monitor   " + _watch.app.ui.key_hint("watch", "H")
    var readout := PackedStringArray([tip])
    for id in _ids:
        var value := data.hud_value(id)
        _values[id].text = value
        readout.append("%s   %s" % [Data.HUD_METRICS[id].label, value])
    _card.tooltip_text = "\n".join(readout)
    _card.accessibility_name = _card.tooltip_text
    _dial.queue_redraw()


func _rebuild_readings() -> void:
    U.clear(_grid)
    _glyphs.clear()
    _values.clear()
    _rings.clear()
    for id in _ids:
        var metric: Dictionary = Data.HUD_METRICS[id]
        if metric.ring and _rings.size() < 4: _rings.append(id)
        var cell := U.stretch(U.col(_grid, U.XXS))
        var glyph := U.glyph(cell, metric.icon, U.ICON_MD, _accent(id))
        glyph.name = "MetricGlyph_" + id
        glyph.size_flags_horizontal = U.MID
        _glyphs[id] = glyph
        var value := U.trim(U.txt(cell, "", U.LEAD, INK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
        value.name = "MetricValue_" + id
        U.interface_text(value)
        _values[id] = value


func _draw_dial() -> void:
    var data: Data = _watch.readings
    var center := _dial.size * .5
    var radius := float(U.px(U.WIDGET_RING))
    var track := U.color(&"watch.widget_track")
    _dial.draw_circle(center, minf(center.x, center.y), U.color(&"watch.widget_dial"), true, -1., true)
    var spacing := .19 if _rings.size() == 4 else .229
    for i in _rings.size():
        var id := _rings[i]
        Art.meter_ring(_dial, center, radius * (1. - i * spacing), U.px(U.RIM), data.hud_level(id),
            U.color(_accent(id)), track)
    Art.pulse(_dial, center, radius / 59., U.foreground(INK))
