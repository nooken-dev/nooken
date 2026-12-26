extends Control
## One drawing routine drives both the interactive board and the still
## texture on the oak frame. Only the editor handles mouse and key events.
const U = preload("res://ui/paint.gd")
const Data = preload("res://features/board/cards.gd")
const Icons = preload("res://features/objects/link_icons.gd")
const CORK = preload("res://features/board/cork.png")
const PAPER := Data.PAPER
const HALF := PAPER * 0.5
const PUSH := Vector2(92, 8)
const OXIDE := Color("b94333")
const THREAD := Color("e05b42")
const DARK := Color("2a4848")
const ASIDE := Color("48615c")
const PINE := Color("096d62")

signal picked(uid: String)
signal moved(uid: String, position: Vector2)
signal opened(uid: String)
signal note_requested(pos: Vector2)
var board: Dictionary
var items: Array = []
var prepared: Dictionary = {}
var world := false
var selected := ""
var joining := ""
var hovered := ""
var dragging := ""
var held_at := Vector2.ZERO
var cursor := Vector2.ZERO
var delta := Vector2.ZERO
var paper_styles: Array[StyleBoxFlat] = []
var outline: StyleBoxFlat
var highlight: StyleBoxFlat
var hover_outline: StyleBoxFlat

static func emblem() -> Texture2D:
    var svg := """<svg width="120" height="112" viewBox="0 0 120 112" xmlns="http://www.w3.org/2000/svg">
    <ellipse cx="60" cy="102" rx="50" ry="6" fill="#76401f" opacity=".19"/>
    <path d="M23 75V97M97 75V97" stroke="#80442f" stroke-width="10"/>
    <path d="M13 98H33M87 98H107" stroke="#166d66" stroke-width="10" stroke-linecap="round"/>
    <rect x="3" y="15" width="114" height="76" rx="12" fill="#9c572d"/>
    <rect x="3" y="10" width="114" height="76" rx="12" fill="#f1b161"/>
    <rect x="10" y="17" width="100" height="62" rx="7" fill="#99562a"/>
    <rect x="10" y="20" width="100" height="59" rx="7" fill="#cf8e55"/>
    <path d="M14 15H28M92 15H106M14 82H106" stroke="#2bae96" stroke-width="8" stroke-linecap="round"/>
    <circle cx="60" cy="13" r="11" fill="#d78d3b"/><circle cx="60" cy="12" r="10" fill="#ffda75"/>
    <circle cx="60" cy="12" r="6" fill="#13685f"/>
    <path d="M33 31Q53 60 85 32" fill="none" stroke="#a94835" stroke-width="4"/>
    <g transform="rotate(-7 35 49)">
      <rect x="17" y="29" width="35" height="39" rx="3" fill="#9f5738"/>
      <rect x="17" y="26" width="35" height="39" rx="3" fill="#ffefa9"/>
      <path d="M23 39H45M23 46H45M23 53H35" stroke="#b08344" stroke-width="3" stroke-linecap="round"/>
      <circle cx="35" cy="28" r="5" fill="#e45742"/><circle cx="34" cy="26" r="1.8" fill="#ffcb85"/>
    </g>
    <g transform="rotate(8 81 50)">
      <rect x="60" y="33" width="41" height="39" rx="3" fill="#9f5738"/>
      <rect x="60" y="30" width="41" height="39" rx="3" fill="#fffbec"/>
      <rect x="64" y="34" width="33" height="27" rx="2" fill="#79dbda"/>
      <circle cx="89" cy="41" r="4" fill="#ffe37c"/>
      <path d="M64 55L74 44L86 56L91 50L97 57V61H64Z" fill="#198272"/>
      <circle cx="80" cy="31" r="5" fill="#e45742"/><circle cx="79" cy="29" r="1.8" fill="#ffcb85"/>
    </g></svg>"""
    return U.Badges.from_svg("board_emblem", svg, 2.0)

