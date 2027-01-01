extends StyleBox
## Scalable enamel faces for this desktop. Draw each control at its final
## resolution and leave padding, input, focus and accessibility to Paint.
const U := preload("res://ui/paint.gd")

enum Face { SHEET, WINDOW, ACTIVE, WELL, BUTTON, HOVER, DOWN, GOLD, DIM, FOCUS, KEY, BAR, TAB }

# Top, bottom and edge roles. Resolve the swatches at draw time so a color
# edit affects existing windows, including ones that are currently minimized.
const FINISHES := {
    Face.SHEET: [&"sandbox.panel", &"sandbox.ink", &"sandbox.rim"],
    Face.WINDOW: [&"sandbox.surface", &"sandbox.ink", &"sandbox.rim"],
    Face.ACTIVE: [&"sandbox.surface", &"sandbox.ink", &"sandbox.windows"],
    Face.WELL: [&"sandbox.field", &"sandbox.ink", &"sandbox.rim"],
    Face.BUTTON: [&"sandbox.surface", &"sandbox.panel", &"sandbox.rim"],
    Face.HOVER: [&"sandbox.bar_hover", &"sandbox.surface", &"sandbox.hover"],
    Face.DOWN: [&"sandbox.field", &"sandbox.panel", &"sandbox.windows"],
    Face.GOLD: [&"sandbox.hover", &"sandbox.pressed", &"sandbox.shine"],
    Face.DIM: [&"sandbox.ink", &"sandbox.panel", &"sandbox.rim"],
    Face.KEY: [&"sandbox.field", &"sandbox.ink", &"sandbox.rim"],
    Face.BAR: [&"sandbox.panel", &"sandbox.ink", &"sandbox.edge"],
    Face.TAB: [&"sandbox.selected", &"sandbox.pressed", &"sandbox.ink"],
}

var _face: Face


func _init(face := Face.BUTTON, x: Variant = 0, y: Variant = 0) -> void:
    _face = face
    if x:
        U.bind_appearance(self, ^"content_margin_left", U.control_size.bind(x))
        U.bind_appearance(self, ^"content_margin_right", U.control_size.bind(x))
    if y:
        U.bind_appearance(self, ^"content_margin_top", U.control_size.bind(y))
        U.bind_appearance(self, ^"content_margin_bottom", U.control_size.bind(y))


func _shape(rect: Rect2, cut: float) -> PackedVector2Array:
    var p := rect.position
    var q := rect.end
    cut = clampf(cut, 0., .4 * minf(rect.size.x, rect.size.y))
    return PackedVector2Array([p + Vector2(cut, 0.), Vector2(q.x, p.y), q - Vector2(0., cut),
        q - Vector2(cut, 0.), Vector2(p.x, q.y), p + Vector2(0., cut)])


func _outline(canvas: RID, rect: Rect2, cut: float, ink: Color, width: float) -> void:
    var points := _shape(rect, cut)
    points.append(points[0])
    RenderingServer.canvas_item_add_polyline(canvas, points, PackedColorArray([ink]), width, true)


func _draw(canvas: RID, rect: Rect2) -> void:
    if not rect.has_area(): return
    var rule := float(U.px(U.RULE))
    var edge := float(U.px(U.FOCUS))
    var cut := float(U.px(U.SNUG))
    if _face == Face.FOCUS:
        # A dark inner stroke keeps the white ring distinct on selected gold.
        _outline(canvas, rect.grow(-edge), cut, U.color(&"sandbox.focus"), edge + 2. * rule)
        _outline(canvas, rect.grow(-edge), cut, U.color(&"sandbox.readout"), edge)
        return
    var palette: Array = FINISHES[_face]
    var top := U.color(palette[0])
    var base := U.color(palette[1])
    var line := U.color(palette[2])
    var frame := _face in [Face.SHEET, Face.WINDOW, Face.ACTIVE]
    if frame: cut = U.px(U.LG if _face == Face.SHEET else U.SM)
    var area := rect
    if _face == Face.BAR:
        RenderingServer.canvas_item_add_rect(canvas, rect, base)
        RenderingServer.canvas_item_add_line(canvas, rect.position, Vector2(rect.end.x, rect.position.y), top, edge)
        RenderingServer.canvas_item_add_line(canvas, Vector2(rect.position.x, rect.end.y), rect.end, line, edge)
        return
    if _face == Face.TAB:
        area = rect.grow(-rule)
        cut = U.px(U.SM)
    if frame:
        var shadow := Rect2(rect.position + Vector2.DOWN * edge, rect.size)
        RenderingServer.canvas_item_add_polygon(canvas, _shape(shadow.grow(rule), cut),
            PackedColorArray([Color(U.color(&"sandbox.edge"), .32)]))
    var colors := PackedColorArray([top, top, base, base, base, top])
    RenderingServer.canvas_item_add_polygon(canvas, _shape(area, cut), colors)
    if frame:
        _outline(canvas, area.grow(-rule), cut, U.color(&"sandbox.edge"), edge)
        area = area.grow(-edge)
    var width := edge if _face in [Face.ACTIVE, Face.HOVER, Face.DOWN] else rule
    _outline(canvas, area.grow(-width * .5), cut, line, width)
    if _face in [Face.SHEET, Face.ACTIVE]:
        var origin := area.position + Vector2(cut + rule, width)
        var length := minf(area.size.x * .28, U.px(U.WIDE))
        RenderingServer.canvas_item_add_line(canvas, origin, origin + Vector2.RIGHT * length,
            U.color(&"sandbox.windows"), U.px(U.SELECT))
    if _face in [Face.HOVER, Face.DOWN]:
        var p := area.position + Vector2(edge, cut)
        RenderingServer.canvas_item_add_line(canvas, p, Vector2(p.x, area.end.y - edge),
            U.color(&"sandbox.windows"), U.px(U.SELECT))
    if _face == Face.TAB:
        var mark := Vector2(area.position.x + cut, area.end.y - edge)
        RenderingServer.canvas_item_add_line(canvas, mark, Vector2(area.end.x - cut, mark.y), line, edge)
