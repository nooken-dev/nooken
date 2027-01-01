extends StyleBox
## Paint the desktop as a set of translucent surfaces over the running scene.
## The title and client occupy separate rectangles, so their tints never stack.
const U := preload("res://ui/paint.gd")

enum Face { SHEET, WINDOW, ACTIVE, WELL, BUTTON, HOVER, DOWN, GOLD, DIM, FOCUS, KEY, BAR, TAB, FLAT }

# Fill, edge, corner and stroke. Only a framed surface gets a shadow.
const FINISHES := {
    Face.SHEET: [&"sandbox.panel", &"sandbox.frame_edge", U.R_SMALL, U.FOCUS],
    Face.WINDOW: [&"sandbox.chrome", &"sandbox.frame_edge", U.R_SMALL, U.FOCUS],
    Face.ACTIVE: [&"sandbox.chrome", &"sandbox.frame_edge", U.R_SMALL, U.FOCUS],
    Face.WELL: [&"sandbox.field", &"sandbox.line", U.R_CHIP, U.RULE],
    Face.BUTTON: [&"sandbox.surface", &"sandbox.line", U.R_CHIP, U.RULE],
    Face.HOVER: [&"sandbox.control_hover", &"sandbox.line", U.R_CHIP, U.RULE],
    Face.DOWN: [&"sandbox.control_down", &"sandbox.line", U.R_CHIP, U.RULE],
    Face.GOLD: [&"sandbox.selected", &"sandbox.windows", U.R_CHIP, 0],
    Face.DIM: [&"sandbox.field", &"sandbox.line", U.R_CHIP, U.RULE],
    Face.KEY: [&"sandbox.surface", &"sandbox.line", U.R_TRACK, U.RULE],
    Face.BAR: [&"sandbox.bar", &"sandbox.bar_rule", 0, 0],
    Face.TAB: [&"sandbox.bar_active", &"sandbox.selected", 0, 0],
    Face.FLAT: [U.CLEAR, U.CLEAR, U.R_CHIP, 0],
}

var _face: Face
var _plate: StyleBoxFlat
var _highlight: StyleBoxFlat
var _paper: StyleBoxFlat
var _frame: StyleBoxFlat


func _init(face := Face.BUTTON, x: Variant = 0, y: Variant = 0, flat := false) -> void:
    _face = face
    if x:
        U.bind_appearance(self, ^"content_margin_left", U.px.bind(x))
        U.bind_appearance(self, ^"content_margin_right", U.px.bind(x))
    if y:
        U.bind_appearance(self, ^"content_margin_top", U.px.bind(y))
        U.bind_appearance(self, ^"content_margin_bottom", U.px.bind(y))
    if face == Face.FOCUS:
        # Keep the two lines visible against gold, dark and translucent fills.
        _plate = U.focus_ring(U.R_CHIP, &"sandbox.focus", U.RULE, true)
        _highlight = U.focus_ring(U.R_CHIP, &"sandbox.hover", U.RULE, true)
        return
    var finish: Array = FINISHES[face]
    if face in [Face.SHEET, Face.WINDOW, Face.ACTIVE]:
        var rim := &"sandbox.frame_rim" if face == Face.WINDOW else &"sandbox.frame_active"
        _highlight = U.focus_ring(U.R_SMALL, rim, U.RULE, true)
        U.bind_color(_highlight, ^"shadow_color", &"sandbox.shadow")
        # A moved hollow shadow leaves a clear strip under a translucent pane.
        U.bind_appearance(_highlight, ^"shadow_size", U.px.bind(U.LG))
    if face in [Face.WINDOW, Face.ACTIVE]:
        _frame = U.focus_ring(finish[2], finish[1], finish[3], true)
        _plate = StyleBoxFlat.new()
        _plate.corner_detail = _frame.corner_detail
        U.bind_color(_plate, ^"bg_color", finish[0])
        U.bind_appearance(_plate, ^"corner_radius_top_left", U.px.bind(U.R_SMALL))
        U.bind_appearance(_plate, ^"corner_radius_top_right", U.px.bind(U.R_SMALL))
        var paper := U.plate(&"sandbox.panel", U.R_SMALL) as U.Surface
        paper.square_end = SIDE_TOP
        paper.measure()
        _paper = paper
    else:
        _plate = U.plate(finish[0], finish[2], 0, 0, 0, finish[1], 0 if flat else finish[3])


static func title_height() -> float:
    return U.px(U.DENSE) + U.px(U.FOCUS)


func _draw(canvas: RID, rect: Rect2) -> void:
    if not rect.has_area(): return
    if _face == Face.FOCUS:
        _plate.draw(canvas, rect)
        _highlight.draw(canvas, rect.grow(-U.px(U.RULE)))
        return
    if _highlight: _highlight.draw(canvas, rect.grow(U.px(U.RULE)))
    if _frame:
        var height := minf(rect.size.y, title_height())
        _plate.draw(canvas, Rect2(rect.position, Vector2(rect.size.x, height)))
        if rect.size.y > height: _paper.draw(canvas, rect.grow_side(SIDE_TOP, -height))
        _frame.draw(canvas, rect)
        return
    _plate.draw(canvas, rect)
    if _face in [Face.BAR, Face.TAB]:
        var line := U.px(U.FOCUS if _face == Face.TAB else U.RULE)
        var strip := Rect2(rect.position.x, rect.end.y - line, rect.size.x, line)
        RenderingServer.canvas_item_add_rect(canvas, strip, U.color(FINISHES[_face][1]))
