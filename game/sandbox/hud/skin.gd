extends RefCounted
## Desktop typography, spacing and control states for the sandbox. Paint still
## owns input, localization, native widgets and live palette bindings.
const U := preload("res://ui/paint.gd")
const Box := preload("res://sandbox/hud/enamel_box.gd")
const Face := Box.Face
const TITLE := preload("res://sandbox/type/BarlowSemiCondensed-SemiBold.ttf")
const Apps := preload("res://desktop/linux_apps.gd")
const ICONS := {"navigation":"location", "settings":"settings", "controls":"keyboard", "band_cues":"note", "browser":"browser",
    "chrome":"browser", "firefox":"browser", "chromium":"browser", "editor":"edit", "files":"folder"}
static var _title: FontVariation
static var _body: SystemFont


static func compact(size: Vector2) -> bool:
    return size.x < 1280 or size.y < 800


static func font(display := false) -> Font:
    if not _body:
        _title = FontVariation.new()
        _title.base_font = TITLE
        _body = SystemFont.new()
        _body.font_names = PackedStringArray(["Segoe UI", "Inter", "Noto Sans", "Liberation Sans", "DejaVu Sans"])
        _body.fallbacks = [_title]
    # Minimal Linux desktops may lack Chinese glyphs. The bundled face has
    # taller line metrics, so keep it out of Latin labels and controls.
    var chinese := TranslationServer.get_locale().begins_with("zh")
    if chinese and _title.fallbacks.is_empty():
        _title.fallbacks = [L10n.cjk_font(U.metric(U.STRONG))]
    elif not chinese and not _title.fallbacks.is_empty():
        _title.fallbacks = []
    return _title if display else _body


static func typeface(item: Control, display := false) -> void:
    U.bind_appearance(item, ^"theme_override_fonts/font", font.bind(display))


static func tooltip() -> StyleBoxFlat:
    return U.plate(&"sandbox.chrome", U.R_CHIP, U.GAP, U.XS, 0, &"sandbox.frame_rim", U.RULE)


static func theme() -> Theme:
    var t := U.theme().duplicate() as Theme
    t.set_stylebox("panel", "TooltipPanel", tooltip())
    t.set_font("font", "TooltipLabel", font())
    U.bind_appearance(t, ^"TooltipLabel/font_sizes/font_size", U.px.bind(U.CAPTION))
    U.bind_color(t, ^"TooltipLabel/colors/font_color", &"sandbox.chrome_text", "text")
    return t


static func label(item: Label, display := false) -> Label:
    typeface(item, display)
    var clock := item.get_theme_font_size("font_size") == U.px(U.CLOCK)
    U.type_size(item, U.HEADING if clock else U.SMALL if display else U.CAPTION)
    return item


static func panel(item: Control, face: Box.Face, x: Variant = 0, y: Variant = 0) -> void:
    item.add_theme_stylebox_override("panel", Box.new(face, x, y))
    U.watch_draw(item)


static func sheet(parent: Control, x := U.LG, y := U.LG, face := Face.SHEET) -> PanelContainer:
    var root := U.sheet(parent, U.CLEAR, 0, x, y)
    panel(root, face, x, y)
    return root


static func _inset(metric: StringName) -> float:
    return -U.px(metric)


static func _scroll_inset() -> float:
    return minf(0., U.px(U.XS) * .5 - U.px(U.SNUG))


static func scroll(parent: Control, horizontal := false) -> ScrollContainer:
    var page := U.scroll(parent, 0., horizontal)
    var bar: ScrollBar = page.get_h_scroll_bar() if horizontal else page.get_v_scroll_bar()
    # Leave a generous drag target around a four-pixel visible thumb.
    var track := U.plate(U.CLEAR, 0, 0 if horizontal else U.SNUG, U.SNUG if horizontal else 0)
    for state in ["scroll", "scroll_focus"]:
        bar.add_theme_stylebox_override(state, track)
    var roles := {"grabber":&"sandbox.rim", "grabber_highlight":&"sandbox.muted", "grabber_pressed":&"sandbox.windows"}
    for state: String in roles:
        var thumb := U.plate(U.foreground.bind(roles[state]).unbind(1), U.R_TRACK,
            U.SNUG if horizontal else 0, 0 if horizontal else U.SNUG)
        U.bind_appearance(thumb, ^"expand_margin_top" if horizontal else ^"expand_margin_left", _scroll_inset)
        U.bind_appearance(thumb, ^"expand_margin_bottom" if horizontal else ^"expand_margin_right", _scroll_inset)
        bar.add_theme_stylebox_override(state, thumb)
    return page


