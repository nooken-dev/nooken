extends RefCounted
## The review sheet lives only in the staged QA project. Keep its neutral
## paper and lighting fixed when evaluating different player themes.
const U := preload("res://ui/paint.gd")
const Ink := preload("res://ui/ink.gd")
const PAPER := Color("fff9ee")
const LINEN := Color("f9f0e0")
const WELL := Color("f4ecdc")
const EDGE := Color("e5dac7")
const TEXT := Color("352f26")
const MUTED := Color("746858")
const PINE := Color("2d5146")
const LEAF := Color("3b6256")
const TINT := Color("e9ecdd")
const RUST := Color("ad4929")
const WHITE := Color("fffef8")
const CLEAR := Color.TRANSPARENT
const GROW := Control.SIZE_EXPAND_FILL

var serif := SystemFont.new()
var mono := SystemFont.new()
var compact := false


func _init() -> void:
    serif.font_names = ["Georgia", "Iowan Old Style", "Liberation Serif", "DejaVu Serif", "Times New Roman"]
    mono.font_names = ["Cascadia Mono", "Menlo", "Liberation Mono", "DejaVu Sans Mono", "Consolas"]
    serif.fallbacks = [U.font(U.REGULAR)]
    mono.fallbacks = [U.font(U.REGULAR)]


func label(parent: Node, words: String, size: StringName = U.CAPTION, color := TEXT, face: Font = null) -> Label:
    var node := Label.new()
    node.text = words
    node.add_theme_font_override("font", face if face else U.font(U.STRONG))
    node.add_theme_font_size_override("font_size", U.px(size))
    node.add_theme_color_override("font_color", color)
    node.mouse_filter = Control.MOUSE_FILTER_IGNORE
    node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    parent.add_child(node)
    return node


func note(parent: Node, words: String) -> Label:
    var node := label(parent, words, U.CAPTION, MUTED, U.font(U.REGULAR))
    node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    node.size_flags_horizontal = GROW
    return node


func rule(parent: Node) -> void:
    var line := ColorRect.new()
    line.color = EDGE
    line.custom_minimum_size.y = U.px(U.RULE)
    line.mouse_filter = Control.MOUSE_FILTER_IGNORE
    parent.add_child(line)


func heading(parent: Node, words: String, marker := "") -> HBoxContainer:
    var bar := U.row(parent, U.SM)
    var caption := label(bar, words, U.SMALL, PINE, U.font(U.HEAVY))
    caption.size_flags_horizontal = GROW
    if marker: label(bar, marker, U.MICRO, MUTED, mono)
    return bar


func box(fill: Color, radius: StringName = U.R_CHIP, rim := CLEAR, inset: StringName = &"") -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = fill
    style.set_corner_radius_all(U.px(radius))
    style.corner_detail = 8
    style.border_color = rim
    if rim.a: style.set_border_width_all(U.px(U.RULE))
    style.set_content_margin_all(0)
    if inset:
        style.content_margin_left = U.px(inset)
        style.content_margin_right = U.px(inset)
    return style


func panel(parent: Node, large := false) -> PanelContainer:
    var panel := PanelContainer.new()
    var style := box(PAPER, U.R_CONTROL if large else U.R_SMALL, Color(EDGE, .63))
    style.shadow_size = U.px(U.SM)
    style.shadow_color = Color(TEXT, .05)
    style.shadow_offset = Vector2(0., U.px(U.XXS))
    panel.add_theme_stylebox_override("panel", style)
    parent.add_child(panel)
    return panel


func button(parent: Node, title: String, action: Callable, icon := "", hint := "", variant := "plain") -> Button:
    var node := U.button(parent, title, action, U.CLEAR, U.INK, "", U.DENSE if compact else U.COMPACT,
        U.SM, U.R_CHIP, U.CAPTION, false)
    node.accessibility_name = hint if hint else title
    if hint: node.tooltip_text = hint
    node.set_meta(&"symbol", icon)
    node.set_meta(&"recipe", variant)
    node.add_theme_font_override("font", U.font(U.STRONG))
    node.add_theme_constant_override("h_separation", U.px(U.XS))
    node.custom_minimum_size.x = node.custom_minimum_size.y if not title else .0
    node.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if not title else HORIZONTAL_ALIGNMENT_LEFT
    node.expand_icon = true
    node.add_theme_constant_override("icon_max_width", U.px(U.ICON_SM))
    paint(node)
    return node


