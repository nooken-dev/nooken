extends Control
## A close view of the watch. Every readout is a button, so changing the
## graph doesn't page away from the other readings or the live clock.
const Art = preload("res://ui/watch_art.gd")
const U = Art.U
const Config = U.Config
const Data = Art.Data
const Device = preload("res://people/wristwatch.gd")
const EXTENT := Vector2(518,686)
const SCREEN := Color("0e272f")
const TILE := Color("193840")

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
    var close := U.round_btn(self,"close","Close watch    Esc",dismiss,39,U.GHOST,Art.foreground())
    close.name = "CloseWatch"
    close.position = Vector2(411,110)
    close.accessibility_name = "Close watch"
    for i in 3:
        var button := U.button(self,"",_select.bind(i),U.CLEAR,Art.FOREGROUND,"",64,0,16)
        button.name = ["WatchCPU","WatchMemory","WatchDisk"][i]
        button.position = Vector2(239,169+i*70)
        button.size = Vector2(217,64)
        button.draw.connect(_row.bind(button,i))
        _rows.append(button)
    for i in Device.COLORS.size():
        var swatch := U.button(self,"",_choose.bind(i),U.CLEAR,Art.FOREGROUND,"",37,0,18)
        swatch.name = "Band"+str(i)
        swatch.tooltip_text = Device.STRAPS[i]+" band"
        swatch.position = Vector2(59+i*42,529)
        swatch.size = Vector2(37,37)
        swatch.draw.connect(_swatch.bind(swatch,i))
        _swatches.append(swatch)
    _wear = U.button(self,"",_toggle,U.MINT,U.DARK,"",47,13,24,18)
    _wear.name = "WearWatch"
    _wear.position = Vector2(285,517)
    _wear.size = Vector2(162,47)
    _watch.updated.connect(_refresh)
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
        b.accessibility_name = "%s   %s   %s" % [Data.LABELS[i],d.value(i),d.detail(i)]
        b.tooltip_text = ["Show CPU activity over the last minute","Show memory use over the last minute",
            "Show available space on the drive that stores your island"][i]
        b.queue_redraw()
    for i in _swatches.size():
        var b := _swatches[i]
        b.accessibility_name = b.tooltip_text + (" selected" if i == _band else "")
        b.queue_redraw()
    _wear.text = "Take off" if _watch.worn else "Wear watch"
    _wear.accessibility_name = _wear.text + "   ·   " + Device.STRAPS[_band]
    _wear.tooltip_text = "Remove the watch and hide live readings" if _watch.worn else "Show live readings on the island and at your desk"
    queue_redraw()


func _swatch(button: Button, i: int) -> void:
    var center := button.size * .5
    var tint: Color = Device.COLORS[i]
    var white := Art.foreground()
    var screen := _screen_color()
    if i == _band: button.draw_circle(center,17.,white,true,-1.,true)
    button.draw_circle(center,14.,screen,true,-1.,true)
    button.draw_circle(center,12.,tint,true,-1.,true)
    button.draw_arc(center,9.,-2.5,-.86,14,Color("ffffff66"),2.,true)
    if i == _band:
        button.draw_polyline(PackedVector2Array([center + Vector2(-6,0),center + Vector2(-2,4),center + Vector2(6,-4)]),
            white if i==3 else screen,2.6,true)


func _row(button: Button, i: int) -> void:
    var d: Data = _watch.readings
    var ink := Art.metric_color(i)
    if i == _metric:
        var shade := Color(ink,.13 if not button.is_hovered() else .2)
        Art.box(button,Rect2(Vector2.ZERO,button.size),shade,16)
    button.draw_circle(Vector2(15,22),4.,ink,true,-1.,true)
    Art.text(button,Vector2(27,28),Data.LABELS[i],17,ink,900)
    Art.text(button,Vector2(114,29),d.value(i),20 if i == 2 else 23,Art.foreground(),960,90,HORIZONTAL_ALIGNMENT_RIGHT)
    Art.text(button,Vector2(14,50),d.detail(i),14,Art.secondary(),730,195)


func _draw() -> void:
    if not _watch: return
    var d: Data = _watch.readings
    _hardware()
    Art.text(self,Vector2(65,139),"Puffin Watch",25,Art.foreground(),960)
    var system: String = d.system if d.system else OS.get_name()
    Art.text(self,Vector2(234,136),system+"   ·   "+_watch.app.ui.stamp.text,17,Art.secondary(),840,161,HORIZONTAL_ALIGNMENT_RIGHT)
    Art.rings(self,Vector2(142,270),76.,d.levels,_metric)
    _chart(d)
    Art.text(self,Vector2(64,520),Device.STRAPS[_band]+" band",15,Art.secondary(),840)
    Art.text(self,Vector2(258,508),"On your wrist" if _watch.worn else "Preview",14,Art.secondary(),780,216,HORIZONTAL_ALIGNMENT_CENTER)


