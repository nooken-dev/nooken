extends Control
## Drawn once into the same sized viewport as the prop's printable face.
## All layout measurements below are in the original design coordinates.
const U = preload("res://ui/paint.gd")
const Coast = preload("res://plugins/bundled/meetings/page_coast.gd")
const FORMATS := {
    "meeting_tv": Vector2(1280, 720),
    "meeting_banner": Vector2(512, 1024),
    "handout": Vector2(960, 720),
}
# Defaults for authored slides and printed handouts, independent of the overlay.
const DEFAULT_ACCENT := Color("12a58d")
const DEFAULT_SPOT := Color("166e66")
const BREAKS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_TRIM_EDGE_SPACES

var _kind := "meeting_tv"
var _content: Dictionary
var _index := 0
var _photo: Texture2D
var _accent := DEFAULT_ACCENT
var overlay := false
var _ink := Coast.BLUE
var _spot := DEFAULT_SPOT
var _paper := Coast.SHELL
var _unit := 1.0
var _origin := Vector2.ZERO

func _init() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _ready() -> void:
    if overlay: U.watch_draw(self)

func setup(kind: String, content: Dictionary, index := 0, photo: Texture2D = null) -> void:
    _kind = kind
    _content = content
    _index = index
    _photo = photo if photo and photo.get_width() > 0 and photo.get_height() > 0 else null
    _accent = Color.from_string(content.get("accent", ""), DEFAULT_ACCENT)
    _ink = Coast.BLUE.lerp(_accent, .17)
    # Preserve legibility with user-picked colours, even white and yellow.
    _spot = _accent
    while _spot.srgb_to_linear().get_luminance() > .16:
        _spot = _spot.darkened(.08)
    _paper = Coast.SHELL if kind != "meeting_tv" else Color("fffcf5")
    queue_redraw()

func _draw() -> void:
    var format: Vector2 = FORMATS[_kind]
    var data := _content
    if _kind=="meeting_tv" and _content.get("slides",[]): data = _content.slides[_index]
    if data.has("image") or data.has("shared_image"):
        _artwork(data)
        return
    _unit = minf(size.x / format.x, size.y / format.y)
    if _unit <= 0:
        return
    _origin = (size - format * _unit) * .5
    draw_rect(Rect2(Vector2.ZERO, size), _paper)
    _place()
    match _kind:
        "meeting_tv": _slide()
        "meeting_banner": _banner()
        "handout": _handout()

func image_size() -> Vector2:
    return _photo.get_size() if _photo else Vector2.ZERO

func _artwork(data: Dictionary) -> void:
    if size.x <= 0 or size.y <= 0: return
    draw_rect(Rect2(Vector2.ZERO,size),U.color(&"meeting.artwork_matte") if overlay else Color.WHITE)
    if not _photo:
        var ink := U.foreground(&"meeting.artwork_missing") if overlay else Color("2c4545")
        draw_string(U.font(),Vector2(12,size.y*.5),L10n.text("Image unavailable"),HORIZONTAL_ALIGNMENT_CENTER,size.x-24,U.px(U.LEAD),ink)
        return
    var source := _photo.get_size()
    var ratio := size / source
    match data.get("fit","contain"):
        "cover":
            var crop := size / maxf(ratio.x,ratio.y)
            draw_texture_rect_region(_photo,Rect2(Vector2.ZERO,size),Rect2((source-crop)*.5,crop))
        "stretch":
            draw_texture_rect(_photo,Rect2(Vector2.ZERO,size),false)
        _:
            var target := source * minf(ratio.x,ratio.y)
            draw_texture_rect(_photo,Rect2((size-target)*.5,target),false)

func _place(at := Vector2.ZERO, factor := 1.0) -> void:
    draw_set_transform(_origin + at * _unit, 0, Vector2.ONE * _unit * factor)

func _picture(box: Rect2, fade := false) -> void:
    if _photo:
        var source := _photo.get_size()
        var crop := box.size / maxf(box.size.x / source.x, box.size.y / source.y)
        draw_texture_rect_region(_photo, box, Rect2((source - crop) * .5, crop))
        return
    var factor := box.size.x / 512.0
    _place(box.position + Vector2(0, box.size.y * .68), factor)
    var closing: bool = _kind == "meeting_tv" and _index > 0 and _index == _content.get("slides", []).size() - 1
    Coast.paint(self, box.size.y / factor, _accent, fade, closing)
    _place()

func _paragraph(value: String, width: float, px: int, weight: int) -> TextParagraph:
    var p := TextParagraph.new()
    p.width = width
    p.break_flags = BREAKS
    p.line_spacing = -roundi(px * (.29 if weight >= 900 else .16))
    p.add_string(value, U.font(weight), px)
    return p

# Prefer whole words. At the minimum type size allow wrapping inside long
# unbroken strings, then elide only the final visible line if necessary.
func _point_size(value: String, bounds: Vector2, low: int, high: int, weight: int) -> int:
    while low < high:
        var px := (low + high + 1) / 2
        var test := _paragraph(value, bounds.x, px, weight)
        if test.get_size().x <= bounds.x and test.get_size().y <= bounds.y:
            low = px
        else:
            high = px - 1
    return low

