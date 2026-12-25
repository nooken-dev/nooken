extends Control
## The Watch face keeps the other readings visible while the selected chart changes.
const Art = preload("res://plugins/bundled/watch/watch_art.gd")
const U = Art.U
const Config = U.Config
const Data = Art.Data
const Device = preload("res://plugins/bundled/watch/wristwatch.gd")
const EXTENT := Vector2(518,686)
const SCREEN := &"watch.screen"
enum { SWATCH, SHADOW, BODY, HIGHLIGHT, HOLE_EDGE, HOLE }
const STRAP_COLORS := [
    [&"watch.straps.lagoon_swatch", &"watch.straps.lagoon_shadow", &"watch.straps.lagoon_body", &"watch.straps.lagoon_highlight", &"watch.straps.lagoon_hole_edge", &"watch.straps.lagoon_hole"],
    [&"watch.straps.mandarin_swatch", &"watch.straps.mandarin_shadow", &"watch.straps.mandarin_body", &"watch.straps.mandarin_highlight", &"watch.straps.mandarin_hole_edge", &"watch.straps.mandarin_hole"],
    [&"watch.straps.blueberry_swatch", &"watch.straps.blueberry_shadow", &"watch.straps.blueberry_body", &"watch.straps.blueberry_highlight", &"watch.straps.blueberry_hole_edge", &"watch.straps.blueberry_hole"],
    [&"watch.straps.graphite_swatch", &"watch.straps.graphite_shadow", &"watch.straps.graphite_body", &"watch.straps.graphite_highlight", &"watch.straps.graphite_hole_edge", &"watch.straps.graphite_hole"],
]
enum { SELECTION, SELECTION_HOVER, CHART_AREA, CHART_ENDPOINT }
const METRIC_PAINT := [
    [&"watch.metrics.cpu_selection", &"watch.metrics.cpu_selection_hover", &"watch.metrics.cpu_chart_area", &"watch.metrics.cpu_chart_endpoint"],
    [&"watch.metrics.memory_selection", &"watch.metrics.memory_selection_hover", &"watch.metrics.memory_chart_area", &"watch.metrics.memory_chart_endpoint"],
    [&"watch.metrics.disk_selection", &"watch.metrics.disk_selection_hover", &"watch.metrics.disk_chart_area", &"watch.metrics.disk_chart_endpoint"],
]

var _watch
var _band := 0
var _metric := 0
var _rows: Array[Button] = []
var _swatches: Array[Button] = []
var _wear: Button
var _return: Callable


func setup(watch, dismiss: Callable) -> void:
    _watch = watch
    _return = dismiss
    _band = watch.band
    name = "WatchFace"
    custom_minimum_size = EXTENT
    mouse_filter = MOUSE_FILTER_STOP
    var close := U.round_btn(self,"close",L10n.text("Close watch    Esc"),dismiss,U.TOOL,U.FOG,U.config_color("ui.watch","foreground",Art.FOREGROUND))
    close.name = "CloseWatch"
    close.position = Vector2(411,110)
    close.accessibility_name = L10n.text("Close watch")
    for i in 3:
        var button := U.button(self,"",_select.bind(i),U.CLEAR,Art.FOREGROUND,"",U.ROW_SM,0,U.R_CONTROL)
        button.name = ["WatchCPU","WatchMemory","WatchDisk"][i]
        button.position = Vector2(239,169+i*70)
        button.size = Vector2(217,64)
        button.draw.connect(_row.bind(button,i))
        _rows.append(button)
    for i in Device.COLORS.size():
        var swatch := U.button(self,"",_choose.bind(i),U.CLEAR,Art.FOREGROUND,"",U.COMPACT,0)
        swatch.name = "Band"+str(i)
        swatch.tooltip_text = L10n.text("%s band") % L10n.text(Device.STRAPS[i])
        swatch.position = Vector2(59+i*42,529)
        swatch.size = Vector2(37,37)
        swatch.draw.connect(_swatch.bind(swatch,i))
        _swatches.append(swatch)
    _wear = U.button(self,"",_toggle,U.MINT,U.DARK,"",U.LARGE,U.LG,U.R_GROUP)
    _wear.name = "WearWatch"
    _wear.position = Vector2(285,517)
    _wear.size = Vector2(162,47)
    _watch.updated.connect(_refresh)
    U.watch_palette(self,_refresh)
    _refresh()


func _toggle() -> void:
    _watch.equip(not _watch.worn,_band)
    _watch.app.sound.cue("switch")
    _return.call()


func _select(index: int) -> void:
    _metric = index
    _refresh()


