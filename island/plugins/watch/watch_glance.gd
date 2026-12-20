extends Control
## System readings on the island, a smaller button in a working desktop. Hidden
## windows and app fullscreen never get a floating overlay.
const Face = preload("res://plugins/watch/watch_art.gd")
const Data = Face.Data
const U = Face.U
enum { HUD, DESK, COMPACT }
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
    if mode == HUD: _watch.app.ui.widgets.presentation_changed.connect(queue_redraw)
    _changed()


func _changed() -> void:
    var data: Data = _watch.readings
    var button: Button = get_parent()
    var tip: String = "Puffin Watch"
    if _mode == HUD: tip += "    " + _watch.app.ui.key_hint("watch","H")
    if data.system: tip += "    ·    " + data.system
    button.tooltip_text = tip + "\n" + data.summary()
    if _mode == HUD:
        var gpu := data.gpu_value() if data.gpu_percent >= 0. else "Unavailable"
        button.tooltip_text += "\nGPU   " + gpu
    button.accessibility_name = button.tooltip_text
    queue_redraw()


func _draw() -> void:
    var data: Data = _watch.readings
    if _mode == COMPACT:
        Face.rings(self,size*.5,13.,data.levels)
        return
    if _mode == HUD:
        _draw_hud(data)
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


func _draw_hud(data: Data) -> void:
    var widgets = _watch.app.ui.widgets
    var compact: bool = widgets.compact
    var themed: bool = widgets.game_style
    var narrow := size.x < U.px(U.WIDGET_WIDTH) or compact
    var ink := U.foreground(U.INK) if themed else Face.foreground()
    var pad := U.px(U.SM if narrow else U.LG)
    var leading := float(pad)
    if not narrow:
        leading = U.px(U.WIDGET_LEADING)
        var radius := minf(U.px(U.WIDGET_RING), size.y * .4)
        var center := Vector2(leading * .5, size.y * .5)
        if themed: draw_circle(center, radius + U.px(U.XXS), U.color(&"watch.clock_background"), true, -1., true)
        Face.rings(self, center, radius, data.levels)

    var font := U.font(U.HEAVY)
    var label_px := U.px(U.MICRO)
    var value_px := U.px(U.CAPTION if narrow else U.BODY)
    var line := font.get_height(label_px)
    var top := (size.y - line - font.get_height(value_px)) * .5
    var label_y := top + font.get_ascent(label_px)
    var value_top := top + line
    var cell := maxf(1., size.x - leading - pad) / 4.5
    var labels := ["CPU", "RAM", "GPU", "DISK"]
    var values := [data.value(0), data.value(1), data.gpu_value(), data.value(2)]
    var accents: Array[Color] = [Face.metric_color(0), Face.metric_color(1), U.color(&"watch.gpu"), Face.metric_color(2)]
    for i in labels.size():
        var x := leading + cell * i
        var accent := U.foreground(U.PINE) if themed else accents[i]
        Face.text(self, Vector2(x, label_y), labels[i], label_px, accent, U.HEAVY)
        var available := maxf(1., cell * (1.5 if i == 3 else 1.) - U.px(U.XXS))
        var needed := font.get_string_size(values[i], HORIZONTAL_ALIGNMENT_LEFT, -1, value_px).x
        var fit := mini(value_px, maxi(1, floori(value_px * available / needed)))
        Face.text(self, Vector2(x, value_top + font.get_ascent(fit)), values[i], fit, ink, U.HEAVY)