func _init() -> void:
    custom_minimum_size = Data.SIZE
    size = Data.SIZE
    for shade in Data.HUES:
        paper_styles.append(U.plate(shade, U.R_TRACK))
    outline = U.plate(U.CLEAR, U.R_CHIP, 0, 0, 0, &"board.selection_border", U.RIM)
    highlight = U.plate(U.CLEAR, U.R_CHIP, 0, 0, 0, &"board.selection_inner_border", U.SELECT)
    hover_outline = U.plate(U.CLEAR, U.R_CHIP, 0, 0, 0, &"board.hover_border", U.SELECT)
    mouse_exited.connect(func(): hovered = ""; queue_redraw())
    focus_entered.connect(queue_redraw)
    focus_exited.connect(queue_redraw)

func _ready() -> void:
    U.watch_draw(self)

func _editor_color(role: StringName, printed: Color) -> Color:
    return printed if world else U.color(role)

func setup(db, data: Dictionary, compact := false) -> void:
    board = data
    world = compact
    items = Data.visible(data, int(data.page))
    prepared = {}
    mouse_filter = Control.MOUSE_FILTER_IGNORE if world else Control.MOUSE_FILTER_STOP
    focus_mode = Control.FOCUS_NONE if world else Control.FOCUS_ALL
    if not db.link_icons.loaded.is_connected(_favicon_loaded):
        db.link_icons.loaded.connect(_favicon_loaded)
    for card in items:
        _prepare(db, card)
    queue_redraw()

