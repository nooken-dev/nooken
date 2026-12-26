extends RefCounted
## Parts for the bar HUD: sizes from [ui.bars], colours from the bars palette,
## line icons drawn at their exact pixel size, and the surfaces every bar,
## popover and window shares. Bar roots are scaled so one unit is one screen pixel.
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const Interface := preload("res://ui/interface_theme.gd")
const Palette := preload("res://ui/palette.gd")
const Ink := preload("res://ui/ink.gd")
const SECTION := "ui.bars"

# Default, lower and upper bound. Keep in step with config.d/ui-bars.toml.
const SIZES := {
    "reference_width_px": [1920., 1280., 3840.], "reference_height_px": [1080., 720., 2400.],
    "edge_px": [20., 8., 48.], "gap_px": [12., 4., 32.], "dock_gap_px": [16., 4., 32.],
    "bar_height_px": [52., 36., 64.], "bar_radius_px": [14., 0., 24.], "bar_padding_px": [8., 0., 16.],
    "bar_spacing_px": [4., 0., 12.], "dock_height_px": [64., 48., 96.], "dock_radius_px": [18., 0., 32.],
    "dock_padding_px": [8., 0., 16.], "dock_spacing_px": [4., 0., 16.], "cell_px": [48., 36., 64.],
    "cell_gap_px": [0., 0., 8.], "cell_tile_px": [40., 24., 56.], "control_px": [36., 28., 48.],
    "small_control_px": [30., 24., 40.], "control_radius_px": [10., 0., 16.],
    "small_control_radius_px": [8., 0., 16.], "icon_px": [20., 14., 28.], "icon_small_px": [16., 12., 24.],
    "icon_stroke": [1.75, 1., 3.], "divider_margin_px": [8., 0., 12.],
    "divider_px": [24., 12., 40.], "widget_width_px": [320., 240., 480.], "card_radius_px": [12., 0., 24.],
    "row_px": [44., 32., 64.], "agent_row_px": [52., 40., 72.], "switcher_width_px": [380., 280., 520.],
    "toast_width_px": [420., 280., 640.], "toast_seconds": [6., 1., 30.], "window_width_px": [1280., 960., 1600.],
    "window_height_px": [800., 600., 1000.], "window_radius_px": [16., 0., 24.], "sidebar_px": [248., 180., 320.],
    "content_padding_px": [28., 12., 48.], "narrow_width_px": [1600., 1024., 2560.],
    "snap_px": [12., 0., 48.], "nudge_px": [8., 1., 32.], "nudge_fast_px": [32., 8., 128.],
    "grip_px": [16., 10., 32.], "widget_min_width_px": [240., 160., 480.], "widget_min_height_px": [120., 60., 600.],
    "type_title_px": [24., 18., 32.], "type_window_px": [20., 16., 26.], "type_control_px": [15., 12., 18.],
    "type_secondary_px": [13., 11., 16.], "type_label_px": [12.5, 10., 15.], "type_key_px": [12., 9., 14.],
    "weight_body": [500., 300., 700.], "weight_secondary": [550., 400., 700.], "weight_control": [600., 400., 800.], "weight_title": [700., 500., 900.],
}
# Tile tones from the spec: world, work, make, people and agents, system.
const TONES := {"w": "tile_world", "k": "tile_work", "m": "tile_make", "r": "tile_people", "n": "tile_system"}
# Stock Ink symbols used when the recipe has no ui_<name> icon.
const FALLBACK := {
    "menu": "list", "pin": "location", "dn": "down", "up": "up", "gear": "settings", "bell": "bell",
    "srch": "find", "plus": "plus", "x": "close", "grid": "grid", "user": "person", "brief": "work",
    "bag": "bag", "img": "photos", "ham": "build", "mon": "desktop", "help": "help", "right": "right",
    "left": "left", "check": "check", "eye": "eye", "archive": "bag", "map": "location", "shirt": "shirt",
    "palm": "island", "moon": "moon", "sun": "sun", "term": "terminal", "code": "terminal", "spark": "spark",
    "net": "browser", "radio": "note", "cam": "camera", "phone": "phone", "watch": "clock", "vr": "visor",
    "lantern": "sun", "move": "move", "undo": "undo", "redo": "redo", "trash": "trash", "copy": "copy",
    "more": "more", "lock": "lock", "min": "minus", "max": "window_maximize", "ext": "launch", "chat": "send",
    "doc": "file", "fold": "folder", "side": "corner", "key": "keyboard", "vol": "volume", "wifi": "wifi",
    "batt": "battery", "sl": "sliders", "printer": "cube", "bot": "agent", "puz": "group", "pal": "paint",
    "info": "help", "star": "spark", "dl": "download", "layers": "group", "rot": "rotate",
}

