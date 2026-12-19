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
    var leading := float(U.px(U.WIDGET_LEADING))
    if _mode == CLOCK:
        if size.x <= 225.: return
        Face.rings(self, Vector2(leading * .5, size.y * .5), U.px(U.WIDGET_RING),data.levels)
        Face.text(self,Vector2(leading,40),_watch.app.ui.stamp.text,U.TITLE,Face.foreground(),U.HEAVY)
        var words: String = _watch.app.ui.date.text
        var grip := get_parent().get_node("WidgetGrip") as Control
        var available := size.x - (40. if grip.visible else 18.) - 185.
        var width := U.font(U.STRONG).get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, U.px(U.SMALL)).x
        var px := floori(U.px(U.SMALL) * minf(1., available / maxf(1., width)))
        Face.text(self,Vector2(185,37),words,px,Face.secondary(),U.STRONG)
        draw_line(Vector2(leading,49),Vector2(size.x-U.px(U.LG),49),Face.U.color(&"watch.glance_divider"),U.px(U.RULE))
    else:
        Face.rings(self, Vector2(21,20),13.,data.levels)
    for i in 3:
        var x: float = (leading+i*62.) if _mode == CLOCK else (43.+i*46.)
        var y: float = 68. if _mode == CLOCK else 15.
        Face.text(self, Vector2(x,y),Data.SHORT[i],U.MICRO,Face.metric_color(i),U.HEAVY)
        Face.text(self, Vector2(x,y+(21. if _mode == CLOCK else 17.)),data.value(i),
            (U.SMALL if i == 2 else U.BODY) if _mode == CLOCK else U.CAPTION,Face.foreground(),U.HEAVY)
