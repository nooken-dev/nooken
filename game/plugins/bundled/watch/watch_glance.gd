extends Control
## A compact set of Watch readings in the desktop dock.
const Face = preload("res://plugins/bundled/watch/watch_art.gd")
const Data = Face.Data
const U = Face.U
enum { DESK, COMPACT }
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
    var tip: String = L10n.text("Landside Watch")
    if data.system: tip += "    ·    " + data.system
    button.tooltip_text = tip + "\n" + data.summary()
    button.accessibility_name = button.tooltip_text
    queue_redraw()


func _draw() -> void:
    var data: Data = _watch.readings
    if _mode == COMPACT:
        Face.rings(self,size*.5,13.,data.levels)
        return
    var leading := U.px(U.TOOL)
    var center := Vector2(leading * .5,size.y * .5)
    var radius := minf(leading,size.y) * .33
    draw_circle(center,radius + U.px(U.XXS),U.color(&"watch.widget_dial"),true,-1.,true)
    Face.rings(self,center,radius,data.levels)
    for i in 3:
        var x := leading + i * ((size.x - leading) / 3.5)
        Face.text(self,Vector2(x,size.y * .39),Data.SHORT[i],U.MICRO,U.foreground(U.PINE),U.HEAVY)
        Face.text(self,Vector2(x,size.y * .81),data.value(i),U.CAPTION,U.foreground(U.INK),U.HEAVY)
