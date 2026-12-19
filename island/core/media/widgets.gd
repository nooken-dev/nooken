extends RefCounted
const U = preload("res://ui/paint.gd")
const NIGHT = &"media.video_panel"
const LIGHT = &"media.video_text"
const FAINT = &"media.video_secondary_text"
const ACTIVE = &"media.video_active_icon"
const MARKS = {
    "next":"M5 5L15 12L5 19ZM18 5V19",
    "previous":"M19 5L9 12L19 19ZM6 5V19",
    "repeat":"M3 10V8Q3 6 5 6H20M17 3L20 6L17 9M21 14V16Q21 18 19 18H4M7 15L4 18L7 21",
    "captions":"M5 4H19Q22 4 22 7V17Q22 20 19 20H5Q2 20 2 17V7Q2 4 5 4ZM10 9H8Q6 9 6 11V13Q6 15 8 15H10M18 9H16Q14 9 14 11V13Q14 15 16 15H18",
    "queue":"M3 5H21M3 11H13M3 17H10M16 12L22 16L16 20Z",
    "tracks":"M3 10V14M8 6V18M13 3V21M18 8V16M22 11V13",
    "previous10":"M9 1L5 5L9 8M5 5Q13 1 18 6A9 9 0 1 1 3 12M7 11L9 10V16M14 10Q12 10 12 13Q12 16 14 16Q16 16 16 13Q16 10 14 10Z",
    "next10":"M15 1L19 5L15 8M19 5Q11 1 6 6A9 9 0 1 0 21 12M8 11L10 10V16M15 10Q13 10 13 13Q13 16 15 16Q17 16 17 13Q17 10 15 10Z",
    "rewind":"M9 1L5 5L9 8M5 5Q13 1 18 6A9 9 0 1 1 3 12",
    "fast_forward":"M15 1L19 5L15 8M19 5Q11 1 6 6A9 9 0 1 0 21 12",
}
static var cache := {}


static func icon(key: String, paint: Variant) -> Texture2D:
    if not MARKS.has(key):
        return U.glyph_texture(key, paint, key == "play")
    var color := U.foreground(paint)
    var name := key + color.to_html()
    if not cache.has(name):
        var width := "1.7" if "10" in key else "2"
        var path := '<path stroke="#%s" stroke-opacity="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round" fill="none" d="%s"/>' % [color.to_html(false), color.a, width, MARKS[key]]
        var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 24 24">' + path + '</svg>'
        var img := Image.new()
        img.load_svg_from_string(svg)
        img.generate_mipmaps()
        if cache.size() >= 128: cache.clear()
        cache[name] = ImageTexture.create_from_image(img)
    return cache[name]

static func paint_icon(target: Control, key: String, paint: Variant) -> void:
    U.bind_appearance(target, ^"icon" if target is Button else ^"texture", icon.bind(key, paint))


static func button(row: Node, key: String, tip: String, action: Callable,
        size := 42, bg := U.CLEAR, fg := U.INK) -> Button:
    var result := U.button(row, "", action, bg, fg, "", size, 0, size / 2)
    paint_icon(result, key, fg)
    result.custom_minimum_size.x = size
    result.add_theme_constant_override("icon_max_width", roundi(size * .55))
    result.tooltip_text = tip
    result.focus_mode = Control.FOCUS_NONE
    return result


static func slider(row: Node, width: int, dark: bool, thin := false) -> HSlider:
    var item := HSlider.new()
    row.add_child(item)
    item.custom_minimum_size = Vector2(width, 16 if thin else 22)
    item.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    item.focus_mode = Control.FOCUS_NONE
    item.size_flags_vertical = U.MID
    item.scrollable = false
    var mode := "video" if dark else "record"
    var thick := 2 if thin else 3
    item.add_theme_stylebox_override("slider", U.plate(_slider_paint(mode, "track"), 6, 5, thick))
    item.add_theme_stylebox_override("grabber_area", U.plate(_slider_paint(mode, "progress"), 6, 5, thick))
    item.add_theme_stylebox_override("grabber_area_highlight", U.plate(_slider_paint(mode, "progress_hover"), 6, 5, thick))
    var size := 11 if thin else 15
    for style: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
        var part := "thumb" if style == "grabber" else ("thumb_hover" if style == "grabber_highlight" else "thumb_disabled")
        U.bind_appearance(item, NodePath("theme_override_icons/" + style), _thumb.bind(_slider_paint(mode, part), size))
    return item


