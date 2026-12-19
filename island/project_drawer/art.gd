extends RefCounted
## A little brass-handled drawer cut from the same warm oak as the desks.
const U = preload("res://ui/paint.gd")

static func icon() -> Texture2D:
    var svg := """<svg width="120" height="108" viewBox="0 0 120 108" xmlns="http://www.w3.org/2000/svg">
    <defs>
      <linearGradient id="oak" x1="0" y1="0" x2="0" y2="1">
        <stop stop-color="#ffc774"/><stop offset="1" stop-color="#e8944b"/>
      </linearGradient>
      <linearGradient id="gold" x1="0" y1="0" x2="0" y2="1">
        <stop stop-color="#ffefab"/><stop offset="1" stop-color="#edab37"/>
      </linearGradient>
    </defs>
    <ellipse cx="61" cy="95" rx="51" ry="8" fill="#6d533b" opacity=".17"/>
    <path d="M7 57L18 27Q19 20 30 20H90Q101 20 102 27L113 57V80H7Z" fill="#b36838"/>
    <path d="M13 57L23 29Q24 25 33 25H87Q96 25 97 29L107 57Z" fill="#814531"/>
    <g transform="rotate(-9 44 34)">
      <rect x="23" y="8" width="54" height="62" rx="5" fill="#ff8668"/>
      <path d="M32 14H57" stroke="#ffceb0" stroke-width="4" stroke-linecap="round"/>
    </g>
    <g transform="rotate(10 73 43)">
      <rect x="42" y="8" width="49" height="61" rx="4" fill="#fff8dd"/>
      <rect x="46" y="13" width="41" height="32" rx="3" fill="#72cfd4"/>
      <circle cx="75" cy="22" r="5" fill="#ffdd67"/>
      <path d="M46 39L57 24L71 37L79 31L87 42V45H46Z" fill="#178876"/>
      <path d="M46 42L56 35L73 45H46Z" fill="#69cb85"/>
    </g>
    <path d="M18 35Q18 29 24 29H45Q49 29 53 35L56 38H96Q102 38 102 44V70H18Z" fill="#0d7567"/>
    <path d="M18 38Q18 32 24 32H45Q49 32 53 38L56 41H96Q102 41 102 47V70H18Z" fill="#3bc1a2"/>
    <path d="M25 36H42" stroke="#a6f0c4" stroke-width="3.5" stroke-linecap="round"/>
    <rect x="6" y="53" width="108" height="43" rx="10" fill="#a65d36"/>
    <rect x="6" y="51" width="108" height="40" rx="10" fill="url(#oak)"/>
    <path d="M16 55H103" stroke="#ffe8ac" stroke-width="3" stroke-linecap="round"/>
    <path d="M15 71L30 68M23 80L34 78M88 66L101 65M92 81L106 79" stroke="#bf743b" stroke-width="2.8" opacity=".55" stroke-linecap="round"/>
    <rect x="38" y="61" width="44" height="23" rx="8" fill="#a3652a"/>
    <rect x="39" y="59" width="42" height="21" rx="7" fill="url(#gold)"/>
    <rect x="45" y="63" width="30" height="10" rx="4" fill="#795430"/>
    <rect x="46" y="68" width="28" height="8" rx="4" fill="#ffdb71"/>
    </svg>"""
    return U.Badges.from_svg("drawer_emblem", svg, 2.0)

