extends Control
## A status display fitted to the client area in physical pixels.
const U = preload("res://ui/paint.gd")
const SURFACE := &"desktop.window_status_surface"
const TRACK := &"desktop.window_status_track"
const ACCENT := &"desktop.window_status_accent"

var _badge := Control.new()
var _heading: Label
var _detail: Label
var _art: Texture2D
var _inset := float(U.px(U.MD))
var _period := 0.
var _phase := 0.
var _banner := false
var _banner_rect := Rect2()
var _banner_style := U.plate(SURFACE, U.R_CHIP, 0, 0, 0, TRACK, U.RULE)


func _ready() -> void:
    name = "WindowStatus"
    mouse_filter = MOUSE_FILTER_IGNORE
    clip_contents = true
    _badge.mouse_filter = MOUSE_FILTER_IGNORE
    _badge.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    _badge.draw.connect(_draw_badge)
    add_child(_badge)
    _heading = U.trim(U.txt(self, "", U.BODY, &"desktop.window_status_text", U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    _detail = U.wrap(U.trim(U.txt(self, "", U.MICRO, &"desktop.window_status_detail", U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)))
    _detail.max_lines_visible = 3
    resized.connect(_layout)
    visibility_changed.connect(_sync_motion)
    U.watch_palette(self, _layout)
    hide()


func fit(area: Rect2, radius: float) -> void:
    # Reserve space at the corners even when the title bar is hidden.
    _inset = maxf(U.px(U.MD), ceilf(radius * .25) + U.px(U.XXS))
    position = area.position
    size = area.size
    _layout()


func present(heading: String, detail := "", art: Texture2D = null, period := 0., banner := false) -> void:
    if visible and _heading.text == heading and _detail.text == detail and _art == art \
            and _period == period and _banner == banner:
        return
    if not visible or _art != art or period <= 0.: _phase = 0.
    _heading.text = heading
    _detail.text = detail
    _art = art
    _period = period
    _banner = banner
    show()
    _layout()


func _layout() -> void:
    if not visible: return
    var width := minf(336., maxf(0., size.x - 2. * _inset))
    var height := maxf(0., size.y - 2. * _inset)
    var title_height := float(_heading.get_line_height())
    _heading.visible = not _heading.text.is_empty() and width >= 36. and height >= title_height
    if not _heading.visible: title_height = 0.
    var detail_gap := float(U.px(U.XS)) if _heading.visible else 0.
    var banner_padding := float(U.px(U.SNUG)) if _banner else 0.
    var detail_width := maxf(0., width - 3. * banner_padding)
    _detail.size.x = detail_width
    var line_height := float(_detail.get_line_height() + 1)
    var lines := clampi(floori((height - title_height - detail_gap - 2. * banner_padding) / line_height), 0, 3)
    _detail.visible = not _detail.text.is_empty() and detail_width >= 36. and lines > 0
    var detail_height := 0.
    if _detail.visible:
        _detail.max_lines_visible = lines
        detail_height = line_height * mini(lines, _detail.get_line_count())
    else:
        detail_gap = 0.
    var text_height := title_height + detail_gap + detail_height
    var badge_side := minf(74., minf(width, height - text_height - U.px(U.MD)))
    _badge.visible = _art != null and badge_side >= 34.
    var badge_height := badge_side + U.px(U.MD) if _badge.visible else 0.
    var top := _inset + banner_padding if _banner else (size.y - badge_height - text_height) * .5
    if _badge.visible:
        _badge.position = Vector2((size.x - badge_side) * .5, top).round()
        _badge.size = Vector2.ONE * badge_side
    _heading.position = Vector2((size.x - width) * .5, top + badge_height).round()
    _heading.size = Vector2(width, title_height)
    _detail.position = Vector2((size.x - detail_width) * .5, top + badge_height + title_height + detail_gap).round()
    _detail.size = Vector2(detail_width, detail_height)
    _banner_rect = Rect2(Vector2((size.x - width) * .5, _inset).round(), Vector2(width, detail_height + 2. * banner_padding))
    _sync_motion()
    _badge.queue_redraw()
    queue_redraw()


func _sync_motion() -> void:
    set_process(is_visible_in_tree() and _badge.visible and _period > 0.)


func _process(delta: float) -> void:
    _phase = fposmod(_phase + delta / _period, 1.)
    _badge.queue_redraw()


func _draw() -> void:
    if _banner and _detail.visible:
        draw_style_box(_banner_style, _banner_rect)


func _draw_badge() -> void:
    if not _art or not _badge.visible: return
    var center := _badge.size * .5
    var radius := center.x - 2.
    _badge.draw_circle(center, radius * .81, U.background(&"desktop.window_status_badge"), true, -1., true)
    _badge.draw_arc(center, radius, 0., TAU, 64, U.color(TRACK), 1.5, true)
    var start := -PI * .5 + _phase * TAU
    _badge.draw_arc(center, radius, start, start + TAU * .24, 24, U.color(ACCENT), 2.5, true)
    var art_size := _art.get_size()
    var extent := art_size * (radius * 1.12 / maxf(art_size.x, art_size.y))
    _badge.draw_texture_rect(_art, Rect2((center - extent * .5).round(), extent), false)
