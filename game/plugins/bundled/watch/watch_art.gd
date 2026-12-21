extends RefCounted
## The wrist, island widget and workspace shelf all use the same three measures.
const U = preload("res://ui/paint.gd")
const Config = U.Config
const Data = preload("res://plugins/bundled/watch/watch_readings.gd")
const FOREGROUND := &"watch.foreground"
const METRIC_KEYS := ["cpu_color","memory_color","disk_color"]
const METRIC_COLORS := [&"watch.cpu",&"watch.memory",&"watch.disk"]
const RING_TRACKS := [&"watch.cpu_track",&"watch.memory_track",&"watch.disk_track"]


static func foreground() -> Color:
    return U.color(U.config_color("ui.watch","foreground",FOREGROUND))


static func secondary() -> Color:
    return U.color(U.config_color("ui.watch","secondary",&"watch.secondary"))


static func metric_color(index: int) -> Color:
    return U.color(U.config_color("ui.watch",METRIC_KEYS[index],METRIC_COLORS[index]))


static func text(c: CanvasItem, at: Vector2, words: String, px: Variant, color: Color,
        weight: StringName = U.STRONG, width := -1., align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
    c.draw_string(U.font(weight),at,words,align,width,U.px(px) if px is StringName else px,color)


static func box(c: CanvasItem, rect: Rect2, color: Variant, radius: Variant) -> void:
    c.draw_style_box(U.plate(color,radius,0,0,0,U.CLEAR,0,false),rect)


static func pulse(c: CanvasItem, center: Vector2, scale: float, color: Color, rounded := false) -> void:
    var line := PackedVector2Array()
    for pt: Vector2 in [Vector2(-15,0),Vector2(-7,0),Vector2(-3,-9),Vector2(3,9),Vector2(7,0),Vector2(15,0)]:
        line.append(center + pt * scale)
    if not rounded:
        c.draw_polyline(line, color, maxf(1.5, 3.7 * scale), true)
        return
    var stroke := 3. * scale
    for i in range(1, line.size()):
        c.draw_line(line[i - 1], line[i], color, stroke, true)
    for pt in line:
        c.draw_circle(pt, stroke * .5, color, true, -1., true)


static func rings(c: CanvasItem, center: Vector2, radius: float, values: Vector3, selected := -1) -> void:
    var stroke := maxf(1.9, radius*.159)
    var highlight := U.color(&"watch.ring_highlight")
    for i in 3:
        var r := radius * (1. - i * .229)
        var width := stroke + (1.5 if selected == i else 0.)
        var ink := metric_color(i)
        var track := U.color(RING_TRACKS[i])
        meter_ring(c, center, r, width, values[i], ink, track, highlight if radius > 50. else Color.TRANSPARENT)
    if radius >= 28.: pulse(c,center,radius/59.,foreground())


static func meter_ring(c: CanvasItem, center: Vector2, radius: float, width: float, value: float,
        ink: Color, track: Color, highlight := Color.TRANSPARENT) -> void:
    var count := maxi(28, ceili(PI * radius * .6))
    c.draw_arc(center, radius, -PI * .5, TAU - PI * .5, count + 1, track, width, true)
    if value < 0.: return
    var finish := -PI * .5 + value * TAU
    var end := center + Vector2.from_angle(finish) * radius
    if value > .0001:
        c.draw_arc(center, radius, -PI * .5, finish, maxi(3, ceili(count * value) + 1), ink, width, true)
        c.draw_circle(center + Vector2.UP * radius, width * .5, ink, true, -1., true)
    c.draw_circle(end, width * .5, ink, true, -1., true)
    if highlight.a > 0.:
        c.draw_circle(end, width * .17, highlight, true, -1., true)
