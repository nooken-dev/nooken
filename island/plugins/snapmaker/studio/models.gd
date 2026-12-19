extends Node
## A read-only studio for island mesh files. Native code resolves the managed
## asset and parses geometry. No resource path in a model is opened by Godot.

const U = preload("res://ui/paint.gd")
const Colors = preload("res://plugins/snapmaker/colors.gd")
const Turntable = preload("res://plugins/snapmaker/studio/turntable.gd")
const Axis = preload("res://plugins/snapmaker/studio/axis.gd")
const Mini = preload("res://plugins/snapmaker/studio/miniature.gd")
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
    var extension: String = item.get("filename","").get_extension().to_lower()
    requested = item.get("asset", "") if toolpath or extension in _formats else ""
    var title := "Toolpath preview" if toolpath else "Model Studio"
    var available := get_viewport().get_visible_rect().size
    var content: VBoxContainer = app.ui.window(title, mini(1360,int(available.x)-36),
        mini(840,int(available.y)-40), item.get("filename", ""), false, Colors.GROUP)
    var header := content.get_child(0)
    pin = U.button(header, "Set miniature", _pin, Colors.MINT, Colors.DARK, "pin", 47, 17, 22)
    header.move_child(pin, header.get_child_count() - 2)
    pin.tooltip_text = "Use this glaze and orientation on the file prop"
    pin.visible = false
    shutter = U.button(header, "Take photo", _photo, Colors.PINE, Colors.WHITE, "camera", 47, 20, 22)
    header.move_child(shutter, header.get_child_count() - 2)
    shutter.tooltip_text = "Save a clean image of this view to Pockets"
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
    var pad := U.sheet(body, Colors.SEA, 25, 30, 20, 0)
    var col := U.col(U.center(pad), 7, BoxContainer.ALIGNMENT_CENTER)
    col.custom_minimum_size.x = 510.0
    var icon := U.texture(col, U.Art.icon("model"), 152)
    icon.size_flags_horizontal = U.MID
    U.txt(col, "Preview unavailable" if problem else "Preparing the turntable…",
        27, Colors.DARK, 920, HORIZONTAL_ALIGNMENT_CENTER)
    if problem:
        U.wrap(U.txt(col, problem, 20, Colors.INK, 720, HORIZONTAL_ALIGNMENT_CENTER))
        U.gap(col, 0, 14)
        U.button(col, "Go back", app.back, Colors.PINE, Colors.WHITE, "back", 46, 19, 22).size_flags_horizontal = U.MID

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
    pending = data
    var toolpath := data.has("shown")
    var folder := "Preview/Prints" if toolpath else "Preview/Models"
    var filename := reading + (".lines" if toolpath else ".positions")
    var file: String = db.root.path_join(folder).path_join(filename)
    reader = Thread.new()
    var read := _read_lines.bind(file,int(data.shown)) if toolpath else _read.bind(file,int(data.triangles),bool(data.get("normals",false)))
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
        _notice(data.get("error", "The preview is incomplete. Try opening this file again."))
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
    var stage := U.col(body,12)
    preview = Turntable.new()
    stage.add_child(preview)
    U.stretch(preview,true)
    preview.setup(mesh,{},report.dimensions,&"plugins.puffin.snapmaker.toolpath_line",true)
    var tools := U.row(stage,9)
    U.button(tools,"Reset",preview.preset.bind("Studio"),Colors.FOG,Colors.DARK,"reload")
    U.button(tools,"Top",preview.preset.bind("Top"),Colors.FOG,Colors.DARK)
    U.gap(tools)
    var size: Array = report.dimensions
    U.txt(tools,"%.1f × %.1f × %.1f mm" % size,17,Colors.INK,850)
    var notes := PackedStringArray(["Drag to orbit · Right-drag to pan · Scroll to zoom"])
    if report.shown < report.segments: notes.append("Showing a sample of the extrusion moves.")
    if report.skipped_arcs: notes.append("Some arcs use unsupported commands.")
    U.wrap(U.txt(stage,"   ".join(notes),16,Colors.SOFT,750))