func _fit(value: String, bounds: Vector2, low: int, high: int, weight := 950) -> TextParagraph:
    var p := _paragraph(value, bounds.x, _point_size(value, bounds, low, high, weight), weight)
    if p.get_size().x > bounds.x:
        p.break_flags = BREAKS | TextServer.BREAK_ADAPTIVE
    if p.get_size().y > bounds.y:
        var lines := 1
        var height := p.get_line_size(0).y
        while lines < p.get_line_count():
            height += p.get_line_size(lines).y + p.line_spacing
            if height > bounds.y:
                break
            lines += 1
        p.max_lines_visible = lines
        p.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    return p

func _print(p: TextParagraph, at: Vector2, color: Color, centered := false) -> void:
    if centered:
        p.alignment = HORIZONTAL_ALIGNMENT_CENTER
    p.draw(get_canvas_item(), at.round(), color, color, maxf(_unit, 1.0))

func _brand(x: float, y: float) -> void:
    # Puffin in profile, with an ivory cheek and a two-tone bill.
    var head := Vector2(x + 20, y)
    draw_circle(head, 21, Coast.BLUE, true, -1, true)
    draw_circle(head + Vector2(4, 2), 15, Color.WHITE, true, -1, true)
    draw_circle(head + Vector2(7, -2), 3.5, Coast.BLUE, true, -1, true)
    draw_colored_polygon(PackedVector2Array([head + Vector2(18, -9),
        head + Vector2(28, -4), head + Vector2(34, 6), head + Vector2(14, 5)]), Coast.POPPY)
    draw_line(head + Vector2(19, -8), head + Vector2(16, 5), Coast.SUN, 5, true)
    _print(_paragraph("Puffin Bay", 150, 27, 950), Vector2(x + 65, y - 18), _ink)

func _title(data: Dictionary, fallback: String) -> String:
    var title: String = data.get("title", "").strip_edges()
    return title if title else fallback

func _heading(title: String, subtitle: String, box: Rect2, px: int, centered := false) -> void:
    var sub := _fit(subtitle, Vector2(box.size.x, box.size.y * .34), 21, 36, 700) if subtitle else null
    var extra := sub.get_size().y + 14 if sub else 0.0
    var headline := _fit(title, Vector2(box.size.x, box.size.y - extra), 31, px)
    var at := box.position + Vector2(0, (box.size.y - headline.get_size().y - extra) * .5)
    _print(headline, at, _ink, centered)
    if sub:
        _print(sub, at + Vector2(0, headline.get_size().y + 14), _spot, centered)

func _banner() -> void:
    # Existing text-only signs stay readable without adding a house brand.
    _heading(_title(_content, ""), _content.get("subtitle", ""), Rect2(33, 96, 446, 832), 86, true)

func _handout() -> void:
    var title := _title(_content, L10n.text("Meeting notes"))
    var intro := _preview(_content.get("markdown", ""), title)
    draw_rect(Rect2(0, 0, 20, 720), _spot)
    draw_rect(Rect2(24, 0, 5, 720), _accent)
    var column := Rect2(75, 118, 449, 546)
    if _photo and _photo.get_size().aspect() > 1.2:
        _picture(Rect2(29, 0, 931, 302))
        column = Rect2(75, 396, 831, 300)
    else:
        _picture(Rect2(570, 0, 390, 720))
    _brand(column.position.x, column.position.y - 49)
    var height := column.size.y * .57 if intro else column.size.y
    _heading(title, _content.get("subtitle", ""), Rect2(column.position, Vector2(column.size.x, height)), 72)
    if intro:
        var at := column.position + Vector2(0, height + 10)
        draw_rect(Rect2(at, Vector2(66, 6)), _accent)
        var preview := _fit(intro, Vector2(column.size.x, column.size.y - height - 25), 24, 28, 680)
        _print(preview, at + Vector2(0, 24), _ink)

func _preview(markdown: String, title: String) -> String:
    var links := RegEx.create_from_string(r"!?\[([^\]]+)\]\([^)]*\)")
    var lines := PackedStringArray()
    for raw in links.sub(markdown.left(700), "$1", true).split("\n", false):
        var line := raw.strip_edges().lstrip("#> ").replace("**", "").replace("`", "").replace("__", "")
        if not line or line == title or line == "---":
            continue
        if line.begins_with("- ") or line.begins_with("* "):
            line = "• " + line.substr(2)
        lines.append(line)
    return "\n".join(lines)

