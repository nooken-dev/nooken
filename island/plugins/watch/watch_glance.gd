extends Control
## A clock on the island, a smaller button in a working desktop. Hidden
## windows and app fullscreen never get a floating overlay.
const Face = preload("res://plugins/watch/watch_art.gd")
const Data = Face.Data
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
        if size.x <= 225.: return
        Face.rings(self, Vector2(48,52),32.,data.levels)
        Face.text(self,Vector2(98,40),_watch.app.ui.stamp.text,30,Face.foreground(),960)
        var words: String = _watch.app.ui.date.text
        var grip := get_parent().get_node("WidgetGrip") as Control
        var available := size.x - (40. if grip.visible else 18.) - 185.
        var width := Face.U.font(850).get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
        var px := floori(16. * minf(1., available / maxf(1., width)))
        Face.text(self,Vector2(185,37),words,px,Face.secondary(),850)
        draw_line(Vector2(98,49),Vector2(size.x-18.,49),Face.U.color(&"watch.glance_divider"),1.)
    else:
        Face.rings(self, Vector2(21,20),13.,data.levels)
    for i in 3:
        var x: float = (98.+i*62.) if _mode == CLOCK else (43.+i*46.)
        var y: float = 68. if _mode == CLOCK else 15.
        Face.text(self, Vector2(x,y),Data.SHORT[i],13 if _mode == CLOCK else 11,Face.metric_color(i),940)
        Face.text(self, Vector2(x,y+(21. if _mode == CLOCK else 17.)),data.value(i),
            (17 if i == 2 else 19) if _mode == CLOCK else 14,Face.foreground(),890)
