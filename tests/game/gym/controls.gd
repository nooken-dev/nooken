extends RefCounted
## Controls for the selected actor or object. Keep the cast picker in place
## while the current chapter scrolls independently on smaller screens.
const Sheet := preload("sheet.gd")
const U := Sheet.U
const Studio := preload("studio.gd")
const PAGE := 9
const MATERIALS := {"lit": "Paint", "clay": "Clay", "wire": "Edges",
    "normals": "Normals", "uv": "UV grid", "silhouette": "Silhouette"}
const PARTS := {"Head": "head", "Face": "face", "Eyes": "eyes", "Mouth": "mouth",
    "Left palm": "hand_l", "Right palm": "hand_r", "Feet": "feet", "Body": "body"}
const CAST_STYLES := preload("res://world/people/palettes.gd").SWATCHES

var desk
var studio: Studio
var sheet: Sheet
var host: PanelContainer
var body: VBoxContainer
var _scroller: ScrollContainer
var _chapter := ""
var _library: VBoxContainer
var _group := "All groups"
var _search := ""
var _page := 0
var _cycle: Button
var _frame_no: Label
var _summary: Label
var _part_menu: OptionButton
var _parts: Array[String] = []
var _stats := {}
var _fields := {}
var _cards := {}
var _light_buttons := {}
var _comparison := {}


func setup(workbench, sidebar: PanelContainer) -> void:
    desk = workbench
    studio = desk.studio
    sheet = desk.sheet
    host = sidebar


func build() -> void:
    if desk.subject.is_empty(): return
    var last := 0
    if _chapter == desk.tab and is_instance_valid(_scroller): last = _scroller.scroll_vertical
    _chapter = desk.tab
    desk.slides.clear_page()
    desk._clear(host)
    _fields.clear()
    _stats.clear()
    _cards.clear()
    _cycle = null
    _frame_no = null
    _summary = null
    _part_menu = null
    _light_buttons.clear()
    _comparison.clear()
    var margin := U.MD if sheet.compact else U.XL
    var stack := U.col(host, 0)
    var top := U.col(U.pad(stack, margin, margin), U.SM if sheet.compact else U.MD)
    var heading := U.row(top, U.SM)
    var names := {"Light": "Lighting", "Compare": "Compare", "Inspect": "Inspector",
        "Keys": "Animation", "Library": "Collection"}
    var title := sheet.label(heading, names.get(desk.tab, "Controls"), U.HEADING if sheet.compact else U.TITLE,
        Sheet.TEXT, sheet.serif)
    title.size_flags_horizontal = Sheet.GROW
    sheet.button(heading, "Reset", desk.reset, "undo", "Reset the selection  ·  R")
    var picker := U.row(top, U.SM)
    if studio.prop:
        var entries: Array = desk.props.map(func(p): return p.label + "   ·   " + p.group)
        sheet.picker(picker, "Object", entries, desk.object_id, _object_at)
        sheet.button(picker, "", _next_object.bind(-1), "back", "Previous object", "outline")
        sheet.button(picker, "", _next_object.bind(1), "forward", "Next object", "outline")
    else:
        var cast: Array = desk.cast.map(func(p): return p.label)
        sheet.picker(picker, "Character", cast, desk.person, desk.select_actor)
        sheet.button(picker, "Blink", _blink, "eye", "Play one blink study", "tint")
    var chapters := ["Library", "Inspect", "Compare"] if studio.prop else ["Poses", "Rig", "Inspect", "Compare"]
    if desk.view == "Animation": chapters[0] = "Keys"
    var tabs := U.row(top, U.XXS)
    for name: String in chapters:
        _choice(tabs, name, desk.show_tab.bind(name), name == desk.tab)
    sheet.rule(stack)
    _scroller = ScrollContainer.new()
    _scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    _scroller.size_flags_vertical = Sheet.GROW
    _scroller.follow_focus = true
    stack.add_child(_scroller)
    var pad := U.pad(_scroller, margin, margin)
    pad.size_flags_horizontal = Sheet.GROW
    body = U.col(pad, U.GAP if sheet.compact else U.MD)
    match desk.tab:
        "Light": _light()
        "Inspect": _inspect()
        "Compare": _compare()
        "Library": _objects()
        "Keys": _keys()
        "Rig": _rig()
        _: _poses()
    if last > 0: _scroller.set_deferred("scroll_vertical", last)
    sheet.rule(stack)
    var foot := U.row(U.pad(stack, margin, U.XS), U.XS)
    var actions := sheet.label(foot, "Drag to orbit   ·   Scroll to zoom", U.MICRO, Sheet.MUTED)
    actions.size_flags_horizontal = Sheet.GROW
    actions.tooltip_text = "Right drag to pan. Double-click to frame. Shift + arrows jump between markers."
    sheet.button(foot, "", desk.save, "camera", "Save stage as PNG  ·  Ctrl+S")
    reflect()


