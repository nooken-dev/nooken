extends Control
## The same presentation surface serves the room, slides and editor.
const Paint = preload("res://ui/paint.gd")
const Data = preload("res://plugins/bundled/meetings/whiteboard_data.gd")
const PAPER := Color("fffefa")
const STROKE := 4.0
var items: Array = []
var infinite := false
var editor := false
var center_point := Data.EXTENT * .5
var magnification := 1.0
# Moving a shape or drawing a stroke should not reshape every label.
var _paragraphs := {}
var _visible_paragraphs := {}

func _init() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    clip_contents = true
    size = Data.EXTENT

func _ready() -> void:
    if editor: Paint.watch_draw(self)

func setup(elements: Array, expanded := false) -> void:
    infinite = expanded
    items = elements.duplicate(true) if Data.validate(elements, expanded).is_empty() else []
    fit_content()
    queue_redraw()

func zoom() -> float:
    var factor := size / Data.EXTENT
    return minf(factor.x, factor.y) * magnification

func fit_content() -> void:
    center_point = Data.EXTENT * .5
    magnification = 1.
    if infinite and items:
        var bounds := Data.framing(items)
        var factor := Data.EXTENT / bounds.size
        center_point = bounds.get_center()
        magnification = minf(1., minf(factor.x, factor.y))

func origin() -> Vector2:
    return size * .5 - center_point * zoom()

func _draw() -> void:
    draw_rect(Rect2(Vector2.ZERO, size), Paint.color(&"whiteboard.editor_paper") if editor else PAPER)
    var z := zoom()
    if z <= 0: return
    var off := origin()
    if infinite and editor:
        # Keep the grid around 50 screen pixels even at maximum zoom out.
        var pitch := 48. * z
        while pitch < 34.: pitch *= 2.
        while pitch > 68.: pitch *= .5
        var lines := PackedVector2Array()
        var x := fposmod(off.x, pitch)
        while x < size.x:
            lines.append(Vector2(x,0))
            lines.append(Vector2(x,size.y))
            x += pitch
        var y := fposmod(off.y, pitch)
        while y < size.y:
            lines.append(Vector2(0,y))
            lines.append(Vector2(size.x,y))
            y += pitch
        if lines: draw_multiline(lines, Paint.color(&"whiteboard.pan_grid"),1.)
    draw_set_transform(off, 0, Vector2.ONE * z)
    var visible_area := Rect2(-off / z, size / z).grow(24.)
    _visible_paragraphs = {}
    for item in items:
        if infinite and not visible_area.intersects(Data.box(item).abs(), true):
            continue
        _draw_item(item)
    _paragraphs = _visible_paragraphs