func _slide() -> void:
    var slides: Array = _content.get("slides", [])
    var count := maxi(1, slides.size())
    var index := clampi(_index, 0, count - 1)
    var slide: Dictionary = slides[index] if slides else _content
    var deck := _title(_content, "")
    var title := _title(slide, deck if deck else L10n.text("Welcome"))
    var subtitle: String = slide.get("subtitle", "")
    var bullets: Array = slide.get("bullets", [])
    var rows: Array = slide.get("table", [])
    var cover := not bullets and not rows
    var right := 1210.0
    if not rows and (_photo or (bullets.size() <= 4 and " ".join(bullets).length() < 160)):
        var split := 740.0 if cover else 836.0
        if _photo and _photo.get_size().aspect() > 1.2:
            split = 667.0 if cover else 741.0
            draw_rect(Rect2(split + 56, 0, 1224 - split, 720), _paper.lerp(_accent, .23))
            var photo_width := 1230 - split
            var photo_height := clampf(photo_width / _photo.get_size().aspect(), 346, 458)
            var photo_box := Rect2(split, 360 - photo_height * .5, photo_width, photo_height)
            draw_style_box(U.plate(Color.WHITE, 0, 0, 0, 8), photo_box.grow(8))
            _picture(photo_box)
        else:
            _picture(Rect2(split, 0, 1280 - split, 720))
        right = split - 55
    _brand(68, 60)
    if deck and title != deck:
        draw_line(Vector2(292, 47), Vector2(292, 73), Color(_ink, .25), 2)
        _print(_fit(deck, Vector2(right - 316, 36), 18, 24, 780), Vector2(316, 43), _spot)
    if cover:
        _heading(title, subtitle, Rect2(67, 119, right - 67, 460), 92)
    else:
        _body(title, subtitle, bullets, rows, right)
    var width := right - 197
    draw_rect(Rect2(70, 660, width, 5), _paper.lerp(_spot, .15))
    draw_rect(Rect2(70, 660, width * (index + 1) / count, 5), _accent.lerp(_spot, .6))
    var number := _paragraph("%02d  /  %02d" % [index + 1, count], 122, 24, 850)
    number.alignment = HORIZONTAL_ALIGNMENT_RIGHT
    _print(number, Vector2(right - 122, 646), _spot)

func _body(title: String, subtitle: String, bullets: Array, rows: Array, right: float) -> void:
    var width := right - 68
    var heading := _fit(title, Vector2(width, 131), 30, 69)
    _print(heading, Vector2(67, 105), _ink)
    var y := 105 + heading.get_size().y
    if subtitle:
        var sub := _fit(subtitle, Vector2(width, 73), 20, 32, 720)
        _print(sub, Vector2(70, y), _spot)
        y += sub.get_size().y
    y += 23
    var area := Rect2(70, y, width - 2, 624 - y)
    if rows:
        var table := area
        if bullets or _photo:
            area.size.x = 453
            table.position.x += 500
            table.size.x -= 500
        _table(rows, table)
        if _photo:
            var span := area.size.y * .35 if bullets else area.size.y
            _picture(Rect2(area.position, Vector2(area.size.x, span)))
            area.position.y += span + 15
            area.size.y -= span + 15
    if bullets:
        _bullets(bullets, area)

func _bullets(bullets: Array, box: Rect2) -> void:
    var step := minf(119, box.size.y / bullets.size())
    var width := box.size.x - 39
    var bounds := Vector2(width, step - 4)
    var px := 44
    for bullet in bullets:
        px = _point_size(bullet, bounds, 16, px, 760)
    for i in bullets.size():
        var at := box.position + Vector2(0, i * step)
        if i:
            draw_line(at, at + Vector2(box.size.x, 0), Color(_ink, .14), 1.5)
        var p := _fit(bullets[i], bounds, px, px, 760)
        var start := at + Vector2(39, (step - p.get_size().y) * .5)
        var dot := at + Vector2(10, start.y - at.y + p.get_line_size(0).y * .5)
        var radius := clampf(px * .24, 4.5, 8)
        draw_circle(dot, radius, _spot, true, -1, true)
        draw_circle(dot, radius * .38, Coast.SHELL, true, -1, true)
        _print(p, start, _ink)

func _table(rows: Array, box: Rect2) -> void:
    var widths := PackedFloat32Array()
    for row in rows:
        for j in row.size():
            if widths.size() <= j:
                widths.append(0)
            var natural := U.font(U.STRONG).get_string_size(row[j]).x
            widths[j] = maxf(widths[j], clampf(natural, 64, 164))
    var total := 0.0
    for w in widths:
        total += w
    var step := minf(92, box.size.y / rows.size())
    var usable := box.size.x - widths.size() * 24
    var px := clampi(roundi(16 * usable / maxf(total, 1)), 20, 31)
    for i in rows.size():
        var at := box.position + Vector2(0, i * step)
        var band := _spot if not i else _paper.lerp(_spot, .052 if i % 2 else .1)
        draw_rect(Rect2(at, Vector2(box.size.x, step)), band)
        for j in rows[i].size():
            var width := usable * widths[j] / total + 24
            var p := _fit(rows[i][j], Vector2(width - 24, step - 8), 16, px, 870 if not i or not j else 710)
            _print(p, at + Vector2(12, (step - p.get_size().y) * .5), Color.WHITE if not i else _ink)
            at.x += width