func _choice(parent: Node, text: String, action: Callable, on: bool) -> Button:
    var button := sheet.button(parent, text, action, "", "", "soft")
    button.size_flags_horizontal = Sheet.GROW
    sheet.paint(button, on)
    return button


func _blink() -> void:
    desk.loop = false
    desk.choose("blink", 0, true)


func _cycle_all() -> void:
    if desk.cycle:
        desk.stop()
    else:
        desk.choose(desk.clip.id, 0, true)
        desk.cycle = true
    reflect()


func _poses() -> void:
    var group: String = desk.clip.group
    sheet.heading(body, "Expressions" if desk.view == "Face" else "Body poses", desk.clip.label)
    var bar := U.row(body, U.XS)
    _cycle = sheet.button(bar, "Cycle poses", _cycle_all, "play", "", "primary")
    _cycle.size_flags_horizontal = Sheet.GROW
    sheet.label(bar, "%02d / %02d" % [desk.takes.find(desk.clip) + 1, desk.takes.size()], U.MICRO, Sheet.MUTED, sheet.mono)
    sheet.button(bar, "", desk.sequence.bind(-1), "back", "Previous pose", "outline")
    sheet.button(bar, "", desk.sequence.bind(1), "forward", "Next pose", "outline")
    var groups := {}
    var in_group := []
    for take: Dictionary in desk.takes:
        if not groups.has(take.group): groups[take.group] = take.id
        if group == take.group: in_group.append(take)
    var row := U.row(body, U.XS)
    sheet.picker(row, "Pose collection", groups.keys(), groups.keys().find(group),
        func(index): desk.choose(groups.values()[index]))
    sheet.button(row, "Compare", desk.show_tab.bind("Compare"), "", "", "outline")
    sheet.button(row, "Rest" if sheet.compact else "Neutral", desk.choose.bind("idle"), "", "Neutral pose", "outline")
    var grid := U.grid(body, 3, U.SNUG)
    for i in in_group.size():
        var t: Dictionary = in_group[i]
        var icon := _card(grid, t.label, "%s%d" % [group.left(1), i + 1],
            t.id == desk.clip.id, desk.choose.bind(t.id))
        desk.slides.request(icon, desk.subject, false, desk.style,
            "head" if desk.view == "Face" else "body", t.id, t.poster)
    _quick_tools()
    sheet.rule(body)
    _focus()
    _wardrobe()


func _quick_tools() -> void:
    var tools := U.row(body, U.XS)
    _choice(tools, "Draw-over", _pen, desk.canvas.draw_over).icon = Sheet.Ink.line("edit",
        Sheet.WHITE if desk.canvas.draw_over else Sheet.PINE)
    _choice(tools, "Pin pose", _pin, false).icon = Sheet.Ink.line("pin", Sheet.PINE)
    if desk.canvas.draw_over:
        sheet.button(tools, "", _undo, "undo", "Undo stroke  ·  Ctrl+Z")


