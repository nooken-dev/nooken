extends Control
## A clock on the island, a smaller button in a working desktop. Hidden
## windows and app fullscreen never get a floating overlay.
const Face = preload("res://plugins/watch/watch_art.gd")
const Data = Face.Data
const U = Face.U
enum { CLOCK, DESK, COMPACT }
var _watch
var _mode: int


func attach(watch, button: Button, mode: int) -> void:
    _watch = watch
    _mode = mode
    name = "Glance"
    mouse_filter = MOUSE_FILTER_IGNORE
    button.add_child(self)
    Face.U.fill(self)
    _watch.updated.connect(_changed)
    Face.U.watch_draw(self)
    if mode == CLOCK: _watch.app.ui.widgets.presentation_changed.connect(queue_redraw)
    _changed()


func _changed() -> void:
    var data: Data = _watch.readings
    var button: Button = get_parent()
    var tip: String = "Puffin Watch"
    if _mode == CLOCK: tip += "    " + _watch.app.ui.key_hint("watch","H")
    if data.system: tip += "    ·    " + data.system
    button.tooltip_text = tip + "\n" + data.summary()
    button.accessibility_name = button.tooltip_text
    queue_redraw()


func _draw() -> void:
    var data: Data = _watch.readings
    if _mode == COMPACT:
        Face.rings(self,size*.5,13.,data.levels)
        return
    if _mode == CLOCK:
        _draw_clock(data)
        return
    var leading := U.px(U.TOOL)
    var center := Vector2(leading * .5,size.y * .5)
    var radius := minf(leading,size.y) * .33
    draw_circle(center,radius + U.px(U.XXS),U.color(&"watch.clock_background"),true,-1.,true)
    Face.rings(self,center,radius,data.levels)
    for i in 3:
        var x := leading + i * ((size.x - leading) / 3.5)
        Face.text(self,Vector2(x,size.y * .39),Data.SHORT[i],U.MICRO,U.foreground(U.PINE),U.HEAVY)
        Face.text(self,Vector2(x,size.y * .81),data.value(i),U.CAPTION,U.foreground(U.INK),U.HEAVY)


func _draw_clock(data: Data) -> void:
    var widgets = _watch.app.ui.widgets
    var compact: bool = widgets.compact
    var themed: bool = widgets.game_style
    var small := size.x < U.px(U.PICKER) + U.px(U.TOOL)
    var large := size.x >= U.px(U.WIDGET_ILLUSTRATED_WIDTH) + U.px(U.TOOL)
    var ink := U.foreground(U.INK) if themed else Face.foreground()
    var muted := U.foreground(U.SOFT) if themed else Face.secondary()
    var pad := U.px(U.SM if small else U.LG)
    var leading := float(pad)
    if not small and not compact:
        leading = minf(size.x * .3, U.px(U.WIDGET_LEADING))
        var radius := minf(U.px(U.WIDGET_RING), leading * .38)
        var center := Vector2(leading * .5, size.y * .5)
        if themed: draw_circle(center, radius + U.px(U.SNUG), U.color(&"watch.clock_background"), true, -1., true)
        Face.rings(self, center, radius, data.levels)
    var right := size.x - pad
    if not compact:
        var baseline := size.y * .39
        var time: String = _watch.app.ui.stamp.text
        var clock_size := mini(U.px(U.HEADING if small else U.TITLE), floori(size.y * .3))
        Face.text(self, Vector2(leading, baseline), time, clock_size, ink, U.HEAVY)
        var words: String = _watch.app.ui.date.text
        var date_width := U.font(U.STRONG).get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, U.px(U.SMALL)).x
        var time_width := U.font(U.HEAVY).get_string_size(time, HORIZONTAL_ALIGNMENT_LEFT, -1, clock_size).x
        if date_width + time_width + U.px(U.SM) <= right - leading:
            Face.text(self, Vector2(right - date_width, baseline - U.px(U.XXS)), words, U.SMALL, muted)
        var divider := U.color(U.FOG if themed else &"watch.glance_divider")
        draw_line(Vector2(leading, size.y * .48), Vector2(right, size.y * .48), divider, U.px(U.RULE))
    var top := size.y * (.39 if compact else .67)
    var bottom := size.y * .875
    var count := 4 if large and data.threads > 0 else 3
    var cell := (right - leading) / (count + .3)
    for i in count:
        var x := leading + cell * (i + (.3 if i > 2 else 0.))
        var label: String = Data.SHORT[i] if i < 3 else "CPUs"
        var accent := U.foreground(U.PINE) if themed else (Face.metric_color(i) if i < 3 else muted)
        Face.text(self, Vector2(x, top), label, U.MICRO, accent, U.HEAVY)
        var reading := data.value(i) if i < 3 else str(data.threads)
        var px := U.px(U.CAPTION if small else U.BODY)
        var needed := U.font(U.HEAVY).get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
        var available := cell * (1.3 if i == 2 else 1.) - U.px(U.XXS)
        if needed > available: px = floori(px * available / needed)
        Face.text(self, Vector2(x, bottom), reading, px, ink, U.HEAVY)