func _draw_studio(mesh: ArrayMesh, vectors: Dictionary) -> void:
    U.clear(body)
    measures.clear()
    units.clear()
    controls.clear()
    swatches.clear()
    pin.visible = report.get("miniature", false)
    shutter.visible = true
    shutter.disabled = writer != null
    var split := U.row(body, 20)
    var stage := U.col(split, 13)
    U.stretch(stage, true)
    preview = Turntable.new()
    stage.add_child(preview)
    U.stretch(preview, true)
    var look := Mini.pose(db, requested)
    paint = look.get("paint", 0)
    preview.setup(mesh, vectors, report.dimensions, Mini.glaze_role(paint))
    if not look.is_empty():
        preview.orient(look.y)
        preview.yaw = look.yaw
    var zoom_box := U.sheet(preview, U.alpha(Colors.WHITE,0.92), 24, 4, 4, 2)
    var lens := U.row(zoom_box, 0)
    U.round_btn(lens, "minus", "Zoom out", preview.magnify.bind(1.0 / 1.25), 39, Colors.CLEAR, Colors.DARK)
    zoom_label = U.txt(lens, "", 17, Colors.DARK, 900, HORIZONTAL_ALIGNMENT_CENTER)
    zoom_label.custom_minimum_size.x = 66.0
    U.round_btn(lens, "plus", "Zoom in", preview.magnify.bind(1.25), 39, Colors.CLEAR, Colors.DARK)
    U.anchor(zoom_box, Control.PRESET_TOP_RIGHT, Vector2.ZERO, Vector2(-20, 19))
    var badge := U.badge(preview, report.format, Colors.DARK, Colors.WHITE, 17)
    U.anchor(badge, Control.PRESET_TOP_LEFT, Vector2.ZERO, Vector2(22, 21))
    var help := U.badge(preview, "Drag to orbit   ·   Right-drag to pan   ·   Scroll to zoom",
        U.alpha(Colors.WHITE,0.82), Colors.DARK, 16)
    U.anchor(help, Control.PRESET_BOTTOM_RIGHT, Vector2.ZERO, Vector2(-20, -19))
    var tools := U.row(stage, 9)
    U.button(tools, "Reset", preview.preset.bind("Studio"), Colors.FOG, Colors.DARK, "reload", 46, 16, 22)
    for angle in ["Front", "Side", "Top"]:
        U.button(tools, angle, preview.preset.bind(angle), Colors.FOG, Colors.DARK, "", 46, 17, 22)
    U.gap(tools)
    controls.spin = U.button(tools, "Spin", _spin, Colors.MINT, Colors.DARK, "play", 46, 16, 22)
    if not vectors.normals.is_empty():
        controls.smooth = U.button(tools, "Smooth", preview.smooth, Colors.MINT, Colors.DARK, "sun", 46, 16, 22)
        controls.smooth.tooltip_text = "Blend the light across gentle curves"
    controls.edges = U.button(tools, "Edges", preview.wire, Colors.MINT, Colors.DARK, "grid", 46, 16, 22)
    controls.edges.tooltip_text = "Show each triangle edge"
    controls.stand = U.button(tools, "Stand", preview.stage, Colors.MINT, Colors.DARK, "eye", 46, 16, 22)
    controls.stand.tooltip_text = "Show the turntable base"
    var side := U.col(split, 13)
    side.custom_minimum_size.x = 356.0
    _measurements(side)
    _topology(side)
    _styles(side)
    preview.updated.connect(_update_controls)
    preview.measured.connect(_read_ruler)
    _update_controls()
    _dye(paint)
    _units(int(assumptions.get(requested, 0)))