func _card(grid: GridContainer, text: String, tag: String, selected: bool, action: Callable) -> TextureRect:
    var button := sheet.button(grid, "", action, "", text, "outline")
    button.clip_contents = true
    button.size_flags_horizontal = Sheet.GROW
    var available := host.custom_minimum_size.x - 2 * U.px(U.MD if sheet.compact else U.XL)
    var width := floorf(available / grid.columns) - U.px(U.SM)
    var caption := U.px(U.DENSE) if grid.columns == 3 else U.px(U.LEAD)
    button.custom_minimum_size = Vector2(.0, width * .88 + caption)
    for state in ["normal", "hover", "pressed"]:
        var outline := Sheet.PINE if selected else Sheet.EDGE if state == "normal" else Sheet.LEAF
        var plate := sheet.box(Sheet.LINEN if state == "normal" else Sheet.WELL, U.R_CHIP, outline)
        plate.set_border_width_all(U.px(U.FOCUS) if selected or state == "pressed" else U.px(U.RULE))
        button.add_theme_stylebox_override(state, plate)
    var texture := TextureRect.new()
    texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    button.add_child(texture)
    texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    texture.offset_top = U.px(U.XXS)
    texture.offset_bottom = -caption
    var code := sheet.label(button, tag, U.MICRO, Sheet.RUST, sheet.mono)
    code.position = Vector2.ONE * U.px(U.SNUG)
    var label := sheet.label(button, text, U.MICRO, Sheet.WHITE if selected else Sheet.TEXT)
    label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.clip_text = true
    label.max_lines_visible = 2
    label.add_theme_constant_override("line_spacing", 0)
    label.offset_top = -caption
    var band := sheet.box(Sheet.PINE if selected else Sheet.CLEAR)
    band.corner_radius_top_left = 0
    band.corner_radius_top_right = 0
    label.add_theme_stylebox_override("normal", band)
    return texture


func _focus() -> void:
    sheet.heading(body, "Camera focus")
    var pick := U.grid(body, 4, U.XS)
    for key: String in PARTS:
        _choice(pick, key, _frame.bind(PARTS[key]), studio.framing == PARTS[key])


func _frame(part: String) -> void:
    desk.focus(part)
    desk.sync()


func _wardrobe() -> void:
    if not studio.motion.actor._courier and desk.subject.id != "hermes":
        sheet.rule(body)
        _styles(CAST_STYLES.size())
        return
    if not studio.motion.actor._courier: return
    sheet.rule(body)
    sheet.heading(body, "Hair & headwear")
    var row := U.row(body, U.XS)
    for key in ["Cap", "Hair", "Hide both"]:
        _choice(row, key, _hair.bind(key), desk.options.get("hair", "Cap") == key)


func _hair(key: String) -> void:
    desk.options.hair = key
    desk.seek(desk.tick)
    desk.sync()


func _keys() -> void:
    var time: float = desk.clip.frames / desk.RATE
    var name := sheet.label(body, desk.clip.label, U.TITLE, Sheet.TEXT, sheet.serif)
    name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    sheet.label(body, "%.2f s   ·   %d frames   ·   60 fps" % [time, desk.clip.frames], U.MICRO, Sheet.PINE, sheet.mono)
    var line := U.row(body, U.XS)
    for id in ["idle", "walk", "run"]:
        _choice(line, desk.find_take(id).label, desk.choose.bind(id, 0, true), desk.clip.id == id)
    _toggle("Follow pose", studio.focus_pose, _follow)
    sheet.rule(body)
    sheet.heading(body, "Pose references")
    var grid := U.grid(body, 4, U.SNUG)
    for frame: int in desk.clip.markers:
        var icon := _card(grid, "F%03d" % frame, "", false, desk.seek.bind(frame))
        _cards[frame] = icon.get_parent()
        desk.slides.request(icon, desk.subject, false, desk.style, "body", desk.clip.id, frame, Vector2(53., 5.))
    _frame_no = sheet.label(body, "", U.CAPTION, Sheet.PINE)
    var seek := U.row(body, U.XS)
    _choice(seek, "←  Previous key", desk.transport.marker.bind(-1), false)
    _choice(seek, "Next key  →", desk.transport.marker.bind(1), false)
    _overlays()
    _quick_tools()


func _follow() -> void:
    studio.follow(not studio.focus_pose)
    desk.canvas.queue_redraw()