static func _fit(text: String, font: Font, px: int, width: float) -> int:
    var lo := 0
    var hi := text.length()
    while lo < hi:
        var mid := (lo + hi + 1) / 2
        if font.get_string_size(text.left(mid), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= width:
            lo = mid
        else:
            hi = mid - 1
    return lo

static func _lines(text: String, px: int, weight: int, max_lines: int, width := 158.0) -> PackedStringArray:
    var lines := PackedStringArray()
    var font := U.font(weight)
    var rest := text.left(350).replace("\r", "").replace("\t", " ").strip_edges()
    while rest and lines.size() < max_lines:
        var whole := rest.get_slice("\n", 0)
        var count := _fit(whole, font, px, width)
        if count < whole.length():
            var cut := whole.left(count).rfind(" ")
            if cut > count / 2:
                count = cut
        if lines.size() == max_lines - 1 and count < rest.length():
            count = _fit(whole, font, px, width - 17.0)
            lines.append(whole.left(count).strip_edges() + "…")
            break
        lines.append(whole.left(count).strip_edges())
        rest = rest.substr(maxi(1, count)).strip_edges()
    return lines

func _prepare(db, card: Dictionary) -> void:
    var display := Data.title(db, card)
    var state := {"angle": (posmod(card.uid.hash(), 9) - 4) * 0.009, "type": card.kind}
    if card.kind == "item":
        var item: Dictionary = db.lookup_item(card.item)
        var art: Texture2D = U.Art.item(db, item) if item else null
        state.missing = item.is_empty()
        state.art = art
        state.type = "photo" if item.get("kind") == "photo" else "item"
        state.caption = _lines(display, U.px(U.SMALL), U.metric(U.HEAVY), 1)
        state.label = _lines(db.location(item.id) if item else L10n.text("File unavailable"), U.px(U.CAPTION), U.metric(U.REGULAR), 1)
        state.ext = item.get("filename", "").get_extension().to_upper().left(5)
    elif card.kind == "web":
        state.label = _lines(Data.host(card.url), U.px(U.CAPTION), U.metric(U.HEAVY), 1, 134)
        state.title = _lines(display, U.px(U.SMALL), U.metric(U.HEAVY), 2)
        var extra: String = card.note if card.note else card.quote
        state.body = _lines(extra if extra else card.url, U.px(U.CAPTION), U.metric(U.REGULAR), 2)
    else:
        state.title = _lines(display, U.px(U.BODY), U.metric(U.HEAVY), 2)
        state.body = _lines(card.note, U.px(U.SMALL), U.metric(U.REGULAR), 3 if state.title.size() == 2 else 4, 148)
    var site := Icons.origin(Data.address(db, card))
    state.site = site
    state.favicon = db.link_icons.texture(site)
    prepared[card.uid] = state


func _favicon_loaded(site: String, favicon: Texture2D) -> void:
    var updated := false
    for card: Dictionary in prepared.values():
        if card.site == site:
            card.favicon = favicon
            updated = true
    if updated:
        queue_redraw()
        if world:
            (get_viewport() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE

func position_of(card: Dictionary) -> Vector2:
    var pos := Data.point(card)
    return Data.within(pos + delta) if card.uid == dragging else pos

func pin_at(card: Dictionary) -> Vector2:
    return position_of(card) + HALF + (PUSH - HALF).rotated(prepared[card.uid].angle)

func normalized_pins() -> PackedVector2Array:
    var pins := PackedVector2Array()
    for card in items:
        pins.append(pin_at(card) / Data.SIZE)
    return pins

func hit(p: Vector2) -> String:
    if selected and prepared.has(selected) and _inside(Data.find(board, selected), p):
        return selected
    for i in range(items.size() - 1, -1, -1):
        if _inside(items[i], p):
            return items[i].uid
    return ""

func _inside(card: Dictionary, p: Vector2) -> bool:
    var local := (p - position_of(card) - HALF).rotated(-prepared[card.uid].angle) + HALF
    return Rect2(Vector2.ZERO, PAPER).has_point(local)

func _get_tooltip(p: Vector2) -> String:
    if world or dragging:
        return ""
    var target := hit(p)
    if not target:
        return "Double-click to add a note here"
    var card := Data.find(board, target)
    if card.kind == "note":
        return "Drag to move   ·   Double-click to edit"
    return "Drag to move   ·   Double-click to open"

func _gui_input(event: InputEvent) -> void:
    if world:
        return
    if event is InputEventMouseMotion:
        cursor = event.position
        var target := hit(cursor)
        mouse_default_cursor_shape = Control.CURSOR_DRAG if dragging else (Control.CURSOR_POINTING_HAND if target else Control.CURSOR_ARROW)
        if dragging:
            delta = cursor - held_at
        if hovered != target or joining or dragging:
            hovered = target
            queue_redraw()
    elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        cursor = event.position
        if event.pressed:
            grab_focus()
            var uid := hit(cursor)
            if joining:
                picked.emit(uid)
            elif event.double_click:
                dragging = ""
                if uid:
                    opened.emit(uid)
                else:
                    note_requested.emit(Data.within(cursor - HALF))
            else:
                dragging = uid
                held_at = cursor
                delta = Vector2.ZERO
                picked.emit(uid)
        elif dragging:
            var id := dragging
            dragging = ""
            if delta.length() > 3:
                moved.emit(id, Data.within(Data.point(Data.find(board, id)) + delta))
            delta = Vector2.ZERO
        queue_redraw()
        accept_event()

func _draw() -> void:
    draw_texture_rect(CORK, Rect2(Vector2.ZERO, Data.SIZE), false, _editor_color(&"board.cork_tint", Color.WHITE))
    if board.is_empty():
        return
    for pair in board.threads:
        if prepared.has(pair[0]) and prepared.has(pair[1]):
            _thread(pin_at(Data.find(board, pair[0])), pin_at(Data.find(board, pair[1])))
    if joining and prepared.has(joining):
        _thread(pin_at(Data.find(board, joining)), cursor.clamp(Vector2.ZERO, size))
    var front := dragging if dragging else selected
    for card in items:
        if card.uid != front:
            _card(card)
    if front and prepared.has(front):
        _card(Data.find(board, front))
    if not world and has_focus(true):
        draw_style_box(U.focus_ring(U.R_CHIP, &"button_focus", U.FOCUS, true), Rect2(Vector2.ZERO, size))

func _thread(p: Vector2, q: Vector2) -> void:
    var points := PackedVector2Array()
    for i in 25:
        var t := float(i) / 24.0
        points.append(p.lerp(q, t) + Vector2.DOWN * (minf(120.0, p.distance_to(q) * 0.23) * t * (1.0-t)))
    draw_polyline(points, _editor_color(&"board.thread_shadow", Color("7f342988")), 5.2, true)
    draw_polyline(points, _editor_color(&"board.thread_paint", THREAD), 3.4, true)
    draw_polyline(points, _editor_color(&"board.thread_glint", Color("ff9773")), 1.0, true)

func _line(pos: Vector2, text: String, px: int, weight: int, color: Color, centered := false) -> void:
    var font := U.font(weight)
    var origin := pos + Vector2(0, font.get_ascent(px))
    if centered:
        origin.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5
    draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _block(pos: Vector2, lines: PackedStringArray, px: int, weight: int, step: int, color: Color) -> float:
    for line in lines:
        _line(pos, line, px, weight, color)
        pos.y += step
    return pos.y

func _photo(texture: Texture2D) -> void:
    if not texture:
        return
    var box := Rect2(9, 11, 166, 91)
    var source := texture.get_size()
    var scale_factor := maxf(box.size.x / source.x, box.size.y / source.y)
    var crop := box.size / scale_factor
    draw_texture_rect_region(texture, box, Rect2((source - crop) * 0.5, crop))

func _card(card: Dictionary) -> void:
    var info: Dictionary = prepared[card.uid]
    var angle: float = info.angle
    var pos := position_of(card)
    draw_set_transform(pos + HALF - HALF.rotated(angle), angle)
    var bounds := Rect2(Vector2.ZERO, PAPER)
    var hue := clampi(int(card.hue), 0, Data.HUES.size()-1)
    draw_style_box(paper_styles[hue], bounds)
    if not world:
        if selected == card.uid or joining == card.uid:
            draw_style_box(outline, bounds.grow(3))
            draw_style_box(highlight, bounds.grow(1))
        elif hovered == card.uid:
            draw_style_box(hover_outline, bounds.grow(1))
    var ink := _editor_color(&"board.card_ink", DARK)
    var aside := _editor_color(&"board.card_detail", ASIDE)
    var pine := _editor_color(&"board.card_link", PINE)
    match info.type:
        "note":
            var y := _block(Vector2(13, 17), info.title, U.px(U.BODY), U.metric(U.HEAVY), U.px(U.LEAD), ink)
            _block(Vector2(13, y + 4), info.body, U.px(U.SMALL), U.metric(U.REGULAR), U.px(U.LEAD), ink)
            draw_colored_polygon(PackedVector2Array([Vector2(160,135), Vector2(183,112), Vector2(183,135)]), Data.HUES[hue].darkened(.12))
            draw_colored_polygon(PackedVector2Array([Vector2(160,135), Vector2(183,112), Vector2(160,112)]), Data.HUES[hue].lightened(.36))
        "photo":
            _photo(info.art)
            if info.caption:
                _line(Vector2(92,106), info.caption[0], U.px(U.SMALL), U.metric(U.HEAVY), ink, true)
        "web":
            var icon: Texture2D = info.favicon if info.favicon else U.Ink.line("browser", pine)
            draw_texture_rect(icon, Rect2(12, 16, 22, 22), false)
            _block(Vector2(36,18), info.label, U.px(U.CAPTION), U.metric(U.HEAVY), U.px(U.BODY), pine)
            var y := _block(Vector2(12,43), info.title, U.px(U.SMALL), U.metric(U.HEAVY), U.px(U.BODY), ink)
            _block(Vector2(12,y + 5), info.body, U.px(U.CAPTION), U.metric(U.REGULAR), U.px(U.SMALL), aside)
        "item":
            if info.ext:
                _line(Vector2(10, 10), info.ext, U.px(U.MICRO), U.metric(U.HEAVY), aside)
            var art: Texture2D = U.Ink.line("file", aside) if info.missing else info.art
            if info.favicon:
                draw_texture_rect(info.favicon, Rect2(60, 19, 64, 64), false)
            elif art:
                draw_texture_rect(art, Rect2(53, 11, 78, 78), false)
            if info.caption:
                _line(Vector2(92,88), info.caption[0], U.px(U.SMALL), U.metric(U.HEAVY), ink, true)
            if info.label:
                _line(Vector2(92,109), info.label[0], U.px(U.CAPTION), U.metric(U.REGULAR), aside, true)
    if card.kind != "note" and card.note:
        draw_colored_polygon(PackedVector2Array([Vector2(161,0), Vector2(174,0), Vector2(174,22), Vector2(167,17), Vector2(161,22)]), _editor_color(&"board.pin_rim", OXIDE))
    _pin(PUSH)
    draw_set_transform(Vector2.ZERO)

func _pin(at: Vector2) -> void:
    draw_circle(at, 7, _editor_color(&"board.pin_rim", OXIDE), true, -1, true)
    draw_circle(at - Vector2(1,1), 5.7, _editor_color(&"board.thread_paint", THREAD), true, -1, true)
    draw_circle(at - Vector2(2.6,2.4), 2.1, _editor_color(&"board.pin_glint", Color("ffb495")), true, -1, true)

