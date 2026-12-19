extends Control
## The arc shows how much of the visible tailnet is online.
const U := preload("res://ui/paint.gd")
const INK := &"hud_widgets.ink"
const MUTED := &"hud_widgets.muted"

var _connected := false
var _online := 0
var _total := 0


func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    U.watch_draw(self)


func readings(connected: bool, online: int, total: int) -> void:
    _connected = connected
    _online = online
    _total = total
    queue_redraw()


func _draw() -> void:
    var center := Vector2(size.x * .5, size.y * .5)
    var start := -PI * .5
    var radius := float(U.px(U.WIDGET_RING))
    var line := float(U.px(U.RIM))
    draw_arc(center, radius, start, start + TAU, 60, U.color(&"hud_widgets.track"), line, true)
    if _online > 0 and _connected:
        var finish := start + TAU * float(_online) / _total
        var active := U.color(&"hud_widgets.online")
        draw_arc(center, radius, start, finish, 60, active, line, true)
        draw_circle(center + Vector2.from_angle(finish) * radius, line * .5, active, true, -1., true)
    var count := "%d/%d" % [_online, _total] if _connected and _total else ("0" if _connected else "—")
    var caption := "online" if _connected and _total else "devices"
    var font := U.font(U.HEAVY)
    var width := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, U.px(U.HEADING)).x
    var px := floori(U.px(U.HEADING) * minf(1., 54. / maxf(1., width)))
    draw_string(font, center + Vector2(-29, 3), count, HORIZONTAL_ALIGNMENT_CENTER, 58, px, U.color(INK))
    draw_string(U.font(U.STRONG), center + Vector2(-29, 17), caption, HORIZONTAL_ALIGNMENT_CENTER, 58, U.px(U.MICRO), U.color(MUTED))