func _objects() -> void:
    var groups := ["All groups"]
    for item: Dictionary in desk.props:
        if item.group not in groups: groups.append(item.group)
    var row := U.row(body, U.XS)
    var query := U.input(row, "Find an object", _search, U.COMPACT)
    query.clear_button_enabled = true
    query.size_flags_horizontal = Sheet.GROW
    query.accessibility_name = "Find an object by name, group or file"
    query.custom_minimum_size.x = U.px(U.SHORT)
    query.add_theme_stylebox_override("normal", sheet.box(Sheet.LINEN, U.R_CHIP, Sheet.EDGE, U.SM))
    query.add_theme_font_size_override("font_size", U.px(U.CAPTION))
    query.add_theme_color_override("font_color", Sheet.TEXT)
    query.add_theme_color_override("font_placeholder_color", Sheet.MUTED)
    query.text_changed.connect(_query)
    sheet.picker(row, "Collection", groups, groups.find(_group), func(i):
        _group = groups[i]
        _page = 0
        _results())
    _library = U.col(body, U.SM)
    var entries := _matches()
    if desk.subject in entries: _page = floori(float(entries.find(desk.subject)) / PAGE)
    _results()
    sheet.rule(body)
    _styles(desk.subject.styles)
    sheet.heading(body, "Source")
    var where := sheet.note(body, desk.subject.id)
    where.tooltip_text = where.text
    U.interface_text(where)
    var row2 := U.row(body, U.SM)
    _choice(row2, "Inspect mesh", desk.show_tab.bind("Inspect"), false)
    _choice(row2, "Pin view", _pin, false)


func _object_at(index: int) -> void:
    if desk.props[index] not in _matches():
        _group = "All groups"
        _search = ""
    desk.select_object(desk.props[index])


func _next_object(direction: int) -> void:
    _object_at(posmod(desk.object_id + direction, desk.props.size()))


func _matches() -> Array:
    var entries := []
    var query := _search.strip_edges()
    for p: Dictionary in desk.props:
        if _group != "All groups" and p.group != _group: continue
        if query and (p.label + " " + p.group + " " + p.id).findn(query) < 0: continue
        entries.append(p)
    return entries


func _query(value: String) -> void:
    _search = value
    _page = 0
    _results()


func _page_by(direction: int) -> void:
    _page += direction
    _results()


func _results() -> void:
    desk.slides.clear_page()
    desk._clear(_library)
    var matches := _matches()
    var pages := maxi(1, ceili(float(matches.size()) / PAGE))
    _page = clampi(_page, 0, pages - 1)
    var bar := sheet.heading(_library, "%d objects" % matches.size(), "%d / %d" % [_page + 1, pages])
    var previous := sheet.button(bar, "", _page_by.bind(-1), "back", "Previous page", "outline")
    var next := sheet.button(bar, "", _page_by.bind(1), "forward", "Next page", "outline")
    previous.disabled = _page == 0
    next.disabled = _page == pages - 1
    if matches.is_empty():
        sheet.note(_library, "No objects match. Try a different name or collection.")
        return
    var grid := U.grid(_library, 3, U.SNUG)
    for item: Dictionary in matches.slice(_page * PAGE, (_page + 1) * PAGE):
        var active: bool = item.id == desk.subject.id
        var target := _card(grid, item.label, "", active, desk.select_object.bind(item))
        target.get_parent().tooltip_text = item.group + "  ·  " + item.label
        desk.slides.request(target, item, true, desk.style if active else 0, "body", "turn", 0, item.angle)


func _styles(count: int) -> void:
    if count < 2: return
    sheet.heading(body, "Finishes" if studio.prop else "Outfits", "%02d / %02d" % [desk.style + 1, count])
    if count > 12:
        var labels := []
        for i in count: labels.append("Variation %02d" % (i + 1))
        sheet.picker(body, "Finish", labels, desk.style, desk.set_style)
        return
    var grid := U.grid(body, mini(4, count), U.SNUG)
    for i in count:
        var icon := _card(grid, "%02d" % (i + 1), "", desk.style == i, desk.set_style.bind(i))
        desk.slides.request(icon, desk.subject, studio.prop, i, "body", desk.clip.id, desk.clip.poster,
            desk.subject.angle if studio.prop else Vector2(-20., 6.))


func _toggle(title: String, enabled: bool, change: Callable) -> void:
    var row := U.row(body, U.SM)
    var label := sheet.label(row, title)
    label.size_flags_horizontal = Sheet.GROW
    var button := U.toggle(row, title, enabled, change)
    button.accessibility_name = title
    button.set_meta(&"enabled", enabled)
    button.pressed.connect(func():
        var state := not bool(button.get_meta(&"enabled"))
        button.set_meta(&"enabled", state)
        U.set_toggle(button, state))


