extends Control
## The Gideon Bay chart, drawn as the original Atrium town map drew it: the sea, the office
## island, both bridges, the street grid, every plot, the chosen route and where you are.
## Full charts show the whole bay with a marker per stop; mini charts follow the player.

signal chosen(id: String)

const Town := preload("town.gd")
const U := preload("res://ui/paint.gd")
## The whole bay in chart space (u = -x, v = -z, so the town is north, at the top).
const BAY := Rect2(-128., -266., 250., 280.)
const SEA := Color("#88cfdf")
const WAVE := Color("#d3f3ee")
const LAND := Color("#bcd595")
const SAND := Color("#ffe5ad")
const ROAD := Color("#fff9e3")
const ROUTE := Color("#1467d1")
const YOU := Color("#1768db")
const GOAL := Color("#ffad36")
const MARKER := 9.4

var mini := false
## The player in the original's metres, and the way they face (the place's heading).
var player := Vector2(3., 8.08)
var heading := 0.
var selected := ""
var route := PackedVector2Array()
var _lots := Town.lots()
var _places := Town.places()
var _hover := ""
var _scale := 1.
var _offset := Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE if mini else Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func show_state(at: Vector2, facing: float, chosen_id: String, path: PackedVector2Array) -> void:
	if at == player and facing == heading and chosen_id == selected and path == route: return
	player = at
	heading = facing
	selected = chosen_id
	route = path
	queue_redraw()


func view() -> Rect2:
	if not mini: return BAY
	var span := 122. if player.y > 50. else 104.
	var tall := span * size.y / maxf(size.x, 1.)
	return Rect2(Vector2(-player.x, -player.y) - Vector2(span * .5, tall * .55), Vector2(span, tall))


func _fit() -> void:
	var area := view()
	var k := size / area.size
	_scale = minf(k.x, k.y) if not mini else maxf(k.x, k.y)
	_offset = (size - area.size * _scale) * .5 - area.position * _scale


## Local pixels for a point in the original's metres.
func point(raw: Vector2) -> Vector2:
	return Vector2(-raw.x, -raw.y) * _scale + _offset


func raw_at(local: Vector2) -> Vector2:
	var uv := (local - _offset) / _scale
	return Vector2(-uv.x, -uv.y)


func _rect(x0: float, z0: float, x1: float, z1: float) -> Rect2:
	var a := point(Vector2(x0, z0))
	var b := point(Vector2(x1, z1))
	return Rect2(a.min(b), (a - b).abs())


func _box(area: Rect2, fill: Color, radius := 0., edge := Color.TRANSPARENT, width := 0.) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(int(radius * _scale))
	style.anti_aliasing = true
	if width > 0.:
		style.border_color = edge
		style.set_border_width_all(maxi(1, int(round(width * _scale))))
	style.draw(get_canvas_item(), area)


func _ellipse(centre: Vector2, rx: float, rz: float, fill: Color, edge: Color, width: float) -> void:
	var points := PackedVector2Array()
	for i in 49:
		var a := TAU * i / 48.
		points.append(point(centre + Vector2(cos(a) * rx, sin(a) * rz)))
	if fill.a > 0.: draw_colored_polygon(points, fill)
	if width > 0.: draw_polyline(points, edge, maxf(1., width * _scale), true)


func _line(points: Array, colour: Color, width: float) -> void:
	var line := PackedVector2Array()
	for p: Vector2 in points: line.append(point(p))
	var w := maxf(1., width * _scale)
	draw_polyline(line, colour, w, true)
	# Round the ends and the bends, as the SVG did.
	for p in line: draw_circle(p, w * .5, colour, true, -1., true)


func _draw() -> void:
	_fit()
	draw_rect(Rect2(Vector2.ZERO, size), SEA)
	_waves()
	_box(_rect(-109., 60., 115., 252.), LAND, 30., SAND, 5.)
	_ellipse(Vector2(3., 34.), 26.3, 19.4, Color("#a5cc84"), Color("#ffe0a9"), 2.2)
	_ellipse(Vector2(3., 34.), 18., 13., Color.TRANSPARENT, Color("#fff8df"), 5.4)
	_box(_rect(-12., -9., 12., 10.), Color("#d49455"), 3., Color("#fff1c8"), 1.8)
	_box(_rect(12., -6., 49., 20.), Color("#8ea4a1"), 2., Color("#ffe4ac"), 1.6)
	_box(_rect(37., -10., 49., 56.), Color("#536b70"), 1., Color("#ffe4ac"), 1.6)
	var dash := -8.
	while dash < 54.:
		draw_line(point(Vector2(43., dash)), point(Vector2(43., dash + 2.)), ROAD, maxf(1., _scale))
		dash += 4.
	_line([Vector2(3., 14.), Vector2(11., 14.), Vector2(14., 11.), Vector2(36., 11.)], ROAD, 5.)
	_line([Vector2(Town.BRIDGE_X, 11.), Vector2(Town.BRIDGE_X, 76.)], ROAD, 2. * Town.BRIDGE_HALF)
	_helipad()
	_line([Vector2(3., 6.), Vector2(3., 76.)], ROAD, 6.9)
	for n in Town.AVENUES: _line([Vector2(n, 76.), Vector2(n, 236.)], ROAD, 7.6)
	for n in Town.STREETS: _line([Vector2(-93., n), Vector2(99., n)], ROAD, 7.6)
	for p in _lots: _plot(p)
	if route.size() > 1: _line(Array(route), ROUTE, 3.15)
	if selected:
		var stop := Town.find(selected)
		if stop:
			var target := point(Town.nearest_street(stop))
			draw_circle(target, 3.9 * _scale, GOAL, true, -1., true)
			draw_circle(target, 3.9 * _scale, Color.WHITE, false, maxf(1., 1.36 * _scale), true)
	if not mini:
		for p in _places: _marker(p)
	_you()
	if not mini: _labels()


