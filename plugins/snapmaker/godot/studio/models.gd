extends Node
## A read-only studio for island mesh files. Native code resolves the managed
## asset and parses geometry. No resource path in a model is opened by Godot.

const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
const Colors = preload("res://plugins/external/snapmaker/colors.gd")
const Turntable = preload("res://plugins/external/snapmaker/studio/turntable.gd")
const Axis = preload("res://plugins/external/snapmaker/studio/axis.gd")
const Mini = preload("res://plugins/external/snapmaker/studio/miniature.gd")
const GLAZES = Mini.GLAZES
const UNITS = ["mm", "cm", "in", "m"]
const MM = [1.0, 10.0, 25.4, 1000.0]

var app
var db
var requested := ""
var reading := ""
var needed := ""
var queue: Dictionary = {}
var unavailable: Dictionary = {}
var pin: Button
var reader: Thread
var pending: Dictionary
var report: Dictionary
var writer: Thread
var photo_path := ""
var shutter: Button
var body: MarginContainer
var preview: Turntable
var measures: Array[Label] = []
var units: Array[Button] = []
var controls: Dictionary = {}
var swatches: Array[Button] = []
var zoom_label: Label
var distance_label: Label
var paint_name: Label
var paint := 0
var source_unit := 0
var assumptions: Dictionary = {}
var _active := false
var _job := 0
var _formats := []
var _offline_preview := false

func setup(controller, formats: Array) -> void:
    app = controller
    db = app.db
    _formats = formats
    _active = true
    app.screen_change.connect(_leaving)
    Mini.setup(self,formats)
    set_process(false)

func stop() -> void:
    _active = false
    if _job: app.service.cancel(_job)
    app.screen_change.disconnect(_leaving)
    Mini.stop(get_tree())

func _leaving(previous: String, _next: String) -> void:
    if previous not in ["model","toolpath"]:
        return
    requested = ""
    needed = ""
    preview = null
    report = {}
    controls.clear()
    swatches.clear()
    units.clear()
    measures.clear()

func show_model(params: Dictionary) -> void:
    _show(params,false)

func show_toolpath(params: Dictionary) -> void:
    _show(params,true)

func _show(params: Dictionary, toolpath: bool) -> void:
    var item: Dictionary = db.objects.get(params.get("id", ""), {})
    _offline_preview = OS.has_feature("web") and params.is_empty() and db.native.has_method("sample_viewer_item")
    if _offline_preview:
        item = db.native.sample_viewer_item("toolpath" if toolpath else "model")
    var extension: String = item.get("filename","").get_extension().to_lower()
    requested = item.get("asset", "") if toolpath or extension in _formats else ""
    var title := L10n.text("Toolpath preview") if toolpath else L10n.text("Model Studio")
    var available := get_viewport().get_visible_rect().size
    var content: VBoxContainer = app.ui.window(title, mini(1360,int(available.x)-36),
        mini(840,int(available.y)-40), item.get("filename", ""), false, Colors.GROUP)
    var actions := Layout.flow(content)
    pin = U.button(actions, L10n.text("Set miniature"), _pin, Colors.MINT, Colors.DARK, "pin", U.LARGE)
    pin.tooltip_text = L10n.text("Use this glaze and orientation on the file prop")
    pin.visible = false
    shutter = U.button(actions, L10n.text("Take photo"), _photo, Colors.PINE, Colors.WHITE, "camera", U.LARGE)
    shutter.tooltip_text = L10n.text("Save photos to Pockets in the installed game.") if _offline_preview \
        else "Save a clean image of this view to Pockets"
    shutter.visible = false
    body = U.pad(content, 0, 0)
    U.stretch(body, true)
    if requested.length() != 32 or not requested.is_valid_hex_number():
        requested = ""
        _notice("Choose a G-code file from Pockets." if toolpath else "Choose an imported STL, OBJ or 3MF from Pockets.")
        return
    _notice()
    needed = requested
    _start()