# No bar text draws smaller than this many screen pixels, even on small screens.
const TYPE_FLOOR := 12

static var scale := 1.        # Screen pixels per reference pixel.
static var density := 1.      # Screen pixels per canvas unit.
static var screen := Vector2(1920, 1200)
static var _icons := {}


static func active() -> bool:
    return Interface.layout("hud").get("style", "stock") == "bars"


## Measure the window once per resize. Bar roots use `1 / density` as their scale.
static func measure(viewport: Viewport) -> void:
    density = maxf(.01, viewport.get_final_transform().get_scale().y)
    screen = viewport.get_visible_rect().size * density
    var wide: float = screen.x / value("reference_width_px")
    var tall: float = screen.y / value("reference_height_px")
    scale = clampf(minf(wide, tall), .5, 3.)


static func value(key: String) -> float:
    var rule: Array = SIZES[key]
    return Config.number(SECTION, key, rule[0], rule[1], rule[2])


## A size in whole screen pixels.
static func n(key: String) -> int:
    return roundi(value(key) * scale)


static func of(reference: float) -> int:
    return roundi(reference * scale)


## A type size in screen pixels, never under the floor.
static func type(reference: float) -> int:
    return maxi(TYPE_FLOOR, of(reference))


## A window's frame in screen pixels. The reference size grows on large screens but never
## shrinks below it: on a small screen the frame takes what room there is between the top
## and bottom bars instead, and the type keeps its real size.
static func window_rect(reference: Vector2) -> Rect2:
    var edge := float(n("edge_px"))
    var top := edge + of(52) + of(8)
    var bottom := edge + of(64) + of(8)
    var want := reference * maxf(scale, 1.)
    var px := Vector2(minf(want.x, screen.x - 2. * edge), minf(want.y, screen.y - top - bottom))
    var at := Vector2((screen.x - px.x) * .5, top + (screen.y - top - bottom - px.y) * .5)
    return Rect2(at.round(), px.round())


static func narrow() -> bool:
    return screen.x < value("narrow_width_px")


static func c(role: String) -> Color:
    return Palette.resolve(StringName("bars." + role))


static func weight(kind: String) -> int:
    return int(value("weight_" + kind))


# ---------- icons ----------

static func path(id: String) -> String:
    var custom := Interface.icon("ui_" + id)
    if custom: return custom
    return Ink.STROKES.get(FALLBACK.get(id, id), Ink.STROKES.help)


## A line icon rasterised at exactly `side` screen pixels.
static func icon(id: String, side: int, color: Color) -> Texture2D:
    var key := "%s:%d:%s:%s" % [id, side, color.to_html(), path(id).hash()]
    if _icons.has(key): return _icons[key]
    var stroke := value("icon_stroke")
    var source := ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 24 24">' +
        '<path fill="none" stroke="#%s" stroke-opacity="%f" stroke-width="%s" stroke-linecap="round"' +
        ' stroke-linejoin="round" d="%s"/></svg>') % [side, side, color.to_html(false), color.a, stroke, path(id)]
    var texture := _raster(source)
    _icons[key] = texture
    return texture