static func search(item: LineEdit) -> void:
    typeface(item)
    U.type_size(item, U.CAPTION)
    U.min_height(item, U.MINI)
    item.add_theme_stylebox_override("normal", Box.new(Face.WELL, U.GAP))
    item.add_theme_stylebox_override("focus", Box.new(Face.FOCUS))
    U.font_color(item, &"sandbox.readout")
    U.font_color(item, &"sandbox.muted", &"font_placeholder_color")
    U.font_color(item, &"sandbox.ink", &"font_selected_color")
    U.font_color(item, &"sandbox.windows", &"caret_color")
    U.font_color(item, &"sandbox.selected", &"selection_color")
    U.font_color(item, &"sandbox.readout", &"clear_button_color")
    U.watch_draw(item)


static func _picker(item: OptionButton) -> void:
    U.min_width(item, U.WIDE)
    U.separation(item, U.SNUG, &"arrow_margin")
    var popup := item.get_popup()
    if not item.has_meta(&"enamel"): popup.window_input.connect(_picker_edge.bind(popup))
    popup.add_theme_stylebox_override("panel",
        U.plate(U.alpha(&"sandbox.panel", .98), U.R_SMALL, U.XS, U.XS, 0, &"sandbox.line", U.RULE))
    popup.add_theme_stylebox_override("hover", U.plate(&"sandbox.control_hover", U.R_CHIP))
    popup.add_theme_font_override("font", font())
    U.bind_appearance(popup, ^"theme_override_font_sizes/font_size", U.px.bind(U.CAPTION))
    U.bind_appearance(popup, ^"theme_override_constants/v_separation", U.px.bind(U.SNUG))
    U.bind_color(popup, ^"theme_override_colors/font_color", &"sandbox.readout", "text")
    U.bind_color(popup, ^"theme_override_colors/font_hover_color", &"sandbox.windows", "text")
    U.bind_color(popup, ^"theme_override_colors/font_disabled_color", &"sandbox.muted", "text")
    # PopupMenu measures each row from the icon's native pixels, unlike Button.
    U.bind_appearance(popup, ^"theme_override_icons/radio_checked", U._symbol_icon.bind("check", &"sandbox.windows"))


# Move focus like a desktop list. Enter still commits, and Escape still cancels.
static func _picker_edge(event: InputEvent, popup: PopupMenu) -> void:
    if not event is InputEventKey or not event.pressed or event.get_modifiers_mask(): return
    if event.keycode not in [KEY_HOME, KEY_END]: return
    var first: bool = event.keycode == KEY_HOME
    for offset in popup.item_count:
        var index: int = offset if first else popup.item_count - offset - 1
        if popup.is_item_disabled(index) or popup.is_item_separator(index): continue
        popup.set_focused_item(index)
        popup.set_input_as_handled()
        break


static func button(item: Button, gold := false, pad: Variant = U.SM, flat := false) -> Button:
    typeface(item)
    U.type_size(item, U.CAPTION)
    U.min_height(item, U.MINI)
    U.icon_width(item, U.ICON_SM)
    U.separation(item, U.SNUG, &"h_separation")
    if item is OptionButton: _picker(item)
    elif not item.text:
        U.min_width(item, U.MINI)
        pad = 0
    for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
        var face := Face.FLAT if flat else Face.BUTTON
        var caption := &"sandbox.readout"
        var symbol := &"sandbox.windows"
        if state == "disabled":
            if not flat: face = Face.DIM
            caption = &"sandbox.muted"
            symbol = caption
        elif state != "normal":
            face = Face.HOVER if state == "hover" else Face.DOWN
        elif gold:
            face = Face.GOLD
            caption = &"sandbox.ink"
            symbol = caption
        item.add_theme_stylebox_override(state, Box.new(face, pad, 0, flat))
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