func paint(node: Button, selected := false) -> void:
    var variant: String = node.get_meta(&"recipe", "plain")
    var active := selected or variant in ["primary", "round"]
    var back := PINE if active else {"tint": TINT, "soft": WELL, "outline": PAPER}.get(variant, CLEAR) as Color
    var foreground := WHITE if active else TEXT if variant == "plain" else PINE
    var icon: String = node.get_meta(&"symbol", "")
    if icon: node.icon = Ink.line(icon, foreground, icon in ["play", "pause", "previous", "next"])
    var radius := U.R_FRAME if variant == "round" else U.R_CHIP
    var padding := U.SM if node.text else &""
    var rim := EDGE if variant == "outline" and not active else CLEAR
    node.add_theme_stylebox_override("normal", box(back, radius, rim, padding))
    node.add_theme_stylebox_override("hover", box(LEAF if active else TINT, radius, rim, padding))
    var down := box(LEAF if active else Color(EDGE, .81), radius, rim, padding)
    node.add_theme_stylebox_override("pressed", down)
    node.add_theme_stylebox_override("hover_pressed", down)
    node.add_theme_stylebox_override("disabled", box(WELL, radius, CLEAR, padding))
    var focus := box(CLEAR, radius, RUST)
    focus.set_border_width_all(U.px(U.FOCUS))
    node.add_theme_stylebox_override("focus", focus)
    node.add_theme_color_override("font_disabled_color", MUTED)
    for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
        node.add_theme_color_override(key, foreground)


func picker(parent: Node, caption: String, labels: Array, current: int, action: Callable, quiet := false) -> OptionButton:
    var menu := U.dropdown(parent, caption)
    menu.custom_minimum_size = Vector2(U.px(U.SHORT), U.px(U.DENSE if compact else U.COMPACT))
    menu.size_flags_horizontal = GROW
    menu.add_theme_font_size_override("font_size", U.px(U.CAPTION))
    menu.add_theme_constant_override("arrow_margin", U.px(U.SM))
    menu.set_meta(&"recipe", "plain" if quiet else "outline")
    for title in labels: menu.add_item(title)
    if not labels.is_empty(): menu.select(clampi(current, 0, labels.size() - 1))
    menu.item_selected.connect(action)
    menu.tooltip_text = caption
    # OptionButton supplies its label after adding the choices.
    paint(menu)
    return menu


func range_control(parent: Node, title: String, low: float, high: float, step: float, value: float,
        action: Callable, track := false) -> HSlider:
    var slider := HSlider.new()
    slider.accessibility_name = title
    slider.min_value = low
    slider.max_value = high
    slider.step = step
    slider.value = value
    slider.scrollable = false
    slider.custom_minimum_size = Vector2(U.px(U.ICON_LG), U.px(U.ICON))
    slider.size_flags_horizontal = GROW
    slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    var pigment := RUST if track else PINE
    for name in ["slider", "grabber_area", "grabber_area_highlight"]:
        var rail := box(pigment if track and name != "slider" else EDGE, U.R_TRACK)
        rail.content_margin_bottom = U.px(U.XS)
        slider.add_theme_stylebox_override(name, rail)
    for key in ["grabber", "grabber_highlight"]:
        var image := Image.new()
        var glyph := '<svg width="16" height="16" xmlns="http://www.w3.org/2000/svg"><circle cx="8" cy="8" r="7" fill="#%s" stroke="#%s"/><circle cx="8" cy="8" r="5.75" fill="#%s"/></svg>'
        image.load_svg_from_string(glyph % [PAPER.to_html(false), EDGE.to_html(false),
            (pigment if key == "grabber" else pigment.lightened(.2)).to_html(false)])
        slider.add_theme_icon_override(key, ImageTexture.create_from_image(image))
    slider.value_changed.connect(action)
    parent.add_child(slider)
    return slider