func _overlays() -> void:
    sheet.rule(body)
    sheet.heading(body, "Pose guides")
    _toggle("Skeleton", desk.canvas.show_rig, _bones)
    _toggle("Line of action", desk.canvas.gesture, _gesture)


func _bones() -> void:
    desk.canvas.show_rig = not desk.canvas.show_rig
    desk.canvas.queue_redraw()


func _gesture() -> void:
    desk.canvas.gesture = not desk.canvas.gesture
    desk.canvas.queue_redraw()


func _rig() -> void:
    _focus()
    if studio.motion.actor._courier:
        var options: Dictionary = desk.options
        sheet.rule(body)
        _section("Eyes & brows", "closed")
        var look: Dictionary = options if options.has("closed") else _read_eyes()
        _axis("Left lid", "closed", look.closed.x, 0)
        _axis("Right lid", "closed", look.closed.y, 1)
        _axis("Smile arc", "arch", look.arch)
        _axis("Left brow", "brows", look.brows.x, 0)
        _axis("Right brow", "brows", look.brows.y, 1)
        _axis("Look across", "gaze", look.gaze.x, 0, -.6, .6)
        _axis("Look up", "gaze", look.gaze.y, 1, -.6, .6)
        sheet.rule(body)
        _section("Mouth & jaw", "jaw")
        var lips: Dictionary = options if options.has("jaw") else _read_lips()
        for key in ["laugh", "ooh", "worry", "focus", "jaw"]: _axis(key.capitalize(), key, lips[key])
        sheet.rule(body)
        _section("Palms", "grip")
        var grip: Vector2 = options.get("grip", _read_grip())
        _axis("Left grip", "grip", grip.x, 0)
        _axis("Right grip", "grip", grip.y, 1)
        _wardrobe()
    else:
        sheet.rule(body)
        sheet.heading(body, "Expression studies")
        var line := U.grid(body, 2, U.XS)
        for take: Dictionary in desk.takes:
            if take.group == "Expressions":
                _choice(line, take.label, desk.choose.bind(take.id, 0, true), desk.clip.id == take.id)
        _wardrobe()
    _overlays()


func _section(title: String, key: String) -> void:
    var bar := sheet.heading(body, title)
    sheet.button(bar, "Follow clip", _release.bind(key), "reload", "Restore " + title, "tint")


func _release(section: String) -> void:
    var keys := ["grip"]
    if section == "closed": keys = ["closed", "brows", "gaze", "arch"]
    if section == "jaw": keys = ["jaw", "laugh", "ooh", "worry", "focus"]
    for key in keys: desk.options.erase(key)
    desk.seek(desk.tick)
    desk.sync()


func _axis(title: String, key: String, value: float, axis := -1, low := .0, high := 1.) -> void:
    var row := U.row(body, U.SM)
    var label := sheet.label(row, title)
    label.custom_minimum_size.x = U.px(U.TOGGLE)
    var slider := sheet.range_control(row, title, low, high, .01, value, _edit.bind(key, axis))
    var number := sheet.label(row, "%d" % roundi(value * 100.), U.MICRO, Sheet.MUTED, sheet.mono)
    number.custom_minimum_size.x = U.px(U.ICON_XL)
    number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    _fields[key + str(axis)] = [slider, number, key, axis]


func _weight(i: int) -> float:
    return studio.motion.actor._courier.face.get_blend_shape_value(i)


func _read_eyes() -> Dictionary:
    const C := Studio.Motion.Actor.Courier
    var skin := studio.motion.actor._courier
    var pose := skin._lids
    return {"closed": Vector2(pose.x, pose.y), "arch": pose.z,
        "gaze": Vector2(_weight(C.RIGHT) - _weight(C.LEFT), _weight(C.UP) - _weight(C.DOWN)),
        "brows": Vector2(_weight(C.LIFT_L), _weight(C.LIFT_R))}


func _read_lips() -> Dictionary:
    const C := Studio.Motion.Actor.Courier
    return {"jaw": _weight(C.JAW), "laugh": _weight(C.LAUGH), "ooh": _weight(C.OOH),
        "worry": _weight(C.WORRY), "focus": _weight(C.FOCUS)}


