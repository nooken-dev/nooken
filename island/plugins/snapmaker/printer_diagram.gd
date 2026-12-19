extends Control
## The U1 enclosure and its four side-mounted spools, painted from a live reading.
const U := preload("res://ui/paint.gd")
const Reading := preload("res://plugins/snapmaker/reading.gd")
const FRAME := &"plugins.puffin.snapmaker.widget_shell"
const TRIM := &"plugins.puffin.snapmaker.widget_trim"
const CHAMBER := &"plugins.puffin.snapmaker.widget_chamber"
const FLANGE := &"plugins.puffin.snapmaker.widget_spool_flange"
const RIM := &"plugins.puffin.snapmaker.widget_spool_rim"
const WINDING := &"plugins.puffin.snapmaker.widget_spool_unknown"
const EXTENT := Vector2(136, 105)
const MOUNTS := [Vector2(20, 46), Vector2(20, 78), Vector2(116, 46), Vector2(116, 78)]

var _reading: Reading
var _signal := &"hud_widgets.muted"
var _body: StyleBoxFlat
var _door: StyleBoxFlat
var _screen: StyleBoxFlat


func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _body = U.plate(FRAME, U.R_CHIP, 0, 0, 0, TRIM, U.RULE)
    _door = U.plate(CHAMBER, U.R_TRACK)
    _screen = U.plate(CHAMBER, U.R_TRACK)
    resized.connect(queue_redraw)
    U.watch_draw(self)


func show_reading(reading: Reading, status_paint: StringName) -> void:
    _reading = reading
    _signal = status_paint
    queue_redraw()


func _draw() -> void:
    if not _reading or size.x <= 0 or size.y <= 0: return
    var scale_factor := minf(size.x / EXTENT.x, size.y / EXTENT.y)
    draw_set_transform((size - EXTENT * scale_factor) * .5, 0., Vector2.ONE * scale_factor)
    var active := _reading.active_tool if _reading.working() else -1
    var accent := U.color(_signal)
    var trim := U.color(TRIM)
    for index in MOUNTS.size():
        var mount: Vector2 = MOUNTS[index]
        var tube := accent if active == index else trim
        draw_line(mount, Vector2(38 if index < 2 else 98, mount.y), tube, 2., true)
        var inlet := 48. + index * 13.
        var points := PackedVector2Array([Vector2(inlet - 3, 30), Vector2(inlet - 3, 15),
            Vector2(inlet - 2, 11), Vector2(inlet, 9), Vector2(inlet + 2, 11),
            Vector2(inlet + 3, 15), Vector2(inlet + 3, 30)])
        draw_polyline(points, tube, 1.5, true)
    _draw_enclosure(accent, trim)
    for index in MOUNTS.size():
        _draw_spool(index, _reading.spools[index], active == index, accent)


func _draw_enclosure(accent: Color, trim: Color) -> void:
    var chamber := U.color(CHAMBER)
    draw_line(Vector2(42, 95), Vector2(94, 95), Color(chamber, .65), 5., true)
    draw_style_box(_body, Rect2(35, 28, 66, 65))
    draw_style_box(_door, Rect2(42, 46, 52, 41))
    draw_line(Vector2(46, 53), Vector2(90, 53), trim, 1.5, true)
    for index in 4:
        draw_rect(Rect2(48. + index * 10., 51., 5., 6.), U.color(FLANGE))
    draw_line(Vector2(67, 55), Vector2(67, 65), trim, 1.5, true)
    draw_rect(Rect2(63, 57, 8, 6), U.color(FRAME))
    draw_circle(Vector2(67, 65), 1.2, accent, true, -1., true)
    var bed := PackedVector2Array([Vector2(47, 80), Vector2(54, 74), Vector2(82, 74), Vector2(89, 80)])
    draw_colored_polygon(bed, trim)
    draw_line(Vector2(47, 81), Vector2(89, 81), U.color(FLANGE), 2., true)
    draw_line(Vector2(90, 64), Vector2(90, 71), trim, 1.5, true)
    draw_style_box(_screen, Rect2(74, 33, 20, 10))
    draw_circle(Vector2(78, 38), 1.35, accent, true, -1., true)
    draw_line(Vector2(81, 37), Vector2(90, 37), accent, 1., true)
    draw_line(Vector2(81, 40), Vector2(87, 40), trim, 1., true)


func _draw_spool(index: int, spool: Reading.Spool, active: bool, accent: Color) -> void:
    var center: Vector2 = MOUNTS[index]
    var flange := U.color(FLANGE)
    var rim := U.color(RIM)
    var hub := U.color(CHAMBER)
    if active:
        draw_circle(center, 16.5, Color(accent, .18), true, -1., true)
        draw_arc(center, 15.8, 0., TAU, 48, accent, 1.4, true)
    var depth := Vector2(3.5 if index < 2 else -3.5, 0)
    draw_circle(center + depth, 12.5, flange, true, -1., true)
    draw_arc(center + depth, 12.1, 0., TAU, 40, Color(rim, .38), 1., true)
    draw_circle(center, 12.5, flange, true, -1., true)
    if not spool.empty:
        var shades := spool.colours if not spool.colours.is_empty() else PackedColorArray([U.color(WINDING)])
        var turn := TAU / shades.size()
        for band in shades.size():
            var start := -PI * .5 + band * turn
            var finish := start + turn
            var filament := shades[band]
            draw_arc(center, 8.5, start, finish, 40, filament, 5., true)
            draw_arc(center, 9.6, start, finish, 40, filament.lerp(rim, .28), .8, true)
            draw_arc(center, 7.2, start, finish, 40, filament.darkened(.20), .7, true)
    draw_arc(center, 12., 0., TAU, 40, Color(rim, .62), 1., true)
    draw_circle(center, 5.9, hub, true, -1., true)
    draw_string(U.font(U.HEAVY), center + Vector2(-6, 3.4), str(index + 1),
        HORIZONTAL_ALIGNMENT_CENTER, 12., 9, U.color(&"hud_widgets.ink" if active else RIM))