## An icon on a rounded tile, as the spec's `.t` parts. A numbered tile (a pocket)
## draws a smaller glyph nudged up and left, leaving its corner to the number.
static func tile(id: String, tone: String, side: int, numbered := false) -> Texture2D:
    var fill := c(TONES.get(tone, "tile_system"))
    var ink := c(TONES.get(tone, "tile_system") + "_ink")
    var ring := c("tile_line")
    var key := "tile:%s:%s:%d:%s:%s:%s:%s" % [id, tone, side, fill.to_html(), ink.to_html(), path(id).hash(), numbered]
    if _icons.has(key): return _icons[key]
    var radius := tile_radius(side)
    var glyph := side * (.55 if numbered else .62)
    var offset := (side - glyph) * .5 - (side * .05 if numbered else 0.)
    var factor := glyph / 24.
    var source := ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' +
        '<rect width="%d" height="%d" rx="%s" fill="#%s"/>' +
        '<rect x=".5" y=".5" width="%s" height="%s" rx="%s" fill="none" stroke="#%s" stroke-opacity="%f"/>' +
        '<path transform="translate(%s %s) scale(%s)" fill="none" stroke="#%s" stroke-width="%s"' +
        ' stroke-linecap="round" stroke-linejoin="round" d="%s"/></svg>') % [
            side, side, side, side, side, side, radius, fill.to_html(false),
            side - 1, side - 1, radius - .5, ring.to_html(false), ring.a,
            offset, offset, factor, ink.to_html(false), value("icon_stroke"), path(id)]
    var texture := _raster(source)
    _icons[key] = texture
    return texture


## An icon tile with a picture inside: a native app icon or an item's art,
## resampled once to `art_side` whole pixels and centred on the neutral tile.
static func tile_with(parent: Node, texture: Texture2D, tile_side: int, art_side: int) -> Control:
    var frame := Panel.new()
    var style := box("tile_system", tile_radius(tile_side), "", false, "tile_line")
    frame.add_theme_stylebox_override("panel", style)
    frame.custom_minimum_size = Vector2(tile_side, tile_side)
    frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var art := picture(frame, resampled(texture, art_side), art_side)
    art.position = Vector2.ONE * floorf((tile_side - art_side) * .5)
    art.size = Vector2(art_side, art_side)
    if parent: parent.add_child(frame)
    return frame


## A picture resampled to fit `side` whole pixels, so raster icons from the
## icon theme stay sharp instead of being filtered on every frame.
static func resampled(texture: Texture2D, side: int) -> Texture2D:
    if not texture or side <= 0: return texture
    var key := "fit:%d:%d" % [texture.get_rid().get_id(), side]
    if _icons.has(key): return _icons[key]
    var image := _image(texture)
    if not image: return texture
    var fit := side / maxf(1., maxf(image.get_width(), image.get_height()))
    image.resize(maxi(1, roundi(image.get_width() * fit)), maxi(1, roundi(image.get_height() * fit)), Image.INTERPOLATE_LANCZOS)
    var result := ImageTexture.create_from_image(image)
    _icons[key] = result
    return result


## A photo cut to a square thumbnail with rounded corners, `side` pixels wide.
static func thumbnail(texture: Texture2D, side: int, radius: float) -> Texture2D:
    if not texture or side <= 0: return texture
    var key := "thumb:%d:%d:%s" % [texture.get_rid().get_id(), side, radius]
    if _icons.has(key): return _icons[key]
    var image := _image(texture)
    if not image: return texture
    var short := mini(image.get_width(), image.get_height())
    image = image.get_region(Rect2i((image.get_width() - short) / 2, (image.get_height() - short) / 2, short, short))
    image.resize(side, side, Image.INTERPOLATE_LANCZOS)
    # Round the corners with a one-pixel soft edge.
    for y in side:
        for x in side:
            var dx := maxf(0., maxf(radius - x - .5, x + .5 - (side - radius)))
            var dy := maxf(0., maxf(radius - y - .5, y + .5 - (side - radius)))
            if dx <= 0. or dy <= 0.: continue
            var cover := clampf(radius - Vector2(dx, dy).length() + .5, 0., 1.)
            var pixel := image.get_pixel(x, y)
            pixel.a *= cover
            image.set_pixel(x, y, pixel)
    var result := ImageTexture.create_from_image(image)
    _icons[key] = result
    return result