func _read_grip() -> Vector2:
    var suit := studio.motion.actor._courier.suit
    return Vector2(suit.get_blend_shape_value(0), suit.get_blend_shape_value(1))


func _edit(value: float, key: String, axis: int) -> void:
    var options: Dictionary = desk.options
    if not options.has(key):
        if key in ["gaze", "brows", "closed", "arch"]: options.merge(_read_eyes())
        elif key == "grip": options.grip = _read_grip()
        else: options.merge(_read_lips())
    if axis == -1: options[key] = value
    else: options[key][axis] = value
    desk.seek(desk.tick)



func _inspect() -> void:
    sheet.heading(body, "Surface")
    var grid := U.grid(body, 3, U.XS)
    for key: String in MATERIALS:
        _choice(grid, MATERIALS[key], desk.show_surface.bind(key, studio.solo), studio.mode == key)
    if studio.mode == "uv":
        sheet.note(body, "Orange marks U and teal marks V. Gray surfaces have no mapped area. Some materials use UV channels as data.")
    sheet.rule(body)
    sheet.heading(body, "Visible geometry")
    _part_menu = sheet.picker(body, "Isolate part", [], 0, _isolate)
    _parts = []
    for key in ["meshes", "surfaces", "vertices", "triangles", "uv"]:
        var row := U.row(body, U.SM)
        var words: String = "Surfaces with UV area" if key == "uv" else key.capitalize()
        sheet.label(row, words).size_flags_horizontal = Sheet.GROW
        _stats[key] = sheet.label(row, "", U.CAPTION, Sheet.PINE, sheet.mono)
    _summary = sheet.note(body, "")
    sheet.note(body, "Counts use the source mesh for each visible instance. Bounds follow part transforms and exclude skin deformation.")
    if not studio.prop:
        _overlays()
        _wardrobe()


func _isolate(i: int) -> void:
    desk.studio.pan = Vector2.ZERO
    studio.magnification = 1.
    desk.show_surface(studio.mode, "" if i == 0 else _parts[i - 1])


func _light() -> void:
    sheet.heading(body, "Studio light")
    var grid := U.grid(body, 2, U.XS)
    for name: String in Studio.LIGHTS:
        _light_buttons[name] = _choice(grid, name, _preset.bind(name), studio.lighting == name)
    for entry in [["Angle", -180., 180., 1., studio.light_angle], ["Exposure", .45, 1.8, .01, studio.lighting_gain]]:
        var row := U.row(body, U.SM)
        sheet.label(row, entry[0]).custom_minimum_size.x = U.px(U.SHORT)
        var number := sheet.label(row, "", U.MICRO, Sheet.MUTED, sheet.mono)
        number.custom_minimum_size.x = U.px(U.ACTION)
        sheet.range_control(row, entry[0], entry[1], entry[2], entry[3], entry[4], _light_value.bind(entry[0], number))
        row.move_child(number, -1)
        _light_value(entry[4], entry[0], number)
    sheet.rule(body)
    sheet.heading(body, "Surface")
    var choices := U.grid(body, 3, U.XS)
    for key: String in ["lit", "clay", "silhouette"]:
        _choice(choices, MATERIALS[key], desk.show_surface.bind(key, studio.solo), studio.mode == key)
    sheet.note(body, "The lamp stays fixed as you orbit. Inspect the same pose from several directions to check highlights and silhouette.")


func _preset(name: String) -> void:
    studio.lighting = name
    studio.light()
    for key: String in _light_buttons: sheet.paint(_light_buttons[key], name == key)


func _light_value(value: float, key: String, number: Label) -> void:
    if key == "Angle":
        studio.light_angle = value
        number.text = "%d°" % roundi(value)
    else:
        studio.lighting_gain = value
        number.text = "%.2f" % value
    studio.light()


