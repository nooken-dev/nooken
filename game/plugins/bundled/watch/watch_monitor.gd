extends Control
## The island HUD presents the profile's selected system readings.
const U := preload("res://ui/paint.gd")
const Art := preload("res://plugins/bundled/watch/watch_art.gd")
const Data := Art.Data
const SURFACE := &"watch.widget_surface"
const BORDER := &"watch.widget_outline"
const INK := &"watch.widget_ink"
const MUTED := &"watch.widget_muted"
const TRACK := &"watch.widget_track"

var _watch
var _widgets
var _card: Button
var _style_mode: Variant
var _row: HBoxContainer
var _grid: GridContainer
var _dial := Control.new()
var _divider := ColorRect.new()
var _ids: Array[String] = []
var _rings: Array[String] = []
var _glyphs: Dictionary[String, TextureRect] = {}
var _labels: Dictionary[String, Label] = {}
var _values: Dictionary[String, Label] = {}
var _bars: Dictionary[String, ProgressBar] = {}
var _available: Dictionary[String, bool] = {}
var _memory_detail: Label


func attach(watch, card: Button) -> void:
    _watch = watch
    _widgets = watch.app.ui.widgets
    _card = card
    name = "SystemMonitor"
    card.add_child(self)
    mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    U.fill(self)
    _row = U.row(self, U.MD)
    U.fill(_row)
    _row.add_child(_dial)
    _dial.name = "MonitorDial"
    _dial.size_flags_vertical = U.MID
    _dial.draw.connect(_draw_dial)
    U.watch_draw(_dial)
    _divider.name = "MonitorDivider"
    _row.add_child(_divider)
    _grid = U.grid(_row, 3, U.SM)
    _grid.name = "Readings"
    U.stretch(_grid)
    _grid.size_flags_vertical = U.MID
    resized.connect(_fit)
    _widgets.presentation_changed.connect(_fit)
    _watch.updated.connect(_refresh)
    _watch.app.applied_settings.connect(_refresh)
    U.Config.watch(self, ["ui.motion"], _refresh)
    visibility_changed.connect(_refresh)
    _style()
    _refresh()


func _layout(width: int, compact: bool) -> Dictionary:
    var narrow := compact or width < U.px(U.WIDGET_WIDTH)
    var wide := not narrow and width >= U.px(U.WIDGET_ILLUSTRATED_WIDTH) + U.px(U.SHORT)
    return {
        "pad": U.px(U.SM if narrow else (U.XL if wide else U.MD)),
        "dial": 0 if narrow or _rings.is_empty() else roundi(width * .31),
        "outer_gap": U.LG if wide else U.SM,
        "column_gap": U.MD if wide else U.SM,
        "row_gap": U.LG if wide else (U.SNUG if narrow else U.SM),
        "line_gap": U.XS if wide else U.XXS,
        "icon_size": U.ICON_FEATURE if wide else (U.ICON_MD if narrow else U.ICON_LG),
        "bar_height": U.XS if narrow else U.SNUG,
        "label_size": U.BODY if wide else (U.MICRO if narrow else U.CAPTION),
        "value_size": U.DISPLAY if wide else (U.SMALL if narrow else U.LEAD),
        "value_width": U.SHORT if wide else (U.TOOL if narrow else U.HERO),
        "detail_size": U.SMALL if wide else (U.MICRO if narrow else U.CAPTION),
    }


func height_for(width: int, compact: bool) -> int:
    var layout := _layout(width, compact)
    var value_height := ceili(U.font(U.STRONG).get_height(U.px(layout.value_size)))
    var label_height := ceili(U.font(U.HEAVY).get_height(U.px(layout.label_size)))
    var detail_height := ceili(U.font(U.TEXT).get_height(U.px(layout.detail_size)))
    var line_gap := U.px(layout.line_gap)
    var row_min := maxi(value_height, U.px(layout.icon_size))
    var height := maxi(0, _ids.size() - 1) * U.px(layout.row_gap)
    for id in _ids:
        var copy_height := label_height
        if Data.HUD_METRICS[id].ring: copy_height += line_gap + U.px(layout.bar_height)
        if id == "ram": copy_height += line_gap + detail_height
        height += maxi(row_min, copy_height)
    return maxi(height, layout.dial) + 2 * int(layout.pad)


func _fit() -> void:
    var layout := _layout(_widgets.actual_width, _widgets.compact)
    _row.offset_left = layout.pad
    _row.offset_right = -layout.pad
    _row.offset_top = layout.pad
    _row.offset_bottom = -layout.pad
    U.separation(_row, layout.outer_gap)
    U.separation(_grid, layout.column_gap, &"h_separation")
    U.separation(_grid, layout.row_gap, &"v_separation")
    _dial.custom_minimum_size = Vector2.ONE * layout.dial
    _dial.visible = layout.dial > 0
    _divider.custom_minimum_size.x = U.px(U.RULE)
    _divider.visible = _dial.visible
    for id in _ids:
        _glyphs[id].custom_minimum_size = Vector2.ONE * U.px(layout.icon_size)
        U.type_size(_labels[id], layout.label_size)
        U.type_size(_values[id], layout.value_size)
        U.min_width(_values[id], layout.value_width)
        U.separation(_labels[id].get_parent(), layout.line_gap)
        if _bars.has(id): U.min_height(_bars[id], layout.bar_height)
    if is_instance_valid(_memory_detail): U.type_size(_memory_detail, layout.detail_size)
    _style()
    _dial.queue_redraw()