func _choose(index: int) -> void:
    _band = index
    if _watch.worn: _watch.equip(true,index)
    else: _refresh()


func _refresh() -> void:
    if not is_inside_tree(): return
    if _watch.worn: _band = _watch.band
    var d: Data = _watch.readings
    for i in _rows.size():
        var b := _rows[i]
        b.accessibility_name = "%s   %s   %s" % [L10n.text(Data.LABELS[i]),d.value(i),d.detail(i)]
        b.tooltip_text = ["Show CPU activity over the last minute","Show memory use over the last minute",
            "Show available space on the drive that stores your island"][i]
        b.queue_redraw()
    for i in _swatches.size():
        var b := _swatches[i]
        b.accessibility_name = b.tooltip_text + (L10n.text(" selected") if i == _band else "")
        b.queue_redraw()
    _wear.text = L10n.text("Take off") if _watch.worn else L10n.text("Wear watch")
    _wear.accessibility_name = _wear.text + "   ·   " + L10n.text(Device.STRAPS[_band])
    _wear.tooltip_text = L10n.text("Remove the watch and hide live readings") if _watch.worn else L10n.text("Show live readings on the island and at your desk")
    queue_redraw()


func _swatch(button: Button, i: int) -> void:
    var center := button.size * .5
    var tint := U.color(STRAP_COLORS[i][SWATCH])
    var screen := _screen_color()
    if i == _band: button.draw_circle(center,17.,Art.foreground(),true,-1.,true)
    button.draw_circle(center,14.,screen,true,-1.,true)
    button.draw_circle(center,12.,tint,true,-1.,true)
    button.draw_arc(center,9.,-2.5,-.86,14,U.color(&"watch.swatch_reflection"),2.,true)
    if i == _band:
        var check_ink := U.color(&"watch.swatch_check_light" if i == 3 else &"watch.swatch_check_dark")
        button.draw_polyline(PackedVector2Array([center + Vector2(-6,0),center + Vector2(-2,4),center + Vector2(6,-4)]),
            check_ink,2.6,true)


func _row(button: Button, i: int) -> void:
    var d: Data = _watch.readings
    var ink := Art.metric_color(i)
    if i == _metric:
        var shade: StringName = METRIC_PAINT[i][SELECTION_HOVER if button.is_hovered() else SELECTION]
        Art.box(button,Rect2(Vector2.ZERO,button.size),shade,U.R_CONTROL)
    button.draw_circle(Vector2(15,22),4.,ink,true,-1.,true)
    Art.text(button,Vector2(27,28),L10n.text(Data.LABELS[i]),U.SMALL,ink,U.HEAVY)
    Art.text(button,Vector2(114,29),d.value(i),U.LEAD if i == 2 else U.HEADING,Art.foreground(),U.HEAVY,90,HORIZONTAL_ALIGNMENT_RIGHT)
    Art.text(button,Vector2(14,50),d.detail(i),U.CAPTION,Art.secondary(),U.REGULAR,195)


func _draw() -> void:
    if not _watch: return
    var d: Data = _watch.readings
    _hardware()
    Art.text(self,Vector2(65,139),"Landside Watch",U.HEADING,Art.foreground(),U.HEAVY)
    var system: String = d.system if d.system else OS.get_name()
    var resources := "%s  ·  GPU %s" % [system, d.gpu_value()]
    Art.text(self,Vector2(234,136),resources,U.SMALL,Art.secondary(),U.STRONG,161,HORIZONTAL_ALIGNMENT_RIGHT)
    Art.rings(self,Vector2(142,270),76.,d.levels,_metric)
    _chart(d)
    Art.text(self,Vector2(64,520),L10n.text("%s band") % L10n.text(Device.STRAPS[_band]),U.CAPTION,Art.secondary(),U.STRONG)
    Art.text(self,Vector2(258,508),"On your wrist" if _watch.worn else "Preview",U.CAPTION,Art.secondary(),U.STRONG,216,HORIZONTAL_ALIGNMENT_CENTER)