func _notice(problem := "") -> void:
    U.clear(body)
    var pad := U.sheet(body, Colors.SEA, U.R_GROUP, U.SECTION, U.XL)
    var col := U.col(pad, U.SNUG, BoxContainer.ALIGNMENT_CENTER)
    var icon := U.texture(col, U.Art.icon("model"), U.EMBLEM)
    icon.size_flags_horizontal = U.MID
    U.wrap(U.txt(col, L10n.text("Preview unavailable") if problem else L10n.text("Preparing the turntable…"),
        U.TITLE, Colors.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    if problem:
        U.wrap(U.txt(col, problem, U.LEAD, Colors.INK, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
        U.gap(col, 0, U.MD)
        U.button(col, L10n.text("Go back"), app.back, Colors.PINE, Colors.WHITE, "back").size_flags_horizontal = U.MID

func request_miniature(asset: String) -> void:
    if reading == asset or unavailable.has(asset):
        return
    queue[asset] = true
    _start.call_deferred()

func _start() -> void:
    # At most one parser and one temporary position stream at a time. Foreground
    # inspections come first, then the small displays that just entered a room.
    if reading or not _active:
        return
    if needed:
        reading = needed
        needed = ""
        queue.erase(reading)
        var operation := "print_toolpath" if app.mode == "toolpath" else "model"
        _job = app.service.request(operation, {"asset": reading}, _parsed)
    elif not queue.is_empty():
        reading = queue.keys().front()
        queue.erase(reading)
        _job = app.service.request("model", {"asset": reading, "miniature": true}, _mounted)

func _mounted(result: Dictionary) -> void:
    _job = 0
    if not _active: return
    if result.get("miniature", false):
        Mini.refresh(get_tree(), db, reading)
    else:
        # Keep the original ferry for missing, unsupported or oversized meshes.
        unavailable[reading] = true
    reading = ""
    _start()

func _parsed(data: Dictionary) -> void:
    _job = 0
    if not _active: return
    if data.has("error"):
        _finish(data, {})
        return
    var toolpath := data.has("shown")
    var folder := "Preview/Prints" if toolpath else "Preview/Models"
    var filename := reading + (".lines" if toolpath else ".positions")
    var file: String = db.root.path_join(folder).path_join(filename)
    var read := _read_lines.bind(file,int(data.shown)) if toolpath else _read.bind(file,int(data.triangles),bool(data.get("normals",false)))
    # The offline Web template does not run a worker thread.
    if _offline_preview:
        _finish(data, read.call())
        return
    pending = data
    reader = Thread.new()
    if reader.start(read) == OK:
        set_process(true)
    else:
        reader = null
        _finish(data, read.call())

static func _read(path: String, triangles: int, normals: bool) -> Dictionary:
    if triangles < 1 or triangles > 500000:
        return {}
    var length := triangles * 36
    var file := FileAccess.open(path, FileAccess.READ)
    if not file or file.get_length() != length * (2 if normals else 1):
        return {}
    var points := Mini.vectors(file, length, false)
    var smooth := Mini.vectors(file, length, true) if normals else PackedVector3Array()
    file.close()
    DirAccess.remove_absolute(path)
    if points.is_empty() or (normals and smooth.is_empty()):
        return {}
    # Build the surface picker beside the decoded geometry, off the main
    # thread. It never attaches collision shapes or bodies to the island.
    var picker := TriangleMesh.new()
    if not picker.create_from_faces(points):
        return {}
    return {"points": points, "normals": smooth, "picker": picker}

static func _read_lines(path: String, count: int) -> Dictionary:
    if count < 1 or count > 150000: return {}
    var file := FileAccess.open(path,FileAccess.READ)
    if not file or file.get_length() != count * 24: return {}
    var points := Mini.vectors(file,count * 24,false)
    file.close()
    DirAccess.remove_absolute(path)
    return {"points":points} if not points.is_empty() else {}

func _process(_delta: float) -> void:
    if reader and not reader.is_alive():
        var vectors: Dictionary = reader.wait_to_finish()
        reader = null
        _finish(pending, vectors)
        pending = {}
    if writer and not writer.is_alive():
        var status: int = writer.wait_to_finish()
        writer = null
        _saved(status)
    set_process(reader != null or writer != null)

func _finish(data: Dictionary, vectors: Dictionary) -> void:
    if not _active: return
    var completed := reading
    reading = ""
    if data.get("miniature", false):
        Mini.refresh(get_tree(), db, completed)
        unavailable.erase(completed)
    if needed == completed:
        needed = ""
    _start.call_deferred()
    if requested != completed or app.mode not in ["model","toolpath"]:
        return
    if vectors.is_empty():
        _notice(data.get("error", L10n.text("The preview is incomplete. Try opening this file again.")))
        return
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = vectors.points
    var toolpath := data.has("shown")
    if not toolpath and not vectors.normals.is_empty():
        arrays[Mesh.ARRAY_NORMAL] = vectors.normals
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES if toolpath else Mesh.PRIMITIVE_TRIANGLES, arrays)
    report = data
    if toolpath: _draw_toolpath(mesh)
    else: _draw_studio(mesh, vectors)

func _draw_toolpath(mesh: ArrayMesh) -> void:
    U.clear(body)
    var stage := U.col(body,U.MD)
    preview = Turntable.new()
    stage.add_child(preview)
    U.stretch(preview,true)
    preview.setup(mesh,{},report.dimensions,&"plugins.puffin.snapmaker.toolpath_line",true)
    var tools := Layout.flow(stage)
    U.button(tools,L10n.text("Reset"),preview.preset.bind(L10n.text("Studio")),Colors.FOG,Colors.DARK,"reload")
    U.button(tools,L10n.text("Top"),preview.preset.bind(L10n.text("Top")),Colors.FOG,Colors.DARK)
    var size: Array = report.dimensions
    U.txt(tools,L10n.text("%.1f × %.1f × %.1f mm") % size,U.SMALL,Colors.INK)
    var notes := PackedStringArray(["Drag to orbit · Right-drag to pan · Scroll to zoom"])
    if report.shown < report.segments: notes.append("Showing a sample of the extrusion moves.")
    if report.skipped_arcs: notes.append("Some arcs use unsupported commands.")
    U.wrap(U.txt(stage,"   ".join(notes),U.SMALL,Colors.SOFT,U.REGULAR))

func _draw_studio(mesh: ArrayMesh, vectors: Dictionary) -> void:
    U.clear(body)
    measures.clear()
    units.clear()
    controls.clear()
    swatches.clear()
    pin.visible = report.get("miniature", false)
    shutter.visible = true
    shutter.disabled = writer != null or _offline_preview
    var scroll := U.scroll(body)
    var split := BoxContainer.new()
    split.name = "ModelStudioPanels"
    U.separation(split, U.XL)
    scroll.add_child(split)
    U.stretch(split, true)
    var stage := U.col(split, U.MD)
    U.stretch(stage, true)
    preview = Turntable.new()
    stage.add_child(preview)
    U.stretch(preview, true)
    U.min_height(preview, U.TILE_XL)
    var look := Mini.pose(db, requested)
    paint = look.get("paint", 0)
    preview.setup(mesh, vectors, report.dimensions, Mini.glaze_role(paint))
    if not look.is_empty():
        preview.orient(look.y)
        preview.yaw = look.yaw
    var zoom_box := U.sheet(preview, U.alpha(Colors.WHITE,0.92), U.R_GROUP, U.XS, U.XS)
    var lens := U.row(zoom_box, 0)
    U.round_btn(lens, "minus", L10n.text("Zoom out"), preview.magnify.bind(1.0 / 1.25), U.TOOL, Colors.CLEAR, Colors.DARK)
    zoom_label = U.txt(lens, "", U.SMALL, Colors.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(zoom_label, U.ROW_SM)
    U.round_btn(lens, "plus", L10n.text("Zoom in"), preview.magnify.bind(1.25), U.TOOL, Colors.CLEAR, Colors.DARK)
    U.anchor(zoom_box, Control.PRESET_TOP_RIGHT, Vector2.ZERO, Vector2(-20, 19))
    var badge := U.badge(preview, report.format, Colors.DARK, Colors.WHITE, U.SMALL)
    U.anchor(badge, Control.PRESET_TOP_LEFT, Vector2.ZERO, Vector2(22, 21))
    var help := U.badge(preview, L10n.text("Drag to orbit   ·   Right-drag to pan   ·   Scroll to zoom"),
        U.alpha(Colors.WHITE,0.82), Colors.DARK, U.SMALL)
    U.anchor(help, Control.PRESET_BOTTOM_RIGHT, Vector2.ZERO, Vector2(-20, -19))
    var tools := Layout.flow(stage)
    U.button(tools, L10n.text("Reset"), preview.preset.bind(L10n.text("Studio")), Colors.FOG, Colors.DARK, "reload")
    for angle in ["Front", "Side", "Top"]:
        U.button(tools, angle, preview.preset.bind(angle), Colors.FOG, Colors.DARK, "")
    controls.spin = U.button(tools, L10n.text("Spin"), _spin, Colors.MINT, Colors.DARK, "play")
    if not vectors.normals.is_empty():
        controls.smooth = U.button(tools, L10n.text("Smooth"), preview.smooth, Colors.MINT, Colors.DARK, "sun")
        controls.smooth.tooltip_text = L10n.text("Blend the light across gentle curves")
    controls.edges = U.button(tools, L10n.text("Edges"), preview.wire, Colors.MINT, Colors.DARK, "grid")
    controls.edges.tooltip_text = L10n.text("Show each triangle edge")
    controls.stand = U.button(tools, L10n.text("Stand"), preview.stage, Colors.MINT, Colors.DARK, "eye")
    controls.stand.tooltip_text = L10n.text("Show the turntable base")
    var side_scroll := U.scroll(split)
    side_scroll.size_flags_horizontal = Control.SIZE_FILL
    var side := U.col(side_scroll, U.MD)
    U.stretch(side, true)
    _measurements(side)
    _topology(side)
    _styles(side)
    var fit := func():
        split.vertical = scroll.size.x < U.px(U.BOOK_WIDTH) + U.px(U.TILE_MD)
        side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if split.vertical else ScrollContainer.SCROLL_MODE_AUTO
        side_scroll.custom_minimum_size.x = 0. if split.vertical else U.px(U.LIMIT) + 2. * U.px(U.XXL)
    scroll.resized.connect(fit)
    U.watch_palette(split, fit)
    fit.call()
    preview.updated.connect(_update_controls)
    preview.measured.connect(_read_ruler)
    _update_controls()
    _dye(paint)
    _units(int(assumptions.get(requested, 0)))

func _measurements(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(card, true)
    var col := U.col(card, U.SNUG)
    U.txt(col, L10n.text("Measurements"), U.HEADING, Colors.DARK, U.HEAVY)
    if report.unitless:
        var unit_row := Layout.flow(col, U.XS)
        U.txt(unit_row, L10n.text("File units"), U.SMALL, Colors.SOFT)
        for i in UNITS.size():
            var unit := U.button(unit_row, UNITS[i], _units.bind(i), Colors.FOG, Colors.DARK, "", U.COMPACT)
            unit.tooltip_text = L10n.text("This file has no units. Read each unit as 1 ") + UNITS[i] + "."
            units.append(unit)
    else:
        U.txt(col, L10n.text("Scaled from the 3MF file"), U.SMALL, Colors.SOFT, U.REGULAR)
    U.gap(col, 0, U.XXS)
    for i in 3:
        var axis := U.row(col, U.GAP)
        var chip := U.sheet(axis, Axis.AXES[i], U.R_CONTROL, 0, 0)
        U.min_width(chip, U.DENSE)
        U.min_height(chip, U.DENSE)
        U.txt(chip, L10n.text("XYZ")[i], U.SMALL, Colors.WHITE, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        _number(axis, U.LEAD)
    U.gap(col)
    var tape := U.sheet(col, &"plugins.puffin.snapmaker.measurements_panel", U.R_CONTROL, U.GAP, U.SM)
    var row_tape := Layout.flow(tape, U.GAP)
    controls.ruler = U.button(row_tape, L10n.text("Measure"), preview.measure, Colors.MINT, Colors.DARK, "move", U.COMPACT)
    controls.ruler.tooltip_text = L10n.text("Pick two points on the model. Nearby corners snap into place.")
    distance_label = U.trim(U.txt(row_tape, "", U.SMALL, Colors.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    U.gap(col)
    U.min_height(U.panel(col, Colors.FOG, U.R_TRACK), U.FOCUS)
    for title in ["Surface area", "Volume"]:
        var row := U.row(col, U.GAP)
        U.txt(row, title, U.BODY, Colors.SOFT)
        _number(row, U.BODY)
    measures[4].tooltip_text = (L10n.text("Signed volume of the closed mesh") if report.volume != null else
        "Volume requires a closed surface with consistent face directions.")

func _number(row: HBoxContainer, px: StringName) -> void:
    var label := U.trim(U.txt(row, "", px, Colors.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT))
    measures.append(label)

func _topology(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, U.R_GROUP, U.XL, U.LG)
    var col := U.col(card, U.SNUG)
    var header := U.row(col, U.SM)
    U.txt(header, L10n.text("Geometry"), U.HEADING, Colors.DARK, U.HEAVY)
    U.gap(header)
    var sealed := bool(report.closed)
    var badge := U.badge(header, L10n.text("Closed mesh") if sealed else L10n.text("Open seams"),
        Colors.MINT if sealed else &"plugins.puffin.snapmaker.topology_paint", Colors.PINE if sealed else &"plugins.puffin.snapmaker.topology_paint_2", U.CAPTION)
    badge.tooltip_text = (L10n.text("All edges are paired.") if sealed else
        "Some edges are open, shared by several faces or wound inconsistently.")
    var info := U.row(col)
    for field in ["triangles", "vertices"]:
        var pair := U.col(info, 0)
        U.stretch(pair)
        U.txt(pair, _commas(int(report[field])), U.LEAD, Colors.INK, U.HEAVY)
        U.txt(pair, field.capitalize(), U.SMALL, Colors.SOFT, U.REGULAR)
    if int(report.discarded) > 0:
        U.txt(col, L10n.text("%s zero-area faces skipped") % _commas(int(report.discarded)), U.SMALL, Colors.SOFT)
    if report.unitless:
        U.gap(col, 0, U.XXS)
        var orient := Layout.flow(col, U.SNUG)
        U.txt(orient, L10n.text("Upright axis"), U.SMALL, Colors.SOFT)
        controls.z = U.button(orient, L10n.text("Z up"), preview.orient.bind(false), Colors.FOG, Colors.DARK, "", U.COMPACT)
        controls.y = U.button(orient, L10n.text("Y up"), preview.orient.bind(true), Colors.FOG, Colors.DARK, "", U.COMPACT)

func _styles(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, U.R_GROUP, U.XL, U.LG)
    var col := U.col(card, U.MD)
    var top := U.row(col, U.SNUG)
    U.txt(top, L10n.text("Glaze"), U.HEADING, Colors.DARK, U.HEAVY)
    U.gap(top)
    paint_name = U.txt(top, "", U.SMALL, Colors.SOFT)
    var colors := Layout.flow(col, U.GAP)
    colors.alignment = FlowContainer.ALIGNMENT_CENTER
    for i in GLAZES.size():
        var role: String = "plugins.puffin.snapmaker.glaze_"+GLAZES[i].to_lower()
        var chip := U.round_btn(colors, "", GLAZES[i], _dye.bind(i), U.ACTION, role, Colors.INK)
        chip.add_theme_stylebox_override("hover", U.plate(role+"_hover", U.R_CARD, 0, 0, 3, Colors.DARK, U.FOCUS))
        swatches.append(chip)

func _dye(index: int) -> void:
    paint = index
    paint_name.text = GLAZES[paint]
    for i in swatches.size():
        var active := i == paint
        var chip := swatches[i]
        var ink: StringName = Colors.WHITE if i not in [2, 5] else Colors.DARK
        U.bind_appearance(chip,^"icon",func() -> Texture2D: return U.glyph_texture("check",ink) if active else null)
        chip.add_theme_stylebox_override("normal",
            U.plate("plugins.puffin.snapmaker.glaze_"+GLAZES[i].to_lower(), U.R_CARD, 0, 0, 1, Colors.DARK if active else &"plugins.puffin.snapmaker.dye_panel", U.SELECT if active else U.RULE))
    preview.paint(Mini.glaze_role(index))

static func _commas(value: int) -> String:
    var raw := str(value)
    var out := ""
    for i in raw.length():
        if i > 0 and (raw.length() - i) % 3 == 0:
            out += ","
        out += raw[i]
    return out

static func _figure(value: float, suffix: String) -> String:
    if value == 0.0:
        return "0 " + suffix
    if value < 0.0001 or value > 9999999.0:
        var exponent := floori(log(value) / log(10.0))
        return "%s × 10^%d %s" % [String.num(value / pow(10.0, exponent), 2), exponent, suffix]
    var parts := String.num(value, 4 if value < 1.0 else 2).split(".")
    var result := _commas(int(parts[0]))
    if parts.size() > 1:
        result += "." + parts[1]
    return result + " " + suffix

func _units(index: int) -> void:
    source_unit = index if report.unitless else 0
    assumptions[requested] = source_unit
    for i in units.size():
        _highlight(units[i], i == source_unit, U.GAP)
    var mm: float = MM[source_unit]
    for i in 3:
        measures[i].text = _figure(report.dimensions[i] * mm, "mm")
    measures[3].text = _figure(report.area * pow(mm * 0.1, 2), "cm²")
    measures[4].text = _figure(report.volume * pow(mm * 0.1, 3), "cm³") if report.volume != null else L10n.text("Unavailable")
    _read_ruler()

func _read_ruler() -> void:
    var label := ""
    if not preview.measuring:
        distance_label.text = L10n.text("Point to point")
    elif preview.marks.size() == 2:
        var unit: float = MM[source_unit] * report.dimensions.max() * 0.5
        label = _figure(preview.marks[0].distance_to(preview.marks[1]) * unit, "mm")
        distance_label.text = label
    else:
        distance_label.text = L10n.text("Pick a point") if preview.marks.is_empty() else L10n.text("Pick a second point")
    preview.ruler.caption = label
    preview.ruler.queue_redraw()

func _spin() -> void:
    preview.spin(not preview.auto_spin)

func _update_controls() -> void:
    controls.spin.text = L10n.text("Pause") if preview.auto_spin else L10n.text("Spin")
    _highlight(controls.spin, preview.auto_spin, U.LG, "pause" if preview.auto_spin else "play")
    _highlight(controls.ruler, preview.measuring, U.GAP, "move")
    controls.ruler.text = L10n.text("Done") if preview.measuring else L10n.text("Measure")
    if controls.has("smooth"):
        _highlight(controls.smooth, preview.rounded, U.LG, "sun")
    _highlight(controls.edges, preview.edges, U.LG, "grid")
    _highlight(controls.stand, preview.show_stage, U.LG, "eye")
    if controls.has("y"):
        _highlight(controls.y, preview.y_up, U.MD)
        _highlight(controls.z, not preview.y_up, U.MD)
    zoom_label.text = "%d%%" % roundi(preview.zoom * 100.0)

func _highlight(button: Button, active: bool, pad: StringName, icon := "") -> void:
    var fg := Colors.WHITE if active else Colors.DARK
    var radius := U.R_CONTROL if icon and icon != "move" else U.R_SMALL
    var tint := Colors.PINE if active else (Colors.MINT if icon else Colors.FOG)
    for variant in ["normal", "hover", "pressed", "hover_pressed"]:
        var bg: Variant = tint
        if variant == "hover":
            bg = &"plugins.puffin.snapmaker.highlight_hover_active" if active else &"plugins.puffin.snapmaker.highlight_hover"
        if variant in ["pressed","hover_pressed"]:
            bg = &"plugins.puffin.snapmaker.highlight_pressed" if active else &"plugins.puffin.snapmaker.highlight_pressed_idle"
        button.add_theme_stylebox_override(variant, U.plate(bg, radius, pad))
    for key in [&"font_color", &"font_focus_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
        U.font_color(button,fg,key)
    if icon:
        U.glyph_icon(button,icon,fg)

func _pin() -> void:
    if not is_instance_valid(preview) or not report.get("miniature", false):
        return
    preview.spin(false)
    if not db.settings.get("model_looks") is Dictionary:
        db.settings.model_looks = {}
    db.settings.model_looks[requested] = {"paint": paint, "yaw": preview.yaw, "y": preview.y_up}
    Mini.refresh(get_tree(), db, requested)
    db.remember()
    app.toast(L10n.text("Your miniature now wears ") + GLAZES[paint] + ".", "check")

func _photo() -> void:
    if writer or not is_instance_valid(preview):
        return
    var subject := preview
    shutter.disabled = true
    subject.refresh()
    await RenderingServer.frame_post_draw
    if not is_instance_valid(subject) or preview != subject:
        return
    var img := subject.viewport.get_texture().get_image()
    if not img or img.is_empty():
        _saved(ERR_CANT_ACQUIRE_RESOURCE)
        return
    app.sound.cue("camera")
    var flash := ColorRect.new()
    flash.color = U.color(&"plugins.puffin.snapmaker.photo_background")
    flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
    subject.add_child(flash)
    U.fill(flash)
    var fade := flash.create_tween()
    fade.tween_property(flash, "modulate:a", 0.0, 0.2)
    fade.tween_callback(flash.queue_free)
    var folder: String = db.root.path_join("Snapshots")
    var result := DirAccess.make_dir_recursive_absolute(folder)
    if result != OK:
        _saved(result)
        return
    var stamp := Time.get_datetime_string_from_system(false, true).replace(":", ".")
    var base := folder.path_join("Model Studio " + stamp)
    photo_path = base + ".png"
    var i := 1
    while FileAccess.file_exists(photo_path):
        i += 1
        photo_path = "%s (%d).png" % [base, i]
    writer = Thread.new()
    if writer.start(_save_image.bind(img, photo_path)) == OK:
        set_process(true)
    else:
        writer = null
        _saved(_save_image(img, photo_path))

static func _save_image(img: Image, path: String) -> int:
    return img.save_png(path)

func _saved(status: int) -> void:
    if is_instance_valid(shutter):
        shutter.disabled = false
    if status == OK:
        app.service.queue_import(PackedStringArray([photo_path]), "bag")
    else:
        app.toast(L10n.text("Couldn’t save this view. ") + error_string(status), "help")
    photo_path = ""

func _exit_tree() -> void:
    if reader:
        reader.wait_to_finish()
    if writer:
        writer.wait_to_finish()
