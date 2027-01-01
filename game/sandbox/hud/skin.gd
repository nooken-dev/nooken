extends RefCounted
## Shared visual vocabulary for the sandbox only. Paint still supplies the
## controls, translations, metrics, glyphs and live appearance bindings.
const U := preload("res://ui/paint.gd")
const Box := preload("res://sandbox/hud/enamel_box.gd")
const Face := Box.Face
const BODY := preload("res://sandbox/type/BarlowSemiCondensed-SemiBold.ttf")
const DISPLAY := preload("res://sandbox/type/BarlowCondensed-ExtraBoldItalic.ttf")
static var _fonts: Dictionary[bool, FontVariation] = {}


static func font(display := false) -> Font:
    if not _fonts.has(display):
        var f := FontVariation.new()
        f.base_font = DISPLAY if display else BODY
        f.fallbacks = [U.font(U.HEAVY if display else U.STRONG)]
        _fonts[display] = f
    return _fonts[display]


static func typeface(item: Control, display := false) -> void:
    U.bind_appearance(item, ^"theme_override_fonts/font", font.bind(display))


static func theme() -> Theme:
    var t := U.theme().duplicate() as Theme
    t.set_stylebox("panel", "TooltipPanel", Box.new(Face.WELL, U.MD, U.SM))
    t.set_font("font", "TooltipLabel", font())
    t.set_color("font_color", "TooltipLabel", U.color(&"sandbox.readout"))
    return t


static func label(item: Label, display := false) -> Label:
    typeface(item, display)
    item.uppercase = display
    return item


static func panel(item: Control, face: Box.Face, x: Variant = 0, y: Variant = 0) -> void:
    item.add_theme_stylebox_override("panel", Box.new(face, x, y))
    U.watch_draw(item)


static func sheet(parent: Control, x := U.LG, y := U.LG) -> PanelContainer:
    var root := U.sheet(parent, &"sandbox.ink", 0, x, y)
    panel(root, Face.SHEET, x, y)
    return root


static func scroll(parent: Control) -> ScrollContainer:
    var page := U.scroll(parent)
    var bar := page.get_v_scroll_bar()
    U.min_width(bar, U.MD)
    bar.add_theme_stylebox_override("scroll", U.plate(&"sandbox.field", 0))
    bar.add_theme_stylebox_override("grabber", U.plate(&"sandbox.rim", 0, U.XS))
    bar.add_theme_stylebox_override("grabber_highlight", U.plate(&"sandbox.windows", 0, U.XS))
    bar.add_theme_stylebox_override("grabber_pressed", U.plate(&"sandbox.hover", 0, U.XS))
    return page


static func search(item: LineEdit) -> void:
    typeface(item)
    item.add_theme_stylebox_override("normal", Box.new(Face.WELL, U.MD, U.XS))
    item.add_theme_stylebox_override("focus", Box.new(Face.FOCUS))
    U.font_color(item, &"sandbox.readout")
    U.font_color(item, &"sandbox.muted", &"font_placeholder_color")
    U.font_color(item, &"sandbox.ink", &"font_selected_color")
    U.font_color(item, &"sandbox.windows", &"caret_color")
    U.font_color(item, &"sandbox.windows", &"selection_color")
    U.font_color(item, &"sandbox.readout", &"clear_button_color")
    U.watch_draw(item)


static func button(item: Button, gold := false, pad: Variant = U.MD) -> Button:
    typeface(item)
    if item.text: U.type_size(item, U.LEAD if pad == U.MD else U.BODY)
    if not item.text: pad = 0
    for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
        var face := Face.BUTTON
        var caption := &"sandbox.readout"
        var symbol := &"sandbox.windows"
        if state == "disabled":
            face = Face.DIM
            caption = &"sandbox.muted"
            symbol = caption
        elif state != "normal":
            face = Face.HOVER if state == "hover" else Face.DOWN
            symbol = &"sandbox.hover"
        elif gold:
            face = Face.GOLD
            caption = &"sandbox.ink"
            symbol = caption
        item.add_theme_stylebox_override(state, Box.new(face, pad))
        var key := &"font_color" if state == "normal" else StringName("font_" + state + "_color")
        U.font_color(item, caption, key)
        U.font_color(item, symbol, StringName("icon_" + state + "_color"))
        if state == "normal":
            U.font_color(item, caption, &"font_focus_color")
            U.font_color(item, symbol, &"icon_focus_color")
    item.add_theme_stylebox_override("focus", Box.new(Face.FOCUS))
    if not item.has_meta(&"enamel"):
        U.watch_draw(item)
        item.set_meta(&"enamel", true)
    return item


static func toggle(item: Button, on: bool) -> void:
    U.set_toggle(item, on)
    button(item, false, U.GAP)
    var thumb := item.get_node("Thumb") as Panel
    thumb.add_theme_stylebox_override("panel", U.plate(&"sandbox.windows" if on else &"sandbox.rim", U.R_TRACK))
    U.font_color(item, &"sandbox.windows" if on else &"sandbox.readout")


static func key(item: PanelContainer, selected := false) -> void:
    panel(item, Face.GOLD if selected else Face.KEY, U.XS, U.XXS)
    var caption := item.get_child(0) as Label
    typeface(caption)
    U.type_size(caption, U.BODY)
    U.font_color(caption, &"sandbox.ink" if selected else &"sandbox.readout")


static func stripes(parent: Control) -> void:
    var mark := Control.new()
    mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(mark)
    U.min_width(mark, U.BODY)
    U.watch_draw(mark)
    mark.draw.connect(func():
        var height := minf(mark.size.y, U.px(U.SMALL))
        var y := roundf((mark.size.y - height) * .5)
        for i in 2:
            var x := i * height * .46
            var shape := PackedVector2Array([Vector2(x, y + height), Vector2(x + height * .33, y),
                Vector2(x + height * .61, y), Vector2(x + height * .28, y + height)])
            mark.draw_colored_polygon(shape, U.color(&"sandbox.windows")))