func _compare() -> void:
    sheet.heading(body, "Reference")
    var line := U.row(body, U.XS)
    _choice(line, "Pin current", _pin, false)
    _choice(line, "Open image", _import_image, false)
    var canvas = desk.canvas
    if canvas.reference:
        sheet.note(body, canvas.reference_name)
        var tabs := U.row(body, U.XS)
        for name in ["Single", "Pair", "Wipe"]:
            _comparison[name] = _choice(tabs, name, _mode.bind(name), canvas.comparison == name)
    else:
        sheet.note(body, "Pin a still or open a local image, then change the subject, pose or lighting.")
    sheet.rule(body)
    sheet.heading(body, "Draw-over")
    var bar := U.row(body, U.XS)
    _choice(bar, "Pencil", _pen, canvas.draw_over)
    sheet.button(bar, "Undo", _undo, "undo")
    sheet.button(bar, "Clear", _erase, "trash")
    if not studio.prop: _overlays()
    sheet.rule(body)
    sheet.button(body, "Save view", desk.save, "camera", "Save stage as PNG  ·  Ctrl+S", "primary")
    sheet.note(body, "Space plays the clip. Use the arrow keys to step, or hold Shift to jump between markers. Right drag pans. Double-click to frame the subject.")
    var out := sheet.note(body, desk.output)
    U.interface_text(out)


func _pen() -> void:
    desk.canvas.ink(not desk.canvas.draw_over)
    desk.sync()


func _undo() -> void:
    desk.canvas.marks.pop_back()
    desk.canvas.queue_redraw()


func _erase() -> void:
    desk.canvas.marks.clear()
    desk.canvas.queue_redraw()


func _mode(view: String) -> void:
    desk.canvas.compare(view)
    for name in _comparison: sheet.paint(_comparison[name], name == view)


func _pin() -> void:
    desk.stop()
    var words := "%s   ·   %s   F%03d" % [desk.subject.label, desk.clip.label, desk.tick]
    await RenderingServer.frame_post_draw
    if desk.canvas.pin(words): desk.show_tab("Compare")
    else: desk.notify("Capture unavailable")


func _import_image() -> void:
    var dialog := FileDialog.new()
    dialog.access = FileDialog.ACCESS_FILESYSTEM
    dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    dialog.title = "Reference image"
    dialog.add_filter("*.png,*.webp,*.jpg,*.jpeg", "Images")
    desk.add_child(dialog)
    dialog.file_selected.connect(func(path):
        if desk.canvas.open_file(path) != OK: desk.notify("Could not open image")
        else: desk.sync()
        dialog.queue_free())
    dialog.canceled.connect(dialog.queue_free)
    dialog.popup_centered_ratio(.7)


func reflect() -> void:
    if is_instance_valid(_cycle):
        var words := "Stop cycle" if desk.cycle else "Cycle poses"
        if _cycle.text != words:
            _cycle.text = words
            _cycle.accessibility_name = words
            _cycle.set_meta(&"symbol", "pause" if desk.cycle else "play")
            sheet.paint(_cycle)
    if is_instance_valid(_frame_no):
        var current := -1
        for key: int in _cards:
            if key <= desk.tick: current = key
        _frame_no.text = desk.clip.markers.get(current, "Lead-in")
        for key: int in _cards:
            var button: Button = _cards[key]
            var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
            normal.border_color = Sheet.PINE if key == current else Sheet.EDGE
            normal.set_border_width_all(U.px(U.FOCUS) if key == current else U.px(U.RULE))
    if is_instance_valid(_part_menu):
        var names := studio.inspection.parts()
        if names != _parts or not _part_menu.item_count:
            _parts = names
            _part_menu.clear()
            _part_menu.add_item("All visible parts")
            for part in names: _part_menu.add_item(part)
            _part_menu.select(names.find(studio.solo) + 1)
        var stats := studio.inspection.summary()
        for key in _stats: _stats[key].text = str(stats[key])
        var size: Vector3 = stats.bounds.size
        _summary.text = "%.3f × %.3f × %.3f m" % [size.x, size.y, size.z]
    if not _fields.is_empty() and is_instance_valid(studio.motion.actor) and studio.motion.actor._courier:
        var values := _read_eyes()
        values.merge(_read_lips())
        values.grip = _read_grip()
        values.merge(desk.options, true)
        for entry: Array in _fields.values():
            var value: float = values[entry[2]] if entry[3] < 0 else values[entry[2]][entry[3]]
            entry[0].set_value_no_signal(value)
            entry[1].text = str(roundi(value * 100.))