func _chart(d: Data) -> void:
    var ink := Art.metric_color(_metric)
    Art.box(self,Rect2(55,387,401,100),U.config_color("ui.watch","chart_background",&"watch.chart_background"),U.R_GROUP)
    var title: String = L10n.text("Island storage") if _metric == 2 else L10n.text(Data.LABELS[_metric])+L10n.text("  ·  Last minute")
    Art.text(self,Vector2(76,417),title,U.SMALL,Art.foreground(),U.HEAVY)
    var value: float = d.levels[_metric]
    if value < 0.:
        Art.text(self,Vector2(76,460),"Taking a reading…" if d.serial < 2 and _watch.supported else "Reading unavailable",U.SMALL,Art.secondary())
        return
    if _metric == 2:
        var remaining := Data.capacity(d.disk_available)+" available"
        Art.text(self,Vector2(254,417),remaining,U.SMALL,ink,U.HEAVY,181,HORIZONTAL_ALIGNMENT_RIGHT)
        Art.box(self,Rect2(76,437,358,12),_screen_color(),U.R_TRACK)
        if value > 0.: Art.box(self,Rect2(76,437,maxf(2.,358*value),12),ink,U.R_TRACK)
        Art.text(self,Vector2(76,471),"Free to use on this volume",U.CAPTION,Art.secondary(),U.STRONG)
        return
    var peak := value
    for level in d.history: peak = maxf(peak,level[_metric])
    Art.text(self,Vector2(290,417),"Peak %d%%" % roundi(peak*100.),U.SMALL,ink,U.HEAVY,145,HORIZONTAL_ALIGNMENT_RIGHT)
    for y in [430.,450.,470.]:
        draw_dashed_line(Vector2(76,y),Vector2(434,y),U.color(&"watch.chart_grid"),1.,4.)
    # Plot only measured time, leaving the unsampled part of the minute empty.
    var last := Vector2.INF
    for i in d.history.size():
        var sample: float = d.history[i][_metric]
        if sample < 0.:
            last = Vector2.INF
            continue
        var age: float = (d.stamps.back() - d.stamps[i]) / float(Data.SPAN)
        var at := Vector2(434.-358.*age,470.-40.*sample)
        if last.is_finite() and at.x > last.x:
            draw_colored_polygon(PackedVector2Array([Vector2(last.x,473),last,at,Vector2(at.x,473)]),U.color(METRIC_PAINT[_metric][CHART_AREA]))
            draw_line(last,at,ink,2.8,true)
        last = at
    if last.is_finite():
        draw_circle(last,7.,U.color(METRIC_PAINT[_metric][CHART_ENDPOINT]),true,-1.,true)
        draw_circle(last,3.8,ink,true,-1.,true)


func _screen_color() -> Color:
    return U.color(U.config_color("ui.watch","screen_background",SCREEN))


func _hardware() -> void:
    var band: Array = STRAP_COLORS[_band]
    Art.box(self,Rect2(116,0,276,686),band[SHADOW],44)
    Art.box(self,Rect2(119,1,270,679),band[BODY],42)
    Art.box(self,Rect2(126,6,256,667),band[HIGHLIGHT],36)
    Art.box(self,Rect2(128,9,252,662),band[BODY],34)
    for y in [18,608]:
        for x in range(148,364,5):
            draw_line(Vector2(x,y),Vector2(x,y+58),U.color(&"watch.strap_weave"),2.)
        for x in [138,370]:
            draw_dashed_line(Vector2(x,y+9),Vector2(x,y+54),U.color(&"watch.strap_seams"),2.,5.)
    for x in [216,254,292]:
        Art.box(self,Rect2(x-7,636,14,19),band[HOLE_EDGE],7)
        Art.box(self,Rect2(x-7,634,14,18),band[HOLE],7)
    # Knurled brass crown, side button, rolled metal, dark seal and glass.
    Art.box(self,Rect2(481,202,35,69),&"watch.crown_shadow",12)
    Art.box(self,Rect2(490,202,24,64),&"watch.crown",9)
    for y in range(210,263,5):
        draw_line(Vector2(494,y),Vector2(513,y),U.color(&"watch.crown_knurl"),1.6)
        draw_line(Vector2(498,y+2),Vector2(509,y+2),U.color(&"watch.crown_highlight"),1.2)
    Art.box(self,Rect2(477,339,27,101),&"watch.side_button_shadow",10)
    Art.box(self,Rect2(475,338,27,96),&"watch.side_button",10)
    Art.box(self,Rect2(9,71,490,548),&"watch.case_shadow",109)
    Art.box(self,Rect2(9,66,490,546),&"watch.case_wall",109)
    Art.box(self,Rect2(10,64,488,540),&"watch.case_highlight",108)
    Art.box(self,Rect2(16,71,476,530),&"watch.case_inset",103)
    Art.box(self,Rect2(19,75,470,522),&"watch.glass_seal",100)
    Art.box(self,Rect2(25,81,458,510),&"watch.glass_edge",95)
    Art.box(self,Rect2(27,84,454,505),_screen_color(),94)
    draw_arc(Vector2(119,175),96.,PI+0.13,PI*1.5-.16,32,U.color(&"watch.glass_glint"),3.,true)