func _waves() -> void:
	var area := view()
	var start := (area.position / Vector2(15., 16.)).floor()
	var end := (area.end / Vector2(15., 16.)).ceil()
	var width := maxf(1., .6 * _scale)
	for j in range(int(start.y), int(end.y) + 1):
		for i in range(int(start.x), int(end.x) + 1):
			var origin := Vector2(i * 15. + 2., j * 16. + 7.)
			var wave := PackedVector2Array()
			for k in 9:
				var t := k / 8.
				wave.append((origin + Vector2(8. * t, sin(t * TAU) * .9)) * _scale + _offset)
			draw_polyline(wave, WAVE, width, true)


func _helipad() -> void:
	var c := point(Town.HELIPAD)
	_box(_rect(Town.HELIPAD.x - 7., Town.HELIPAD.y - 7., Town.HELIPAD.x + 7., Town.HELIPAD.y + 7.), Color("#536b70"), 1.)
	draw_arc(c, 5.6 * _scale, 0., TAU, 32, Color("#ffca53"), maxf(1., _scale), true)
	var h := 2. * _scale
	var w := maxf(1., 1.5 * _scale)
	draw_line(c + Vector2(-h, -1.5 * h), c + Vector2(-h, 1.5 * h), ROAD, w)
	draw_line(c + Vector2(h, -1.5 * h), c + Vector2(h, 1.5 * h), ROAD, w)
	draw_line(c + Vector2(-h, 0.), c + Vector2(h, 0.), ROAD, w)


func _plot(p: Dictionary) -> void:
	var at := Town.at(p)
	var green: bool = p.kind in ["fair", "playground", "garden", "court", "empty"]
	var ground := Color("#88bd76") if green else (Color("#99aa75") if p.kind in ["army", "hangar"] else Color("#e8ce9c"))
	_box(_rect(at.x - 11., at.y - 11., at.x + 11., at.y + 11.), ground, 2.8)
	var tone := Town.colour(p)
	_box(_rect(at.x - 8., at.y - 8., at.x - 1.5, at.y + 7.6), Color(tone, .36), 1.4)
	_box(_rect(at.x + 1.8, at.y - 8., at.x + 8.3, at.y), Color(tone, .4), 1.)
	if mini:
		draw_circle(point(at), 3.35 * _scale, tone, true, -1., true)
		draw_circle(point(at), 3.35 * _scale, ROAD, false, maxf(1., _scale), true)


func marker_radius() -> float:
	return maxf(MARKER * _scale, U.px(U.ICON) * .62)


func _marker(p: Dictionary) -> void:
	var centre := point(Town.at(p))
	var on: bool = p.id == selected
	var radius := marker_radius() * (1.16 if on or p.id == _hover else 1.)
	if on: draw_circle(centre, radius + maxf(3., radius * .22), Color(ROUTE, .9), true, -1., true)
	draw_circle(centre, radius, Town.colour(p), true, -1., true)
	draw_circle(centre, radius, Color("#fffdf0"), false, maxf(1.5, radius * .14), true)
	var icon := U.glyph_texture(Town.glyph(p), Color.WHITE)
	if icon:
		var side := radius * 1.1
		draw_texture_rect(icon, Rect2(centre - Vector2.ONE * side * .5, Vector2.ONE * side), false)


func _you() -> void:
	var c := point(player)
	var r := (8. if mini else 6.8) * _scale
	r = maxf(r, 9.)
	draw_circle(c, r + 2., Color(1., 1., 1., .45), true, -1., true)
	draw_circle(c, r, YOU, true, -1., true)
	draw_circle(c, r, Color.WHITE, false, maxf(1.5, r * .22), true)
	var arrow := PackedVector2Array([Vector2(0., -5.), Vector2(4., 4.), Vector2(0., 2.), Vector2(-4., 4.)])
	var k := r / 6.8
	for i in arrow.size(): arrow[i] = c + (arrow[i] * k).rotated(-heading)
	draw_colored_polygon(arrow, Color.WHITE)


func _labels() -> void:
	var font := get_theme_default_font()
	var px := int(U.px(U.SMALL)) if U.px(U.SMALL) > 0 else 14
	var ink := Color("#214e67")
	draw_string(font, Vector2(14., 14. + px), "N  ↑", HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)
	var title := "Gideon Bay"
	var big := int(px * 1.3)
	var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
	draw_string(font, Vector2(size.x - w - 16., size.y - 14.), title, HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color(ink, .75))


func marker_at(local: Vector2) -> String:
	if mini: return ""
	var best := ""
	var reach := marker_radius() * 1.2
	for p in _places:
		var d := point(Town.at(p)).distance_to(local)
		if d < reach:
			reach = d
			best = p.id
	return best


func marker_point(id: String) -> Vector2:
	var p := Town.find(id)
	return point(Town.at(p)) if p else Vector2.INF


func _gui_input(event: InputEvent) -> void:
	if mini: return
	var motion := event as InputEventMouseMotion
	var press := event as InputEventMouseButton
	if motion:
		var id := marker_at(motion.position)
		if id != _hover:
			_hover = id
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if id else Control.CURSOR_ARROW
			queue_redraw()
	elif press and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
		var id := marker_at(press.position)
		if id:
			chosen.emit(id)
			accept_event()


func _get_tooltip(at: Vector2) -> String:
	var id := marker_at(at)
	if not id: return ""
	var p := Town.find(id)
	return (p.id + "  ·  " + p.name) if p.has("kind") else p.name
