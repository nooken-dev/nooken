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
var _groove: Variant = U.config_color("media.turntable", "groove_color", &"media.record_groove")
var _ink: Variant = U.config_color("media.turntable", "vinyl_color", &"media.record_vinyl")
var _rim: Variant = U.config_color("media.turntable", "rim_color", &"media.record_rim")


func _init():
    custom_minimum_size = Vector2(286, 242)
    mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
    _apply_config()
    Config.watch(self, ["media.turntable"], _apply_config)
    U.watch_draw(self)


func _apply_config() -> void:
    _rpm = Config.number("media.turntable", "rpm", 33.333, 0., 120.)
    _refresh_interval = 1. / Config.number("media.turntable", "animation_fps", 40., 10., 120.)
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
    var metal := U.color(&"media.record_metal")
    var vinyl := U.color(_ink)
    var rim := U.color(_rim)
    var grooves := U.color(_groove)
    var reflection := U.color(&"media.record_reflection")
    draw_circle(c + offset, 111., vinyl, true, -1., true)
    draw_circle(c, 111., rim, true, -1., true)
    draw_circle(c, 107., vinyl, true, -1., true)
    for n in 12:
        draw_arc(c, 45. + 5. * n, .0, TAU, 120, grooves, .7, true)
    for turn in [0., PI]:
        for band in [.0, .19]:
            draw_arc(c, 76., turn + .25 + band, turn + .382 + band, 15, reflection, 54., true)
    draw_circle(c, 41., U.color(accent), true, -1., true)
    draw_arc(c, 37., .0, TAU, 90, U.color(&"media.record_label_ring"), 1.1, true)
    # Rising sun, sea and a tiny spindle washer on the paper label.
    draw_set_transform(c, spindle)
    draw_circle(Vector2(.0, -18), 10., U.color(&"media.record_label_sun"), true, -1., true)
    var wave := U.color(&"media.record_label_waves")
    for n in 3:
        var strip := PackedVector2Array()
        for i in range(-19, 20):
            strip.append(Vector2(i, 9. + n * 5. + 1.5 * sin(.27 * i)))
        draw_polyline(strip, wave, 1.8, true)
    draw_set_transform(Vector2.ZERO)
    draw_circle(c, 6., vinyl, true, -1., true)
    draw_circle(c, 3., metal, true, -1., true)
    var pivot := root + Vector2(246, 36)
    var needle := c + Vector2(85. - 49. * progress, 32.)
    var end := pivot.lerp(needle, .69) + Vector2(11., 8.)
    draw_circle(pivot + offset, 21., vinyl, true, -1., true)
    draw_circle(pivot, 21., rim, true, -1., true)
    draw_circle(pivot, 15., U.color(&"media.record_pivot"), true, -1., true)
    for shift in [offset, Vector2.ZERO]:
        var color := U.color(&"media.record_arm_shadow") if shift else metal
        draw_polyline(PackedVector2Array([pivot + shift, end + shift, needle + shift]), color, 6.5, true)
    draw_circle(pivot, 6., U.color(&"media.record_pivot_pin"), true, -1., true)
    draw_line(needle + Vector2(-4., 3.), needle + Vector2(10., -11.), U.color(&"media.record_needle"), 12., true)
    var light := root + Vector2(253, 211)
    draw_circle(light, 11., vinyl, true, -1., true)
    draw_circle(light, 6., U.color(&"media.record_power_on" if playing else &"media.record_power_off"), true, -1., true)
