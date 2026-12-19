extends RefCounted
const U = preload("res://ui/paint.gd")

static func shell(parent: Control) -> VBoxContainer:
    var base := U.panel(parent, &"project_drawer.shell_base", U.R_FRAME)
    base.mouse_filter = Control.MOUSE_FILTER_STOP
    U.anchor(base, Control.PRESET_CENTER, Vector2(1328, 838))
    var wood := U.panel(base, &"project_drawer.shell_wood", U.R_FRAME)
    U.fill(wood)
    wood.offset_bottom = -8
    var paper := U.panel(wood, U.PAPER, U.R_FRAME)
    U.fill(paper, U.XS)
    paper.offset_bottom = -30
    var inset := U.panel(wood, &"project_drawer.pull_inset", U.R_CHIP)
    U.anchor(inset, Control.PRESET_CENTER_BOTTOM, Vector2(129, 21), Vector2(0,-5))
    var brass := U.panel(inset, &"project_drawer.pull_brass", U.R_CHIP)
    U.fill(brass, U.XXS)
    var mouth := U.panel(brass, &"project_drawer.pull_recess", U.R_TRACK)
    U.fill(mouth, U.XS)
    var shine := U.panel(mouth, &"project_drawer.pull_shine", U.R_TRACK)
    U.fill(shine)
    shine.offset_top = 2
    for x in [-53, 53]:
        var screw := U.panel(brass, &"project_drawer.pull_screw", U.R_TRACK)
        U.anchor(screw, Control.PRESET_CENTER, Vector2(6, 6), Vector2(x, 0))
    var margin := U.pad(paper, U.XXL, U.XL)
    U.fill(margin)
    U.pop(base)
    return U.col(margin, U.MD)

static func clipped(text: String, limit := 62) -> String:
    if text.length() <= limit:
        return text
    return text.left(limit / 2 - 2) + "…" + text.right(limit / 2)

static func tooltip(text: String) -> String:
    var result := PackedStringArray()
    for line in text.split("\n"):
        while line.length() > 62 and result.size() < 8:
            result.append(line.left(62))
            line = line.substr(62)
        if result.size() == 8:
            result.append("…")
            break
        result.append(line)
    return "\n".join(result)

static func action(button: Button, selected: bool, icon_name := "", light: Variant = U.FOG) -> void:
    var base: Variant = U.PINE if selected else light
    var ink := U.WHITE if selected else U.DARK
    for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
        var tint: Variant = base
        if state == "hover":
            tint = U.blend(base, &"project_drawer.active_hover_tint" if selected else &"project_drawer.hover_tint", 0.25)
        elif state in ["pressed", "hover_pressed"]:
            tint = U.blend(base, &"project_drawer.pressed_tint", 0.055)
        button.add_theme_stylebox_override(state, U.plate(tint, U.R_CONTROL, U.MD))
    for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
        U.font_color(button, ink, key)
    if icon_name:
        U.glyph_icon(button, icon_name, ink)

static func card_state(button: Button, selected: bool) -> void:
    var base := &"project_drawer.card_selected" if selected else U.WHITE
    for state in ["normal", "hover", "pressed", "hover_pressed"]:
        var tint: Variant = base if state == "normal" else U.blend(base, &"project_drawer.hover_tint", 0.24)
        var line := U.PINE if selected else (&"project_drawer.card_hover_border" if state == "hover" else U.CLEAR)
        button.add_theme_stylebox_override(state, U.plate(tint, U.R_CONTROL, 0, 0, 2, line, U.SELECT))
    var box: TextureRect = button.get_meta("check")
    if selected: U.bind_appearance(box, ^"texture", U.glyph_texture.bind("check", U.WHITE))
    else: box.texture = null
    box.get_parent().add_theme_stylebox_override("panel",
        U.plate(U.PINE if selected else U.WHITE, U.R_SMALL, U.XS, U.XS, 0, U.PINE if selected else &"project_drawer.card_check_border", U.FOCUS))

static func card(target: GridContainer, db, item: Dictionary, selected: bool, action_fn: Callable, preview: Texture2D = null) -> Button:
    var tile := U.button(target, "", action_fn, U.WHITE, U.INK, "", U.TILE_LG, 0, U.R_CARD)
    U.stretch(tile, true)
    tile.tooltip_text = tooltip(item.filename + "\n" + item.place + "   ·   " + String.humanize_size(item.bytes))
    tile.focus_mode = Control.FOCUS_ALL
    tile.add_theme_stylebox_override("focus", U.plate(U.CLEAR, U.R_CONTROL, 0, 0, 0, U.PINE, U.FOCUS))
    var content := U.col(tile, 0)
    U.fill(content, U.GAP)
    var visual := Control.new()
    visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
    content.add_child(visual)
    U.stretch(visual, true)
    var tex: Texture2D = U.Art.icon(item.kind)
    if item.has("id") and db.objects.has(item.id):
        tex = U.Art.item(db, db.objects[item.id])
    if preview:
        tex = preview
    var real_photo: bool = item.kind == "photo" and (item.has("id") or preview != null)
    if real_photo:
        var frame := U.panel(visual, U.WHITE, U.R_TRACK)
        U.anchor(frame, Control.PRESET_CENTER, Vector2(96, 78))
        frame.rotation = -0.045
        frame.pivot_offset = frame.size * 0.5
        var photo := U.texture(frame, tex, 0)
        photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        U.fill(photo, U.SNUG)
        photo.offset_bottom = -12
    else:
        var image := U.texture(visual, tex, 0)
        U.fill(image)
        image.offset_top = -7
        image.offset_bottom = 1
    var extension: String = item.filename.get_extension().to_upper()
    if extension and extension.length() <= 6:
        var pill := U.badge(visual, extension, &"project_drawer.file_extension", U.DARK, U.MICRO)
        pill.add_theme_stylebox_override("panel", U.plate(&"project_drawer.file_extension", U.R_CHIP, U.SNUG, U.XXS))
        U.anchor(pill, Control.PRESET_TOP_LEFT, Vector2.ZERO, Vector2(1, 1))
    var box := U.panel(visual, U.WHITE, U.R_CONTROL)
    U.anchor(box, Control.PRESET_TOP_RIGHT, Vector2(26, 26))
    var checkmark := U.texture(box, null, 0)
    U.fill(checkmark, U.XS)
    tile.set_meta("check", checkmark)
    var name_label := U.trim(U.txt(content, item.filename, U.BODY, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    U.trim(U.txt(content, item.place, U.CAPTION, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    card_state(tile, selected)
    return tile