static func _image(texture: Texture2D) -> Image:
    var image := texture.get_image()
    if not image or image.is_empty(): return null
    image = image.duplicate()
    if image.is_compressed(): image.decompress()
    image.convert(Image.FORMAT_RGBA8)
    return image


static func tile_radius(side: int) -> float:
    # 22 → 6, 28 → 8, 32 → 9, 40 → 11, 48 → 12, 56 → 14 at the reference size.
    return roundf(side * (.29 if side <= of(32) else (.275 if side <= of(40) else .25)))


static func _raster(source: String) -> Texture2D:
    var image := Image.new()
    if image.load_svg_from_string(source) != OK: return null
    return ImageTexture.create_from_image(image)


static func forget_icons() -> void:
    _icons.clear()


# ---------- surfaces ----------

## A filled rounded box. Shadow is "", "float" (bars, widgets) or "window" (windows, popovers).
static func box(fill: String, radius: float, shadow := "", ring := true, outline := "", width := 1) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = c(fill) if fill else Color.TRANSPARENT
    style.set_corner_radius_all(int(radius))
    style.corner_detail = 12
    style.anti_aliasing = true
    if outline:
        style.border_color = c(outline)
        style.set_border_width_all(width)
    elif ring and fill:
        style.border_color = c("ring")
        style.set_border_width_all(1)
    match shadow:
        "float":
            style.shadow_color = c("float_shadow")
            style.shadow_size = of(10)
            style.shadow_offset = Vector2(0, of(4))
        "window":
            style.shadow_color = c("window_shadow")
            style.shadow_size = of(28)
            style.shadow_offset = Vector2(0, of(14))
    return style


static func padded(style: StyleBoxFlat, x: float, y := -1.) -> StyleBoxFlat:
    style.content_margin_left = x
    style.content_margin_right = x
    style.content_margin_top = x if y < 0. else y
    style.content_margin_bottom = x if y < 0. else y
    return style


static func panel(parent: Node, fill: String, radius: float, shadow := "", pad_x := 0., pad_y := -1.) -> PanelContainer:
    var p := PanelContainer.new()
    p.add_theme_stylebox_override("panel", padded(box(fill, radius, shadow), pad_x, pad_y))
    p.mouse_filter = Control.MOUSE_FILTER_STOP
    if parent: parent.add_child(p)
    return p


static func hbox(parent: Node, gap: int, align := BoxContainer.ALIGNMENT_BEGIN) -> HBoxContainer:
    var b := HBoxContainer.new()
    b.add_theme_constant_override(&"separation", gap)
    b.alignment = align
    b.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if parent: parent.add_child(b)
    return b


static func vbox(parent: Node, gap: int, align := BoxContainer.ALIGNMENT_BEGIN) -> VBoxContainer:
    var b := VBoxContainer.new()
    b.add_theme_constant_override(&"separation", gap)
    b.alignment = align
    b.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if parent: parent.add_child(b)
    return b


static func box_for(vertical: bool, parent: Node, gap: int) -> BoxContainer:
    return vbox(parent, gap, BoxContainer.ALIGNMENT_CENTER) if vertical else hbox(parent, gap, BoxContainer.ALIGNMENT_CENTER)


static func label(parent: Node, words: String, size_key: String, weight_kind := "body", color := "ink") -> Label:
    # Soft body text gets its own weight so small grey lines stay firm on screen.
    if weight_kind == "body" and color == "soft": weight_kind = "secondary"
    var l := Label.new()
    l.text = words
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    l.add_theme_font_override(&"font", U.font(weight(weight_kind)))
    l.add_theme_font_size_override(&"font_size", maxi(TYPE_FLOOR, n(size_key)))
    l.add_theme_color_override(&"font_color", c(color))
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    if parent: parent.add_child(l)
    return l


