extends Control
## Painted turntable for the radio. Rotation follows the recording's speed,
## and the pickup tracks the real playhead from edge to centre.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
var spindle := .0
var progress := .0
var playing := false
var speed := 1.
var _clock := .0
var accent := U.TANGERINE
var _rpm := 33.333
var _refresh_interval := 1. / 40.
var _groove := Color("35515a")
var _ink := Color("112932")
var _rim := Color("719891")


func _init():
    custom_minimum_size = Vector2(286, 242)
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
    _apply_config()
    Config.watch(self, ["media.turntable"], _apply_config)


func _apply_config() -> void:
    _rpm = Config.number("media.turntable", "rpm", 33.333, 0., 120.)
    _refresh_interval = 1. / Config.number("media.turntable", "animation_fps", 40., 10., 120.)
    _groove = Config.color("media.turntable", "groove_color", Color("35515a"))
    _ink = Config.color("media.turntable", "vinyl_color", Color("112932"))
    _rim = Config.color("media.turntable", "rim_color", Color("719891"))
    queue_redraw()


func _process(delta):
    if playing:
        spindle = fposmod(spindle + TAU * delta * speed * _rpm / 60., TAU)
        _clock += delta
        if _clock > _refresh_interval:
            _clock = .0
            queue_redraw()


func sync(m):
    var running: bool = m.ready() and not m.waiting()
    var fraction: float = m.position() / maxf(1., m.length())
    if running != playing or absf(fraction - progress) > .001 or speed != m.rate:
        playing = running
        progress = fraction
        speed = m.rate
        queue_redraw()


func _draw():
    var root := size * .5 - Vector2(143, 121)
    var c := root + Vector2(118, 118)
    var offset := Vector2(0., 4.)
    var metal := Color("b7d4c9")
    var copper := Color("ffd7a0")
    draw_circle(c + offset, 111., _ink, true, -1., true)
    draw_circle(c, 111., _rim, true, -1., true)
    draw_circle(c, 107., _ink, true, -1., true)
    for n in 12:
        draw_arc(c, 45. + 5. * n, .0, TAU, 120, _groove, .7, true)
    for turn in [0., PI]:
        for band in [.0, .19]:
            draw_arc(c, 76., turn + .25 + band, turn + .382 + band, 15, Color("bbf7eb17"), 54., true)
    draw_circle(c, 41., accent, true, -1., true)
    draw_arc(c, 37., .0, TAU, 90, Color("fff2adbe"), 1.1, true)
    # Rising sun, sea and a tiny spindle washer on the paper label.
    draw_set_transform(c, spindle)
    draw_circle(Vector2(.0, -18), 10., U.SUN, true, -1., true)
    for n in 3:
        var strip := PackedVector2Array()
        for i in range(-19, 20):
            strip.append(Vector2(i, 9. + n * 5. + 1.5 * sin(.27 * i)))
        draw_polyline(strip, U.PAPER, 1.8, true)
    draw_set_transform(Vector2.ZERO)
    draw_circle(c, 6., _ink, true, -1., true)
    draw_circle(c, 3., metal, true, -1., true)
    var pivot := root + Vector2(246, 36)
    var needle := c + Vector2(85. - 49. * progress, 32.)
    var end := pivot.lerp(needle, .69) + Vector2(11., 8.)
    draw_circle(pivot + offset, 21., _ink, true, -1., true)
    draw_circle(pivot, 21., _rim, true, -1., true)
    draw_circle(pivot, 15., U.DARK, true, -1., true)
    for shift in [offset, Vector2.ZERO]:
        var color: Color = Color("0c192499") if shift else metal
        draw_polyline(PackedVector2Array([pivot + shift, end + shift, needle + shift]), color, 6.5, true)
    draw_circle(pivot, 6., copper, true, -1., true)
    draw_line(needle + Vector2(-4., 3.), needle + Vector2(10., -11.), U.TANGERINE, 12., true)
    var light := root + Vector2(253, 211)
    draw_circle(light, 11., _ink, true, -1., true)
    draw_circle(light, 6., U.SUN if playing else U.SOFT, true, -1., true)