static func menu_row(item: Button, kind := "") -> Button:
    button(item, false, U.SM, true)
    item.alignment = HORIZONTAL_ALIGNMENT_LEFT
    U.separation(item, U.SM, &"h_separation")
    U.min_height(item, U.DENSE)
    if kind and Apps.native_icon(kind):
        U.bind_icon(item, Apps.native_icon.bind(kind))
        U.icon_width(item, U.ICON_MD)
        # Native application artwork is already colored.
        for state: StringName in U.BUTTON_STATES:
            U.font_color(item, Color.WHITE, StringName("icon_" + state + "_color"))
    return item


static func symbol(item: Button) -> Button:
    button(item, false, 0, true)
    U.min_width(item, U.SANDBOX_SYMBOL)
    U.min_height(item, U.SANDBOX_SYMBOL)
    return item


static func _switch_track(fill: StringName) -> StyleBoxFlat:
    # The thumb's motion and the hit area stay with the native Paint toggle.
    var track := U.plate(fill, U.R_FRAME)
    U.bind_appearance(track, ^"expand_margin_left", _inset.bind(U.SELECT))
    U.bind_appearance(track, ^"expand_margin_right", _inset.bind(U.SELECT))
    U.bind_appearance(track, ^"expand_margin_top", _inset.bind(U.XS))
    U.bind_appearance(track, ^"expand_margin_bottom", _inset.bind(U.XS))
    return track


static func toggle(item: Button, on: bool) -> void:
    U.set_toggle(item, on)
    U.min_width(item, U.TOOL)
    U.min_height(item, U.MINI)
    item.clip_text = true
    item.tooltip_text = item.accessibility_name
    var base := _switch_track(&"sandbox.selected" if on else &"sandbox.rim")
    var hot := _switch_track(&"sandbox.hover" if on else &"sandbox.rim")
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
        item.add_theme_stylebox_override(state, hot if state in ["hover", "hover_pressed"] else base)
        # The current value remains in the accessible name and tooltip. The
        # visual switch uses both thumb position and color to convey state.
        U.font_color(item, U.CLEAR, "font_color" if state == "normal" else "font_" + state + "_color")
    U.font_color(item, U.CLEAR, &"font_focus_color")
    item.add_theme_stylebox_override("focus", Box.new(Face.FOCUS))
    var thumb := item.get_node("Thumb") as Panel
    var handle := U.plate(&"sandbox.ink" if on else &"sandbox.switch_knob", U.R_FRAME)
    thumb.add_theme_stylebox_override("panel", handle)


static func key(item: PanelContainer, selected := false) -> void:
    panel(item, Face.GOLD if selected else Face.KEY, U.SNUG, U.XS)
    if not selected: U.min_height(item, U.ICON)
    var caption := item.get_child(0) as Label
    typeface(caption)
    U.type_size(caption, U.CAPTION if selected else U.MICRO)
    U.font_color(caption, &"sandbox.ink" if selected else &"sandbox.readout")


static func fallback(kind: String) -> String:
    return ICONS.get(kind.trim_prefix("app_"), Apps.icon_fallback(kind))


static func app_icon(kind: String, ink: StringName) -> Texture2D:
    var icon := Apps.native_icon(kind)
    if icon: return icon
    return U.glyph_texture(fallback(kind), ink)


static func window_button(item: Button) -> Button:
    U.min_width(item, U.SANDBOX_SYMBOL)
    U.min_height(item, U.SANDBOX_SYMBOL)
    U.icon_width(item, U.ICON_SM)
    item.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
    var close: bool = item.get_meta(&"button_symbol", "") == "close"
    var hover := U.plate(&"sandbox.close_hover" if close else &"sandbox.bar_hover", U.R_TRACK)
    item.add_theme_stylebox_override("hover", hover)
    var down := U.plate(&"sandbox.bar_active", U.R_TRACK)
    item.add_theme_stylebox_override("pressed", down)
    item.add_theme_stylebox_override("hover_pressed", down)
    item.add_theme_stylebox_override("focus", Box.new(Face.FOCUS))
    for state in U.BUTTON_STATES:
        var color := &"sandbox.chrome_text" if state in [&"normal", &"hover"] else &"sandbox.selected"
        U.font_color(item, color, StringName("icon_" + state + "_color"))
    return item