## Keep a fixed-height row or tile tall enough for its text. On a small window the row
## shrinks with the reference size, but type stops at the floor and would spill over.
static func fit_height(b: Control, content: Control, padding: int) -> void:
    var height := b.custom_minimum_size.y
    var grow := func(): b.custom_minimum_size.y = maxf(height, content.get_combined_minimum_size().y + padding)
    content.minimum_size_changed.connect(grow)
    grow.call()


static func trim(l: Label) -> Label:
    l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    l.clip_text = true
    l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    return l


static func picture(parent: Node, texture: Texture2D, side: int) -> TextureRect:
    var t := TextureRect.new()
    t.texture = texture
    t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    t.custom_minimum_size = Vector2(side, side)
    t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    t.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    t.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if parent: parent.add_child(t)
    return t


static func glyph(parent: Node, id: String, small := false, color := "ink") -> TextureRect:
    var side := n("icon_small_px" if small else "icon_px")
    return picture(parent, icon(id, side, c(color)), side)


static func tile_rect(parent: Node, id: String, tone: String, reference_side: float) -> TextureRect:
    var side := of(reference_side)
    return picture(parent, tile(id, tone, side), side)


## A round face clipped from a portrait. `focus` picks the vertical centre and `zoom` the crop.
## Where a face portrait puts the eyes (share of the circle's height) and how wide the
## face is (share of its width), so every character reads at the same size and height.
const EYE_LINE := .45
const FACE_FILL := .62

## A round (or rounded-square) portrait. A picture that is already a face fills the frame.
## A larger picture (a full body) passes `face_frame`: {"eyes": Vector2 (share of the
## picture's width and height), "face": the face's share of the picture's width}. It is
## then scaled and placed on the eyes, whatever hat or hair sits above them.
static func face(parent: Node, texture: Texture2D, reference_side: float, backdrop := Color("#f3e3cc"),
        face_frame := {}, square := false) -> Control:
    var side := of(reference_side)
    var frame := Panel.new()
    var disc := box("", tile_radius(side) if square else side * .5, "", false)
    disc.bg_color = backdrop
    frame.add_theme_stylebox_override("panel", disc)
    frame.custom_minimum_size = Vector2(side, side)
    frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    if texture:
        var art := TextureRect.new()
        art.name = "Face"
        art.texture = texture
        art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        art.mouse_filter = Control.MOUSE_FILTER_IGNORE
        frame.add_child(art)
        if face_frame.has("eyes") and face_frame.has("face"):
            var eyes: Vector2 = face_frame.eyes
            var width := side * FACE_FILL / float(face_frame.face)
            var height := width * texture.get_height() / maxf(1., texture.get_width())
            art.stretch_mode = TextureRect.STRETCH_SCALE
            art.size = Vector2(width, height)
            art.position = Vector2(side * .5 - eyes.x * width, side * EYE_LINE - eyes.y * height)
            art.set_meta(&"face_frame", face_frame)
        else:
            art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
            art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if parent: parent.add_child(frame)
    return frame


static func divider(parent: Node, vertical_bar := false) -> Control:
    var holder := MarginContainer.new()
    var m := n("divider_margin_px")
    holder.add_theme_constant_override(&"margin_left" if not vertical_bar else &"margin_top", m)
    holder.add_theme_constant_override(&"margin_right" if not vertical_bar else &"margin_bottom", m)
    holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var line := ColorRect.new()
    line.color = c("line")
    line.mouse_filter = Control.MOUSE_FILTER_IGNORE
    line.custom_minimum_size = Vector2(1, n("divider_px")) if not vertical_bar else Vector2(of(28), 1)
    line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    holder.add_child(line)
    holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    if parent: parent.add_child(holder)
    return holder


