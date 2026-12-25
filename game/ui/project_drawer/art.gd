extends RefCounted
const U = preload("res://ui/paint.gd")

static func shell(base: Panel) -> VBoxContainer:
    base.mouse_filter = Control.MOUSE_FILTER_STOP
    var surface := base.get_parent_control()
    var fit := func():
        var size := Vector2(1328, 838) * maxf(1., U.scale_for("control"))
        U.anchor(base, Control.PRESET_CENTER, size.min(surface.size - Vector2.ONE * U.px(U.LG) * 2))
    surface.resized.connect(fit)
    base.tree_exiting.connect(surface.resized.disconnect.bind(fit), CONNECT_ONE_SHOT)
    U.watch_palette(base, fit)
    fit.call()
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
    return U.col(margin, U.XL)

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

static func file_hint(label: Label, full_text := "") -> void:
    label.tooltip_text = tooltip(full_text if full_text else label.text)
    label.mouse_filter = Control.MOUSE_FILTER_PASS

static func card_state(button: Button, filename: String, selected: bool) -> void:
    U.set_choice(button, selected)
    button.accessibility_name = filename + (L10n.text(", selected") if selected else "")
    U.font_color(button.get_node("TileContent/FileName"), U.ACTIVE_INK if selected else U.INK)
    U.font_color(button.get_node("TileContent/FilePlace"), U.ACTIVE_INK if selected else U.SOFT)

static func card(target: GridContainer, db, item: Dictionary, selected: bool, action_fn: Callable, preview: Texture2D = null) -> Button:
    var tile := U.button(target, "", action_fn, U.FACE, U.INK, "", U.TILE_MD, 0, U.R_CONTROL)
    U.stretch(tile, true)
    tile.tooltip_text = tooltip(item.filename + "\n" + item.place + "   ·   " + String.humanize_size(item.bytes))
    var content := U.col(tile, U.XXS)
    content.name = "TileContent"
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
        var fit_photo := func():
            var ratio := minf(1., minf(visual.size.x / 96., visual.size.y / 78.))
            U.anchor(frame, Control.PRESET_CENTER, Vector2(96, 78) * ratio)
        visual.resized.connect(fit_photo)
        fit_photo.call()
        frame.rotation = -0.045
        frame.pivot_offset_ratio = Vector2(.5, .5)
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
    var name_label := U.trim(U.txt(content, item.filename, U.BODY, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    name_label.name = "FileName"
    U.trim(U.txt(content, item.place, U.CAPTION, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)).name = "FilePlace"
    card_state(tile, item.filename, selected)
    return tile