static func shell(parent: Control) -> VBoxContainer:
    var base := U.panel(parent, &"project_drawer.shell_base", 34, 18)
    base.mouse_filter = Control.MOUSE_FILTER_STOP
    U.anchor(base, Control.PRESET_CENTER, Vector2(1328, 838))
    var wood := U.panel(base, &"project_drawer.shell_wood", 34)
    U.fill(wood)
    wood.offset_bottom = -8
    var paper := U.panel(wood, U.PAPER, 31)
    U.fill(paper, 5)
    paper.offset_bottom = -30
    var inset := U.panel(wood, &"project_drawer.pull_inset", 10)
    U.anchor(inset, Control.PRESET_CENTER_BOTTOM, Vector2(129, 21), Vector2(0,-5))
    var brass := U.panel(inset, &"project_drawer.pull_brass", 9)
    U.fill(brass, 2)
    var mouth := U.panel(brass, &"project_drawer.pull_recess", 5)
    U.fill(mouth, 5)
    var shine := U.panel(mouth, &"project_drawer.pull_shine", 5)
    U.fill(shine)
    shine.offset_top = 2
    for x in [-53, 53]:
        var screw := U.panel(brass, &"project_drawer.pull_screw", 3)
        U.anchor(screw, Control.PRESET_CENTER, Vector2(6, 6), Vector2(x, 0))
    var margin := U.pad(paper, 26, 19)
    U.fill(margin)
    U.pop(base)
    return U.col(margin, 13)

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
        button.add_theme_stylebox_override(state, U.plate(tint, 15, 13))
    for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
        U.font_color(button, ink, key)
    if icon_name:
        U.glyph_icon(button, icon_name, ink)

static func card_state(button: Button, selected: bool) -> void:
    var base := &"project_drawer.card_selected" if selected else U.WHITE
    for state in ["normal", "hover", "pressed", "hover_pressed"]:
        var tint: Variant = base if state == "normal" else U.blend(base, &"project_drawer.hover_tint", 0.24)
        var line := U.PINE if selected else (&"project_drawer.card_hover_border" if state == "hover" else U.CLEAR)
        button.add_theme_stylebox_override(state, U.plate(tint, 17, 0, 0, 2, line, 3))
    var box: TextureRect = button.get_meta("check")
    if selected: U.bind_appearance(box, ^"texture", U.glyph_texture.bind("check", U.WHITE))
    else: box.texture = null
    box.get_parent().add_theme_stylebox_override("panel",
        U.plate(U.PINE if selected else U.WHITE, 14, 4, 4, 0, U.PINE if selected else &"project_drawer.card_check_border", 2))

static func card(target: GridContainer, db, item: Dictionary, selected: bool, action_fn: Callable, preview: Texture2D = null) -> Button:
    var tile := U.button(target, "", action_fn, U.WHITE, U.INK, "", 153, 0, 17)
    U.stretch(tile, true)
    tile.tooltip_text = tooltip(item.filename + "\n" + item.place + "   ·   " + String.humanize_size(item.bytes))
    tile.focus_mode = Control.FOCUS_ALL
    tile.add_theme_stylebox_override("focus", U.plate(U.CLEAR, 17, 0, 0, 0, U.PINE, 2))
    var content := U.col(tile, 0)
    U.fill(content, 10)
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
        var frame := U.panel(visual, U.WHITE, 5, 4)
        U.anchor(frame, Control.PRESET_CENTER, Vector2(96, 78))
        frame.rotation = -0.045
        frame.pivot_offset = frame.size * 0.5
        var photo := U.texture(frame, tex, 0)
        photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
        U.fill(photo, 6)
        photo.offset_bottom = -12
    else:
        var image := U.texture(visual, tex, 0)
        U.fill(image)
        image.offset_top = -7
        image.offset_bottom = 1
    var extension: String = item.filename.get_extension().to_upper()
    if extension and extension.length() <= 6:
        var pill := U.badge(visual, extension, &"project_drawer.file_extension", U.DARK, 13)
        pill.add_theme_stylebox_override("panel", U.plate(&"project_drawer.file_extension", 9, 7, 2))
        U.anchor(pill, Control.PRESET_TOP_LEFT, Vector2.ZERO, Vector2(1, 1))
    var box := U.panel(visual, U.WHITE, 15)
    U.anchor(box, Control.PRESET_TOP_RIGHT, Vector2(26, 26))
    var checkmark := U.texture(box, null, 0)
    U.fill(checkmark, 4)
    tile.set_meta("check", checkmark)
    var name_label := U.trim(U.txt(content, item.filename, 18, U.DARK, 930, HORIZONTAL_ALIGNMENT_CENTER))
    name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    U.trim(U.txt(content, item.place, 15, U.SOFT, 750, HORIZONTAL_ALIGNMENT_CENTER))
    card_state(tile, selected)
    return tile