static func keycap(parent: Node, words: String, on_primary := false) -> PanelContainer:
    var cap := PanelContainer.new()
    var style := box("" if on_primary else "surface_alt", of(5), "", false, "on_primary" if on_primary else "outline")
    if on_primary: style.border_color.a = .75
    cap.add_theme_stylebox_override("panel", padded(style, of(6), of(4)))
    cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
    cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var l := label(cap, words, "type_key_px", "title", "on_primary" if on_primary else "soft")
    if on_primary: l.modulate.a = .75
    l.add_theme_constant_override(&"line_spacing", 0)
    if parent: parent.add_child(cap)
    return cap


static func pill(parent: Node, words: String, sun := false) -> PanelContainer:
    var p := PanelContainer.new()
    p.add_theme_stylebox_override("panel", padded(box("sun_pill" if sun else "selected", of(999), "", false), of(8), of(3)))
    p.mouse_filter = Control.MOUSE_FILTER_IGNORE
    p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    label(p, words, "type_label_px", "title", "sun_ink" if sun else "ink").add_theme_font_size_override(&"font_size", type(12))
    if parent: parent.add_child(p)
    return p


## A progress track, 6 tall.
static func track(parent: Node, fraction: float, width := -1.) -> Control:
    var back := Panel.new()
    back.add_theme_stylebox_override("panel", box("line", of(3), "", false))
    back.custom_minimum_size = Vector2(maxf(0., width), of(6))
    back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    back.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var bar := Panel.new()
    bar.add_theme_stylebox_override("panel", box("ink", of(3), "", false))
    bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
    back.add_child(bar)
    var place := func():
        bar.position = Vector2.ZERO
        bar.size = Vector2(back.size.x * clampf(fraction, 0., 1.), back.size.y)
    back.resized.connect(place)
    place.call()
    if parent: parent.add_child(back)
    return back


# ---------- buttons ----------

## Button kinds: "plain", "sec" (outlined), "pri" (navy main action), "dng" (danger outline).
## An on/off switch: a 44 × 24 pill, ink when on, with a white knob.
static func switch(parent: Node, on: bool, toggled: Callable, words: String) -> Button:
    var b := Button.new()
    b.toggle_mode = true
    b.button_pressed = on
    b.accessibility_name = words
    b.tooltip_text = words
    b.focus_mode = Control.FOCUS_ALL
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    b.custom_minimum_size = Vector2(of(44), of(24))
    b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    b.size_flags_horizontal = Control.SIZE_SHRINK_END
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
        b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
    var ring := box("", of(14), "", false, "ink", 2)
    ring.expand_margin_left = 2
    ring.expand_margin_right = 2
    ring.expand_margin_top = 2
    ring.expand_margin_bottom = 2
    b.add_theme_stylebox_override("focus", ring)
    b.draw.connect(func():
        var r := Rect2(Vector2.ZERO, b.size)
        var track := box("primary" if b.button_pressed else "outline", r.size.y * .5, "", false)
        if b.is_hovered() and not b.button_pressed: track.bg_color = c("faint")
        b.draw_style_box(track, r)
        var knob := r.size.y - of(6)
        var x := r.size.x - knob - of(3) if b.button_pressed else float(of(3))
        b.draw_circle(Vector2(x + knob * .5, r.size.y * .5), knob * .5, c("surface")))
    b.toggled.connect(func(value: bool):
        b.queue_redraw()
        toggled.call(value))
    if parent: parent.add_child(b)
    return b


static func button(parent: Node, kind: String, action: Callable, small := false, tip := "") -> Button:
    var b := Button.new()
    b.focus_mode = Control.FOCUS_ALL
    b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    b.custom_minimum_size.y = n("small_control_px" if small else "control_px")
    b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    style_button(b, kind, small)
    if action.is_valid(): b.pressed.connect(action)
    if tip:
        b.tooltip_text = tip
        b.accessibility_name = tip
    if parent: parent.add_child(b)
    return b


