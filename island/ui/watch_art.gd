extends RefCounted
## The wrist, clock and workspace shelf all use the same three measures.
const U = preload("res://ui/paint.gd")
const Config = U.Config
const Data = preload("res://devices/watch_readings.gd")
const INK := Color("102f36")
const SOFT := Color("adc9c6")
const FOREGROUND := Color("fff9eb")
const METRIC_KEYS := ["cpu_color","memory_color","disk_color"]


static func foreground() -> Color:
    return Config.color("ui.watch","foreground",FOREGROUND)


static func secondary() -> Color:
    return Config.color("ui.watch","secondary",SOFT)


static func metric_color(index: int) -> Color:
    return Config.color("ui.watch",METRIC_KEYS[index],Data.COLORS[index])


static func text(c: CanvasItem, at: Vector2, words: String, px: int, color: Color,
        weight := 850, width := -1., align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
    c.draw_string(U.font(weight),at,words,align,width,px,color)


static func box(c: CanvasItem, rect: Rect2, color: Color, radius: int) -> void:
    c.draw_style_box(U.plate(color,radius),rect)


static func pulse(c: CanvasItem, center: Vector2, scale: float, color: Color) -> void:
    var line := PackedVector2Array()
    for pt: Vector2 in [Vector2(-15,0),Vector2(-7,0),Vector2(-3,-9),Vector2(3,9),Vector2(7,0),Vector2(15,0)]:
        line.append(center + pt * scale)
    c.draw_polyline(line,color,maxf(1.5,3.7 * scale),true)


static func rings(c: CanvasItem, center: Vector2, radius: float, values: Vector3, selected := -1) -> void:
    var stroke := maxf(1.9, radius*.159)
    var background := Config.color("ui.watch","ring_track",INK)
    var highlight := foreground()
    for i in 3:
        var r := radius * (1. - i * .229)
        var width := stroke + (1.5 if selected == i else 0.)
        var ink := metric_color(i)
        var track := ink.lerp(background,.82)
        var count := maxi(28,ceili(PI * r * .6))
        c.draw_arc(center,r,-PI*.5,TAU-PI*.5,count+1,track,width,true)
        if values[i] < 0.: continue
        var finish := -PI*.5 + values[i]*TAU
        var start := center + Vector2.UP*r
        var end := center + Vector2.from_angle(finish)*r
        if values[i] > .0001:
            c.draw_arc(center,r,-PI*.5,finish,maxi(3,ceili(count*values[i])+1),ink,width,true)
            c.draw_circle(start,width*.5,ink,true,-1.,true)
        c.draw_circle(end,width*.5,ink,true,-1.,true)
        if radius > 50.:
            c.draw_circle(end,width*.17,highlight,true,-1.,true)
    if radius >= 28.: pulse(c,center,radius/59.,highlight)