func _chart(d: Data) -> void:
    var ink := Art.metric_color(_metric)
    Art.box(self,Rect2(55,387,401,100),Config.color("ui.watch","chart_background",TILE),23)
    var title: String = "Island storage" if _metric == 2 else Data.LABELS[_metric]+"  ·  Last minute"
    Art.text(self,Vector2(76,417),title,17,Art.foreground(),900)
    var value: float = d.levels[_metric]
    if value < 0.:
        Art.text(self,Vector2(76,460),"Taking a reading…" if d.serial < 2 and _watch.supported else "Reading unavailable",17,Art.secondary())
        return
    if _metric == 2:
        var remaining := Data.capacity(d.disk_available)+" available"
        Art.text(self,Vector2(254,417),remaining,16,ink,890,181,HORIZONTAL_ALIGNMENT_RIGHT)
        Art.box(self,Rect2(76,437,358,12),_screen_color(),6)
        if value > 0.: Art.box(self,Rect2(76,437,maxf(2.,358*value),12),ink,6)
        Art.text(self,Vector2(76,471),"Free to use on this volume",14,Art.secondary(),790)
        return
    var peak := value
    for level in d.history: peak = maxf(peak,level[_metric])
    Art.text(self,Vector2(290,417),"Peak %d%%" % roundi(peak*100.),16,ink,870,145,HORIZONTAL_ALIGNMENT_RIGHT)
    for y in [430.,450.,470.]:
        draw_dashed_line(Vector2(76,y),Vector2(434,y),Color("ffffff24"),1.,4.)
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
            draw_colored_polygon(PackedVector2Array([Vector2(last.x,473),last,at,Vector2(at.x,473)]),Color(ink,.135))
            draw_line(last,at,ink,2.8,true)
        last = at
    if last.is_finite():
        draw_circle(last,7.,Color(ink,.24),true,-1.,true)
        draw_circle(last,3.8,ink,true,-1.,true)


func _screen_color() -> Color:
    return Config.color("ui.watch","screen_background",SCREEN)


func _hardware() -> void:
    var band: Color = Device.COLORS[_band]
    Art.box(self,Rect2(116,0,276,686),band.darkened(.39),44)
    Art.box(self,Rect2(119,1,270,679),band,42)
    Art.box(self,Rect2(126,6,256,667),band.lightened(.19),36)
    Art.box(self,Rect2(128,9,252,662),band,34)
    for y in [18,608]:
        for x in range(148,364,5):
            draw_line(Vector2(x,y),Vector2(x,y+58),Color("00243118"),2.)
        for x in [138,370]:
            draw_dashed_line(Vector2(x,y+9),Vector2(x,y+54),Color("ffedc9ba"),2.,5.)
    for x in [216,254,292]:
        Art.box(self,Rect2(x-7,636,14,19),band.lightened(.48),7)
        Art.box(self,Rect2(x-7,634,14,18),band.darkened(.69),7)
    # Knurled brass crown, side button, rolled metal, dark seal and glass.
    Art.box(self,Rect2(481,202,35,69),Color("a05c32"),12)
    Art.box(self,Rect2(490,202,24,64),Color("ffc761"),9)
    for y in range(210,263,5):
        draw_line(Vector2(494,y),Vector2(513,y),Color("bc6b37"),1.6)
        draw_line(Vector2(498,y+2),Vector2(509,y+2),Color("fff3ba"),1.2)
    Art.box(self,Rect2(477,339,27,101),Color("a96e44"),10)
    Art.box(self,Rect2(475,338,27,96),Color("ffe1ad"),10)
    Art.box(self,Rect2(9,71,490,548),Color("846450"),109)
    Art.box(self,Rect2(9,66,490,546),Color("eebe81"),109)
    Art.box(self,Rect2(10,64,488,540),Color("fff7dd"),108)
    Art.box(self,Rect2(16,71,476,530),Color("ffd169"),103)
    Art.box(self,Rect2(19,75,470,522),Color("102029"),100)
    Art.box(self,Rect2(25,81,458,510),Color("34555b"),95)
    Art.box(self,Rect2(27,84,454,505),_screen_color(),94)
    draw_arc(Vector2(119,175),96.,PI+0.13,PI*1.5-.16,32,Color("ffffff30"),3.,true)