static func style_button(b: Button, kind: String, small := false, selected := false) -> void:
    var radius := n("small_control_radius_px" if small else "control_radius_px")
    var base: String = {"pri": "primary", "plain": "", "sec": "", "dng": "", "ghost": ""}.get(kind, "")
    var outline := "outline" if kind in ["sec", "dng"] else ""
    var rest := "selected" if selected else base
    var states := {
        "normal": box(rest, radius, "", false, outline),
        "hover": box(base if kind == "pri" else ("selected" if selected else "hover"), radius, "", false, outline),
        "pressed": box(base if kind == "pri" else "selected", radius, "", false, outline),
        "disabled": box(base, radius, "", false, outline),
    }
    if kind == "pri":
        states.hover.bg_color = c("primary").lerp(c("on_primary"), .12)
        states.pressed.bg_color = c("primary").lerp(Color.BLACK, .12)
    states["hover_pressed"] = states.pressed
    for state: String in states:
        b.add_theme_stylebox_override(state, states[state])
    var ring := box("", radius + of(3), "", false, "ink", of(2))
    ring.set_expand_margin_all(of(3))
    b.add_theme_stylebox_override("focus", ring)
    var ink := c("on_primary") if kind == "pri" else (c("danger") if kind == "dng" else c("ink"))
    for key: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
        b.add_theme_color_override(key, ink)
    b.add_theme_color_override(&"font_disabled_color", c("faint"))
    b.set_meta(&"bar_kind", kind)


## Lay out an icon, words, second line and keycap inside a button, as `.btn` does.
static func content(b: Button, icon_id := "", words := "", second := "", key := "", small := false,
        trailing := "") -> HBoxContainer:
    var row := hbox(b, of(8), BoxContainer.ALIGNMENT_CENTER)
    row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var kind: String = b.get_meta(&"bar_kind", "plain")
    var ink := "on_primary" if kind == "pri" else ("danger" if kind == "dng" else "ink")
    var pad := of(10 if small else 12) if words else 0
    # A tooltip that only repeats the visible label and key cap adds nothing and
    # covers the bar; the accessible name keeps both.
    if words and b.tooltip_text.replace(key, "").strip_edges() == words: b.tooltip_text = ""
    row.offset_left = pad
    row.offset_right = -pad
    if icon_id: glyph(row, icon_id, small, ink)
    if words:
        if second and not narrow():
            var stack := two_lines(row)
            label(stack, words, "type_control_px", "control", ink).add_theme_constant_override(&"line_spacing", 0)
            label(stack, second, "type_label_px", "body", "soft")
        else:
            label(row, words, "type_control_px" if not small else "type_secondary_px", "control", ink)
    if trailing: glyph(row, trailing, true, ink)
    if key: keycap(row, key, kind == "pri")
    fit_width(b, row, pad)
    return row


## A title over a subtitle, centred on its row by the ink rather than the line boxes:
## from the top of the first line's capitals to the second line's baseline. The holder
## takes the row's height without asking for more, so a pair taller than its button
## lets its blank line padding overhang instead of pushing the tile and chevron down.
static func two_lines(parent: Node) -> VBoxContainer:
    var holder := Control.new()
    holder.name = "TwoLines"
    holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
    holder.size_flags_vertical = Control.SIZE_FILL
    parent.add_child(holder)
    var stack := vbox(holder, 0, BoxContainer.ALIGNMENT_BEGIN)
    stack.add_theme_constant_override(&"separation", 0)
    var place := centre_ink.bind(holder, stack)
    holder.resized.connect(place)
    stack.minimum_size_changed.connect(place)
    stack.sort_children.connect(place)
    return stack


## The ink of a stack of labels inside it: x = top of the first line's capitals,
## y = last line's baseline, z = last line's descent (screen px).
static func ink_span(stack: Control) -> Vector3:
    var lines: Array[Label] = []
    for child in stack.get_children():
        if child is Label and child.visible and child.text != "": lines.append(child)
    if lines.is_empty(): return Vector3.ZERO
    var first := lines[0]
    var last := lines[-1]
    var top := _text_top(first) + first.get_theme_font("font").get_ascent(_font_size(first)) \
        - cap_height(first.get_theme_font("font"), _font_size(first))
    var baseline := _text_top(last) + last.get_theme_font("font").get_ascent(_font_size(last))
    return Vector3(top, baseline, last.get_theme_font("font").get_descent(_font_size(last)))