func _measurements(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, 24, 20, 16, 2)
    U.stretch(card, true)
    var col := U.col(card, 6)
    U.txt(col, "Measurements", 24, Colors.DARK, 940)
    if report.unitless:
        var unit_row := U.row(col, 5)
        U.txt(unit_row, "File units", 17, Colors.SOFT, 800)
        U.gap(unit_row)
        for i in UNITS.size():
            var unit := U.button(unit_row, UNITS[i], _units.bind(i), Colors.FOG, Colors.DARK, "", 35, 11, 17, 16)
            unit.tooltip_text = "This file has no units. Read each unit as 1 " + UNITS[i] + "."
            units.append(unit)
    else:
        U.txt(col, "Scaled from the 3MF file", 17, Colors.SOFT, 750)
    U.gap(col, 0, 2)
    for i in 3:
        var axis := U.row(col, 10)
        var chip := U.sheet(axis, Axis.AXES[i], 17, 0, 0, 0)
        chip.custom_minimum_size = Vector2(31, 31)
        U.txt(chip, "XYZ"[i], 17, Colors.WHITE, 960, HORIZONTAL_ALIGNMENT_CENTER)
        _number(axis, 22)
    U.gap(col)
    var tape := U.sheet(col, &"plugins.puffin.snapmaker.measurements_panel", 15, 10, 9, 0)
    var row_tape := U.row(tape, 10)
    controls.ruler = U.button(row_tape, "Measure", preview.measure, Colors.MINT, Colors.DARK, "move", 38, 11, 17, 16)
    controls.ruler.tooltip_text = "Pick two points on the model. Nearby corners snap into place."
    distance_label = U.trim(U.txt(row_tape, "", 17, Colors.DARK, 880, HORIZONTAL_ALIGNMENT_CENTER))
    U.gap(col)
    U.panel(col, Colors.FOG, 2).custom_minimum_size.y = 2.0
    for title in ["Surface area", "Volume"]:
        var row := U.row(col, 10)
        U.txt(row, title, 18, Colors.SOFT)
        _number(row, 19)
    measures[4].tooltip_text = ("Signed volume of the closed mesh" if report.volume != null else
        "Volume requires a closed surface with consistent face directions.")

func _number(row: HBoxContainer, px: int) -> void:
    var label := U.trim(U.txt(row, "", px, Colors.INK, 890, HORIZONTAL_ALIGNMENT_RIGHT))
    measures.append(label)

func _topology(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, 24, 20, 16, 2)
    var col := U.col(card, 7)
    var header := U.row(col, 8)
    U.txt(header, "Geometry", 23, Colors.DARK, 930)
    U.gap(header)
    var sealed := bool(report.closed)
    var badge := U.badge(header, "Closed mesh" if sealed else "Open seams",
        Colors.MINT if sealed else &"plugins.puffin.snapmaker.topology_paint", Colors.PINE if sealed else &"plugins.puffin.snapmaker.topology_paint_2", 15)
    badge.tooltip_text = ("All edges are paired." if sealed else
        "Some edges are open, shared by several faces or wound inconsistently.")
    var info := U.row(col, 12)
    for field in ["triangles", "vertices"]:
        var pair := U.col(info, 0)
        U.stretch(pair)
        U.txt(pair, _commas(int(report[field])), 22, Colors.INK, 920)
        U.txt(pair, field.capitalize(), 16, Colors.SOFT, 740)
    if int(report.discarded) > 0:
        U.txt(col, "%s zero-area faces skipped" % _commas(int(report.discarded)), 16, Colors.SOFT)
    if report.unitless:
        U.gap(col, 0, 2)
        var orient := U.row(col, 7)
        U.txt(orient, "Upright axis", 17, Colors.SOFT)
        U.gap(orient)
        controls.z = U.button(orient, "Z up", preview.orient.bind(false), Colors.FOG, Colors.DARK, "", 35, 13, 17, 16)
        controls.y = U.button(orient, "Y up", preview.orient.bind(true), Colors.FOG, Colors.DARK, "", 35, 13, 17, 16)