static func _slider_paint(mode: String, part: String) -> StringName:
    return StringName("media.%s_%s" % [mode, part])


static func _thumb(paint: StringName, size: int) -> Texture2D:
    var color := U.color(paint)
    var key := "thumb%d:%s" % [size, color.to_html()]
    if not cache.has(key):
        var img := Image.new()
        img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 16 16"><circle cx="8" cy="8" r="7.6" fill="#%s" fill-opacity="%s"/></svg>' % [size, size, color.to_html(false), color.a])
        if cache.size() >= 128: cache.clear()
        cache[key] = ImageTexture.create_from_image(img)
    return cache[key]


static func timeline(parent: Node, m, dark: bool, thin := false) -> HSlider:
    var bar := slider(parent, 0, dark, thin)
    bar.name = "PlaybackTimeline"
    bar.step = .01
    U.stretch(bar)
    bar.drag_started.connect(func(): m.scrub(bar.value))
    bar.value_changed.connect(func(value):
        if m._scrub >= 0. or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            m.scrub(value)
        else:
            m.seek(value)
    )
    bar.drag_ended.connect(func(_changed): m.seek(bar.value))
    _preview(bar, m, dark, thin)
    return bar


static func _preview(bar: HSlider, m, dark: bool, thin: bool) -> void:
    # Scrubbing only updates this label. One exact seek is sent on release.
    var bubble := U.sheet(bar, U.PAPER if dark else U.PINE, 13, 10, 5, 3)
    bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
    bubble.hide()
    var hint := U.trim(U.txt(bubble, "", 15, U.INK if dark else U.WHITE, 870, HORIZONTAL_ALIGNMENT_CENTER))
    hint.name = "PlaybackCue"
    var radius := 5.5 if thin else 7.5
    bar.mouse_exited.connect(bubble.hide)
    bar.visibility_changed.connect(bubble.hide)
    bar.drag_ended.connect(func(_changed): bubble.hide())
    U.watch_draw(bar)
    bar.gui_input.connect(func(event):
        if not event is InputEventMouseMotion or not bar.editable:
            return
        var width := maxf(1., bar.size.x - 2. * radius)
        var fraction := clampf((event.position.x - radius) / width, .0, 1.)
        var seconds: float = fraction * m.length()
        var cue := U.num_time(seconds)
        var chapters: Array = m.metadata.get("chapters", [])
        for i in range(chapters.size() - 1, -1, -1):
            if seconds >= chapters[i].time:
                var title: String = chapters[i].title
                cue += "   ·   " + (title if title else "Chapter %d" % (i + 1))
                break
        if hint.text != cue or not bubble.visible:
            hint.text = cue
            var text_width := hint.get_theme_font("font").get_string_size(cue, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
            bubble.size = Vector2(minf(ceilf(text_width + 25.), minf(320., bar.size.x)), 33.)
        bubble.position = Vector2(clampf(event.position.x - bubble.size.x * .5, .0, maxf(.0, bar.size.x - bubble.size.x)), -38.)
        bubble.show()
    )
    bar.draw.connect(func():
        var chapters: Array = m.metadata.get("chapters", [])
        if not bar.editable or chapters.size() > 64:
            return
        var width := bar.size.x - 2. * radius
        var y := bar.size.y * .5
        var thumb := radius + width * bar.ratio
        for chapter in chapters:
            if chapter.time > .0 and chapter.time < bar.max_value:
                var x: float = radius + width * chapter.time / bar.max_value
                if absf(thumb - x) > radius + 1.:
                    bar.draw_line(Vector2(x, y - 4.), Vector2(x, y + 4.),
                        U.color(&"media.video_chapter_tick" if dark else &"media.record_chapter_tick"), 1.8, true)
    )


static func volume(row: Node, m, dark: bool, width := 91) -> HSlider:
    var bar := slider(row, width, dark, true)
    bar.name = "PlaybackVolume"
    bar.value = m.gain
    bar.tooltip_text = "Volume"
    bar.value_changed.connect(m._volume)
    return bar


static func clocks(m) -> String:
    return U.num_time(m.position()) + "   /   " + U.num_time(m.length())


static func update(bar: HSlider, m) -> void:
    bar.editable = m.ready() and m.player.get("seekable", false) and m.length() > .0
    var top := maxf(1., m.length())
    if not is_equal_approx(bar.max_value, top):
        bar.set_value_no_signal(0.)
        bar.max_value = top
    bar.set_value_no_signal(m.position())