## How far (screen px) the ink of a stack of labels sits below the stack's middle.
static func ink_offset(stack: Control) -> float:
    var ink := ink_span(stack)
    return (ink.x + ink.y) * .5 - stack.size.y * .5 if ink != Vector3.ZERO else 0.


static func centre_ink(holder: Control, stack: Control) -> void:
    if not is_instance_valid(holder) or not is_instance_valid(stack): return
    var want := stack.get_combined_minimum_size()
    # Ask only for the visible ink (capitals to descenders), not the line boxes' padding.
    var ink := ink_span(stack)
    var need := Vector2(want.x, ceilf(ink.y + ink.z - ink.x))
    if holder.custom_minimum_size != need: holder.custom_minimum_size = need
    # Full width when the holder stretches (rows of notifications), else just the words.
    var fit := Vector2(maxf(want.x, holder.size.x), want.y)
    if stack.size != fit: stack.size = fit
    var at := Vector2(0., roundf((holder.size.y - want.y) * .5 - ink_offset(stack)))
    if stack.position != at: stack.position = at


static func _font_size(l: Label) -> int:
    return l.get_theme_font_size("font_size")


## Where a vertically centred single-line Label starts its text box.
static func _text_top(l: Label) -> float:
    if l.get_theme_constant(&"line_spacing") != 0: l.add_theme_constant_override(&"line_spacing", 0)
    var height := l.get_theme_font("font").get_height(_font_size(l))
    return l.position.y + (l.size.y - height) * .5


static var _caps := {}

## Height of a capital H above the baseline, read from the glyph outline (Hanken Grotesk: 0.697 em).
static func cap_height(font: Font, size: int) -> float:
    var key := "%d:%d" % [font.get_instance_id(), size]
    if _caps.has(key): return _caps[key]
    var ascent := font.get_ascent(size)
    var cap := ascent * .697
    var ts := TextServerManager.get_primary_interface()
    for rid: RID in font.get_rids():
        var glyph := ts.font_get_glyph_index(rid, size, 72, 0)
        if glyph == 0: continue
        var outline: Dictionary = ts.font_get_glyph_contours(rid, size, glyph)
        var points: PackedVector3Array = outline.get("points", PackedVector3Array())
        if points.is_empty(): continue
        var high := 0.
        for p in points: high = minf(high, p.y)
        # Outlines can come oversampled; only trust a plausible capital height.
        if -high > ascent * .5 and -high < ascent * .9: cap = -high
        break
    _caps[key] = cap
    return cap


## Keep a button as wide as its laid-out content. Fonts settle once the button
## enters the tree, so the width follows the row's minimum size.
static func fit_width(b: Control, row: Control, pad: float) -> void:
    var apply := func():
        if is_instance_valid(b) and is_instance_valid(row):
            b.custom_minimum_size.x = maxf(b.custom_minimum_size.y, row.get_combined_minimum_size().x + 2. * pad)
    row.minimum_size_changed.connect(apply)
    apply.call()


## Theme for bar roots: tooltips in the spec's navy chip.
static func theme() -> Theme:
    var t := Theme.new()
    var panel_style := padded(box("tooltip", of(7), "", false), of(9), of(6))
    t.set_stylebox(&"panel", &"TooltipPanel", panel_style)
    t.set_color(&"font_color", &"TooltipLabel", c("tooltip_ink"))
    t.set_font(&"font", &"TooltipLabel", U.font(weight("control")))
    t.set_font_size(&"font_size", &"TooltipLabel", type(13))
    t.default_font = U.font(weight("body"))
    t.default_font_size = n("type_control_px")
    return t