func _styles(side: VBoxContainer) -> void:
    var card := U.sheet(side, Colors.WHITE, 24, 20, 16, 2)
    var col := U.col(card, 12)
    var top := U.row(col, 6)
    U.txt(top, "Glaze", 23, Colors.DARK, 940)
    U.gap(top)
    paint_name = U.txt(top, "", 17, Colors.SOFT)
    var colors := U.row(col, 10, BoxContainer.ALIGNMENT_CENTER)
    for i in GLAZES.size():
        var role: String = "plugins.puffin.snapmaker.glaze_"+GLAZES[i].to_lower()
        var chip := U.round_btn(colors, "", GLAZES[i], _dye.bind(i), 44, role, Colors.INK)
        chip.add_theme_stylebox_override("hover", U.plate(role+"_hover", 22, 0, 0, 3, Colors.DARK, 2))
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
            U.plate("plugins.puffin.snapmaker.glaze_"+GLAZES[i].to_lower(), 22, 0, 0, 1, Colors.DARK if active else &"plugins.puffin.snapmaker.dye_panel", 3 if active else 1))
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
        _highlight(units[i], i == source_unit, 11)
    var mm: float = MM[source_unit]
    for i in 3:
        measures[i].text = _figure(report.dimensions[i] * mm, "mm")
    measures[3].text = _figure(report.area * pow(mm * 0.1, 2), "cm²")
    measures[4].text = _figure(report.volume * pow(mm * 0.1, 3), "cm³") if report.volume != null else "Unavailable"
    _read_ruler()

func _read_ruler() -> void:
    var label := ""
    if not preview.measuring:
        distance_label.text = "Point to point"
    elif preview.marks.size() == 2:
        var unit: float = MM[source_unit] * report.dimensions.max() * 0.5
        label = _figure(preview.marks[0].distance_to(preview.marks[1]) * unit, "mm")
        distance_label.text = label
    else:
        distance_label.text = "Pick a point" if preview.marks.is_empty() else "Pick a second point"
    preview.ruler.caption = label
    preview.ruler.queue_redraw()

func _spin() -> void:
    preview.spin(not preview.auto_spin)

func _update_controls() -> void:
    controls.spin.text = "Pause" if preview.auto_spin else "Spin"
    _highlight(controls.spin, preview.auto_spin, 16, "pause" if preview.auto_spin else "play")
    _highlight(controls.ruler, preview.measuring, 11, "move")
    controls.ruler.text = "Done" if preview.measuring else "Measure"
    if controls.has("smooth"):
        _highlight(controls.smooth, preview.rounded, 16, "sun")
    _highlight(controls.edges, preview.edges, 16, "grid")
    _highlight(controls.stand, preview.show_stage, 16, "eye")
    if controls.has("y"):
        _highlight(controls.y, preview.y_up, 13)
        _highlight(controls.z, not preview.y_up, 13)
    zoom_label.text = "%d%%" % roundi(preview.zoom * 100.0)

func _highlight(button: Button, active: bool, pad: int, icon := "") -> void:
    var fg := Colors.WHITE if active else Colors.DARK
    var radius := roundi(button.custom_minimum_size.y * 0.5)
    var tint := Colors.PINE if active else (Colors.MINT if icon else Colors.FOG)
    for variant in ["normal", "hover", "pressed"]:
        var bg: Variant = tint
        if variant == "hover":
            bg = &"plugins.puffin.snapmaker.highlight_hover_active" if active else &"plugins.puffin.snapmaker.highlight_hover"
        if variant == "pressed":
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
    app.toast("Your miniature now wears " + GLAZES[paint] + ".", "check")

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
        app.toast("Couldn’t save this view. " + error_string(status), "help")
    photo_path = ""

func _exit_tree() -> void:
    if reader:
        reader.wait_to_finish()
    if writer:
        writer.wait_to_finish()