func _style(rebuilt := false) -> void:
    var themed: bool = _widgets.game_style
    var ink := U.INK if themed else INK
    if _style_mode != themed:
        _style_mode = themed
        U.style_button(_card, U.FACE if themed else SURFACE, ink, U.R_DIALOG, 0,
            U.CONTROL_OUTLINE if themed else BORDER, true, U.RULE, U.XXS,"button.widget" if themed else "")
        U.bind_color(_divider, ^"color", U.DIVIDER if themed else TRACK)
    elif not rebuilt:
        return
    for id in _ids:
        U.font_color(_labels[id], ink)
        U.font_color(_values[id], ink)
        if _bars.has(id):
            _bars[id].add_theme_stylebox_override("background", U.plate(U.DIVIDER if themed else TRACK, U.R_TRACK))
    if is_instance_valid(_memory_detail): U.font_color(_memory_detail, U.SOFT if themed else MUTED)


func _accent(id: String) -> StringName:
    return StringName("watch.widget_" + str(Data.HUD_METRICS[id].accent))


func _refresh() -> void:
    if _ids != _watch.hud_metrics:
        _ids.assign(_watch.hud_metrics)
        _rebuild_readings()
        _style(true)
        _fit()
    var data: Data = _watch.readings
    var tip: String = L10n.text("System monitor   ") + _watch.app.ui.key_hint("watch", "H")
    var readout := PackedStringArray([tip])
    var memory := data.hud_memory_detail()
    if is_instance_valid(_memory_detail): _memory_detail.text = memory
    for id in _ids:
        var value := data.hud_value(id)
        _values[id].text = value
        if _bars.has(id): _update_meter(id, data.hud_level(id))
        var line := "%s   %s" % [L10n.text(Data.HUD_METRICS[id].label), value]
        if id == "ram" and not memory.is_empty(): line += "   ·   " + memory
        readout.append(line)
    _card.tooltip_text = "\n".join(readout)
    _card.accessibility_name = _card.tooltip_text
    _dial.queue_redraw()


func _update_meter(id: String, level: float) -> void:
    var animate := level >= 0. and _available.has(id) and is_visible_in_tree()
    if level < 0.:
        _available.erase(id)
    else:
        _available[id] = true
    if animate:
        U.progress_to(_bars[id], level)
    else:
        U.progress_to(_bars[id], maxf(0., level), 0.)


func _rebuild_readings() -> void:
    U.clear(_grid)
    _glyphs.clear()
    _labels.clear()
    _values.clear()
    _bars.clear()
    _available.clear()
    _rings.clear()
    _memory_detail = null
    for id: String in ["cpu","ram","gpu"] + _ids:
        if id in _ids and id not in _rings and Data.HUD_METRICS[id].ring:
            _rings.append(id)
            if _rings.size() == 4: break
    for id in _ids:
        var metric: Dictionary = Data.HUD_METRICS[id]
        var glyph := U.glyph(_grid, metric.icon, U.ICON_LG, _accent(id))
        glyph.name = "MetricGlyph_" + id
        _glyphs[id] = glyph
        var copy := U.stretch(U.col(_grid, U.XXS))
        var label := U.trim(U.txt(copy, L10n.text(metric.caption).to_upper(), U.CAPTION, INK, U.HEAVY))
        label.name = "MetricLabel_" + id
        _labels[id] = label
        if metric.ring:
            var bar := U.progress_bar(copy, U.SNUG, 1., 0., TRACK, _accent(id))
            bar.name = "MetricBar_" + id
            if id in _rings: bar.value_changed.connect(func(_level: float): _dial.queue_redraw())
            _bars[id] = bar
        if id == "ram":
            _memory_detail = U.trim(U.txt(copy, "", U.CAPTION, MUTED, U.TEXT))
            _memory_detail.name = "MemoryCapacity"
        var value := U.txt(_grid, "", U.LEAD, INK, U.STRONG, HORIZONTAL_ALIGNMENT_RIGHT)
        value.size_flags_vertical = U.MID
        value.name = "MetricValue_" + id
        U.interface_text(value)
        _values[id] = value


func _draw_dial() -> void:
    var center := _dial.size * .5
    var outer := minf(center.x, center.y)
    if outer <= 0.: return
    var stroke := maxf(U.px(U.RIM), outer * .13)
    var radius := outer - stroke * .5
    var track := U.color(U.DIVIDER if _widgets.game_style else TRACK)
    var spacing := .19 if _rings.size() == 4 else .23
    for i in _rings.size():
        var id := _rings[i]
        # The bar owns the animated level so its fill and ring share the same sample.
        var level := _bars[id].value if _available.has(id) else -1.
        Art.meter_ring(_dial, center, radius * (1. - i * spacing), stroke, level, U.color(_accent(id)), track)
    Art.pulse(_dial, center, radius / 53., U.foreground(U.INK if _widgets.game_style else INK), true)