func _draw_item(item: Dictionary) -> void:
    var ink := Color(item.get("color", Data.DEFAULT_COLOR))
    if item.type == "pen":
        var path := PackedVector2Array()
        for pair in item.points:
            path.append(Data.point(pair))
        if path.size() > 1:
            draw_polyline(path, ink, STROKE, true)
        draw_circle(path[0], STROKE / 2, ink, true, -1, true)
        draw_circle(path[-1], STROKE / 2, ink, true, -1, true)
        return
    var rect := Data.box(item)
    if rect.size.length_squared() < 0.01:
        return
    var area := rect
    var tint := Color(item.fill) if item.has("fill") else PAPER.lerp(ink, 0.11)
    var align := HORIZONTAL_ALIGNMENT_CENTER
    var center := rect.get_center()
    var pixels := int(item.get("size", Data.DEFAULT_SIZE))
    match item.type:
        "line", "arrow":
            var dir := rect.size.normalized()
            var tip := minf(21, rect.size.length() * 0.45) if item.type == "arrow" else 0.0
            draw_line(rect.position, rect.end - dir * tip * 0.5, ink, STROKE, true)
            if tip > 0:
                var base := rect.end - dir * tip
                var wing := dir.orthogonal() * tip * 0.48
                draw_colored_polygon([rect.end, base - wing, base + wing], ink)
            if not item.get("text", "").is_empty():
                var label := Paint.font().get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
                var dims := Vector2(minf(label.x + 16, 340), label.y + 4)
                var at := center - dims / 2
                area = Rect2(at if infinite else at.clamp(Vector2.ZERO, Data.EXTENT - dims), dims)
                draw_style_box(Paint.plate(Color(item.get("fill", PAPER)), Paint.R_CHIP), area)
        "check":
            var mark := Data.checkbox(rect)
            var done: bool = item.get("checked", false)
            # The label can be white on a dark panel. Keep the control legible
            # independently of the text and panel colours.
            if done:
                draw_style_box(Paint.plate(&"whiteboard.checked", Paint.R_CHIP, 0, 0, 0, PAPER, Paint.FOCUS), mark)
            else:
                draw_style_box(Paint.plate(PAPER, Paint.R_CHIP, 0, 0, 0, &"whiteboard.unchecked_border", Paint.FOCUS), mark)
            if done:
                var tick := PackedVector2Array()
                for f in [Vector2(0.20, 0.52), Vector2(0.42, 0.74), Vector2(0.82, 0.26)]:
                    tick.append(mark.position + mark.size * f)
                draw_polyline(tick, PAPER, 3.5, true)
                ink.a = .77
            area = rect.grow_side(SIDE_LEFT, -mark.size.x - 12)
            align = HORIZONTAL_ALIGNMENT_LEFT
        "text":
            if item.has("fill"):
                draw_style_box(Paint.plate(tint, Paint.R_CHIP), rect)
                area = area.grow(-6)
            align = HORIZONTAL_ALIGNMENT_LEFT
        "sticky":
            var paper := Color(item.get("fill", "#ffea9c"))
            var corner := minf(23, minf(rect.size.x, rect.size.y) * 0.25)
            var a := rect.end - Vector2(0, corner)
            var b := rect.end - Vector2(corner, 0)
            var outline := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), a, b, Vector2(rect.position.x, rect.end.y)])
            draw_colored_polygon(outline, paper)
            draw_colored_polygon([a, b, rect.end - Vector2.ONE * corner], paper.darkened(0.16))
            area = rect.grow(-14)
        "rect":
            draw_style_box(Paint.plate(tint, Paint.R_CARD, 0, 0, 0, ink, Paint.RIM), rect)
            area = rect.grow(-9)
        "ellipse", "diamond":
            var outline := PackedVector2Array()
            var steps := 4 if item.type == "diamond" else 80
            for i in steps:
                outline.append(center + Vector2.from_angle(i * TAU / steps) * rect.size * 0.5)
            draw_colored_polygon(outline, tint)
            outline.append(outline[0])
            draw_polyline(outline, ink, STROKE, true)
            var inset := rect.size * (0.24 if item.type == "diamond" else 0.15)
            area = Rect2(rect.position + inset, rect.size - 2 * inset)
    if not item.get("text", "").is_empty() and area.size.x > 4 and area.size.y > 4:
        _label(item.text, area, pixels, ink, align, item.type == "text")

func _label(words: String, area: Rect2, pixels: int, ink: Color, alignment: HorizontalAlignment, top: bool) -> void:
    var key := [words, area.size, pixels, alignment]
    var paragraph: TextParagraph = _paragraphs.get(key)
    if paragraph == null:
        paragraph = _layout_label(words, area, pixels, alignment)
    _visible_paragraphs[key] = paragraph
    var y := 0.0 if top else maxf(0, (area.size.y - paragraph.get_size().y) / 2)
    paragraph.draw(get_canvas_item(), area.position + Vector2(0, y), ink)

func _layout_label(words: String, area: Rect2, pixels: int, alignment: HorizontalAlignment) -> TextParagraph:
    var font := Paint.font()
    var paragraph := TextParagraph.new()
    paragraph.alignment = alignment
    paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
    paragraph.width = area.size.x
    # Keep short labels at the requested size. Shrink long ones to fit their shape.
    var minimum := mini(pixels, 13)
    while true:
        paragraph.clear()
        paragraph.add_string(words, font, pixels)
        var height := paragraph.get_size().y
        if height <= area.size.y or pixels <= minimum:
            break
        pixels = maxi(minimum, mini(pixels - 1, floori(pixels * sqrt(area.size.y / height))))
    if paragraph.get_size().y > area.size.y:
        paragraph.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        paragraph.max_lines_visible = maxi(1, floori(area.size.y / font.get_height(pixels)))
    return paragraph
