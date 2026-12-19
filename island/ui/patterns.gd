extends Node
## A pocket-sized textile studio. Editing a prop never changes other copies.
## All painting happens in memory until a complete stroke or a named save.
const U := preload("res://ui/paint.gd")
const Kit := preload("res://patterns/kit.gd")
const Design := Kit.Design
const Photo := preload("res://patterns/photo.gd")
const Crop := preload("res://patterns/crop.gd")
const Shelf := preload("res://patterns/shelf.gd")
const Swatch := preload("res://patterns/swatch.gd")
const Mixer := preload("res://patterns/mixer.gd")
const Grid := preload("res://patterns/pixel_grid.gd")
const Loom := preload("res://patterns/loom.gd")
const Preview := preload("res://patterns/preview.gd")
const TYPES = ["Rug", "Flag", "Sign"]
const TOOLS = [
    ["Pencil","brush","Paint a stitch    B"],
    ["Fill","fill","Fill a connected colour    G"],
    ["Erase","erase","Paint with the first thread    E"],
    ["Pick","sample","Pick a thread from the cloth    I"]
]
const HINTS = [
    "Right-click to pick a thread   ·   Shift-click for a straight line",
    "Fill touching stitches of one colour",
    "Erase restores the first thread in the palette",
    "Choose a stitch to return to the pencil"
]

var app
var db
var shelf: Shelf
var doc: Design
var grid: Grid
var preview: Preview
var controls := {}
var source := ""
var target := ""
var kind := ""
var style := 0
var last_file := ""
var saving := false
var _task := -1
var _draft_timer: Timer
var _editing := false
var _modal: Control
var _popup := {}
var _mixer_prior := {}
var _crop: Crop
var _photo_title := ""
var _converted := {}
var _session := false


func setup(controller) -> void:
    app = controller
    db = app.db
    app.pages["patterns"] = open_studio
    app.screen_change.connect(_leave)
    _draft_timer = Timer.new()
    _draft_timer.one_shot = true
    _draft_timer.wait_time = .93
    add_child(_draft_timer)
    _draft_timer.timeout.connect(_flush)
    set_process_input(false)


func _leave(previous: String, _next: String) -> void:
    if previous != "patterns":
        return
    _close_modal()
    _finish_title()
    if is_instance_valid(grid):
        grid.finish()
    _flush()
    _session = false
    controls.clear()
    set_process_input(false)


func _exit_tree() -> void:
    if shelf and shelf.pending:
        shelf.flush()
    if _task >= 0:
        WorkerThreadPool.wait_for_task_completion(_task)


func dirty() -> bool:
    return saving or (shelf and shelf.pending) or (_session and (_editing or (is_instance_valid(grid) and grid.dragging)))


func _start(params: Dictionary) -> void:
    if not shelf:
        shelf = Shelf.new(db)
    var id: String = params.get("id","")
    var item: Dictionary = db.objects.get(id,{})
    var origin: String = item.get("kind","")
    target = id if origin in Kit.IDS else ""
    source = target if target else ("photo:" + id if origin == "photo" else "studio")
    kind = params.get("kind","garden_flag")
    if kind not in Kit.IDS:
        kind = "garden_flag"
    style = posmod(int(params.get("style",0)),6)
    var value := Kit.sample(kind)
    var draft := shelf.resume(source)
    if target:
        kind = origin
        style = int(item.style)
        value = item.pattern if Design.valid(item.get("pattern")) else Kit.sample(kind)
        if draft and draft.value != value:
            app.toast("There’s an earlier draft in Library under Recent.","history")
    elif Design.valid(params.get("pattern")):
        value = params.pattern
    elif draft:
        value = draft.value
        if not params.has("kind"):
            kind = draft.kind
            style = draft.style
    doc = Design.new(value)
    if origin == "photo":
        var photo := _load_photo(item)
        if photo:
            doc.replace(Photo.convert(photo,db.title(id).get_basename(),Photo.crop(photo.get_size(),Vector2.ZERO,1.)))
        else:
            app.toast("This photo has no local preview.","help")
    _editing = false
    _session = true


func open_studio(params: Dictionary) -> void:
    if not _session:
        _start(params)
    controls = {}
    app.ui.dim(.45)
    var center := U.center(app.ui.overlay)
    U.fill(center,U.MD)
    var shell := U.sheet(center,U.PAPER,U.R_FRAME,U.XXL,U.XL)
    shell.name = "PatternStudio"
    controls.shell = shell
    var main := U.col(shell,U.LG)
    _header(main)
    var body := U.row(main,U.LG)
    var tools := U.sheet(body,U.WHITE,U.R_GROUP,U.XL,U.LG)
    tools.custom_minimum_size.x = 301
    _tools(U.col(tools))
    var loom := Loom.new()
    body.add_child(loom)
    grid = Grid.new()
    loom.add_child(grid)
    U.fill(grid,U.XXL)
    grid.setup(doc)
    grid.ink_changed.connect(_changed_image)
    grid.committed.connect(_committed)
    grid.picked.connect(_sync_tools)
    var right := U.sheet(body,U.WHITE,U.R_GROUP,U.XL,U.LG)
    right.custom_minimum_size.x = 362
    _fitting(U.col(right,U.MD))
    _footer(main)
    _sync(true)
    set_process_input(true)
    app.ui.set_window_panel(center)


func _header(main: Control) -> void:
    var line := U.row(main)
    if app.trail:
        U.round_btn(line,"back","Back",app.back,U.ACTION)
    U.texture(line, app.ui.badge("patterns"),U.EMBLEM)
    var title := U.col(line,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.txt(title,"Pattern Studio",U.DISPLAY,U.DARK,U.HEAVY)
    U.txt(title,"24 × 24 stitches",U.SMALL,U.SOFT)
    U.gap(line,U.LG)
    U.txt(line,"Name",U.BODY,U.SOFT)
    var field := U.input(line,"Untitled",doc.title,U.LARGE)
    field.max_length = Design.MAX_NAME
    field.custom_minimum_size.x = 256
    field.text_changed.connect(_renamed)
    field.text_submitted.connect(func(_v): field.release_focus())
    field.focus_exited.connect(_finish_title)
    controls.title = field
    U.gap(line,U.GAP)
    controls.blank = U.button(line,"Blank",_blank,U.FOG,U.INK)
    U.glyph_icon(controls.blank,"blank",U.INK)
    if source.begins_with("photo:"):
        var id := source.trim_prefix("photo:")
        controls.reframe = U.button(line,"Reframe",_crop_photo.bind(id),U.SEA,U.PINE,"full")
    controls.photos = U.button(line,"Photo",_photos,U.FOG,U.INK,"camera")
    controls.library = U.button(line,"Library",_library,U.MINT,U.PINE)
    U.glyph_icon(controls.library,"library",U.PINE)
    U.round_btn(line,"close","Close Pattern Studio",app.close_all,U.ACTION)


func _choice(p: Control, label: String, icon: String, action: Callable, width: int) -> Button:
    var b := U.button(p,label,action,U.FOG,U.INK,"",U.LARGE,U.SNUG,U.R_CONTROL,U.SMALL)
    U.glyph_icon(b,icon,U.INK)
    b.custom_minimum_size.x = width
    b.set_meta("glyph",icon)
    U.stretch(b)
    return b


func _select(b: Button, active: bool) -> void:
    var bg := U.PINE if active else U.FOG
    var fg := U.WHITE if active else U.INK
    U.glyph_icon(b,b.get_meta("glyph"),fg)
    for state in ["normal","hover","pressed","hover_pressed"]:
        var fill: Variant = bg if state == "normal" else (&"patterns.tab_hover_active" if active else &"patterns.tab_hover")
        b.add_theme_stylebox_override(state,U.plate(fill,U.R_CONTROL,U.SNUG))
    for label in [&"font_color",&"font_hover_color",&"font_pressed_color",&"font_hover_pressed_color",&"font_focus_color"]:
        U.font_color(b,fg,label)


func _tools(box: Control) -> void:
    U.txt(box,"Tools",U.LEAD,U.DARK,U.HEAVY)
    var t := U.grid(box,2,U.SM)
    controls.tools = []
    for i in TOOLS.size():
        var data: Array = TOOLS[i]
        var tool := _choice(t,data[0],data[1],_tool.bind(i),125)
        tool.tooltip_text = data[2]
        controls.tools.append(tool)
    U.gap(box,U.HAIR,U.HAIR)
    U.txt(box,"Mirror",U.BODY,U.DARK,U.HEAVY)
    var mirror := U.row(box,U.SM)
    controls.mx = _choice(mirror,"Left–right","mirror_x",_mirror.bind(true),125)
    controls.my = _choice(mirror,"Up–down","mirror_y",_mirror.bind(false),125)
    controls.mx.tooltip_text = "Reflect across the vertical axis    X"
    controls.my.tooltip_text = "Reflect across the horizontal axis    Y"
    U.gap(box)
    U.txt(box,"Thread box",U.LEAD,U.DARK,U.HEAVY)
    var presets := U.row(box,U.XS)
    U.round_btn(presets,"left","Previous palette",_cycle_palette.bind(-1),U.COMPACT)
    controls.palette = U.stretch(U.button(presets,"",_palettes,U.MINT,U.PINE,"",U.TOOL))
    U.round_btn(presets,"right","Next palette",_cycle_palette.bind(1),U.COMPACT)
    var swatches := U.grid(U.center(box),4,U.SNUG)
    controls.swatches = []
    for i in 16:
        var b := Swatch.new()
        swatches.add_child(b)
        b.setup(55.,_pick.bind(i))
        b.double_tapped.connect(_mix.bind(i))
        controls.swatches.append(b)
    controls.mix = U.button(box,"Mix colour",_mix,U.SEA,U.PINE,"")
    U.glyph_icon(controls.mix,"threads",U.PINE)
    controls.mix.tooltip_text = "Edit all stitches using this thread"


func _fitting(box: Control) -> void:
    var title := U.row(box,U.SNUG)
    U.txt(title,"Live preview",U.LEAD,U.DARK,U.HEAVY)
    U.gap(title)
    U.glyph_icon(U.texture(title,null,U.ICON),"turn",U.SOFT)
    U.txt(title,"Drag to turn",U.SMALL,U.SOFT,U.REGULAR)
    var tabs := U.row(box,U.SNUG)
    controls.kinds = []
    for i in Kit.IDS.size():
        var b := _choice(tabs,TYPES[i],TYPES[i].to_lower(),_frame.bind(Kit.IDS[i]),100)
        controls.kinds.append(b)
    preview = Preview.new()
    box.add_child(preview)
    preview.setup()
    var trim := U.row(box)
    U.txt(trim,"Trim",U.LEAD,U.DARK,U.HEAVY)
    U.gap(trim)
    controls.trim_name = U.txt(trim,"",U.SMALL,U.SOFT)
    var dyes := U.row(U.center(box),U.SNUG)
    controls.dyes = []
    for i in 6:
        var b := Swatch.new()
        dyes.add_child(b)
        b.setup(46.,_trim.bind(i))
        controls.dyes.append(b)
    var row := U.row(box,U.SM)
    controls.place = U.stretch(U.button(row,"Place flag",_place,U.PINE,U.WHITE,"build",U.HERO))
    controls.another = U.round_btn(row,"copy","Place a new copy",_build,U.LARGE,U.MINT,U.PINE)


func _footer(main: Control) -> void:
    var line := U.row(main,U.GAP)
    controls.undo = U.round_btn(line,"undo","Undo    Ctrl + Z",_history.bind(false),U.ACTION)
    controls.redo = U.round_btn(line,"redo","Redo    Ctrl + Y",_history.bind(true),U.ACTION)
    U.round_btn(line,"rotate","Turn pattern clockwise    R",_turn,U.ACTION)
    controls.grid = U.round_btn(line,"grid","Hide or show stitches    H",_grid,U.ACTION,U.MINT,U.PINE)
    controls.hint = U.trim(U.txt(line,"",U.BODY,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    controls.png = U.button(line,"PNG to pockets",_export,U.FOG,U.INK,"download",U.LARGE)
    controls.save = U.button(line,"Save to library",_save,U.SUN,U.DARK,"check",U.LARGE)
    U.min_width(controls.save, U.PICKER)
    controls.save.tooltip_text = "Keep this version in your personal library    Ctrl + S"


func _sync(rebuild := false) -> void:
    var image := doc.image()
    grid.refresh(image)
    if rebuild or preview.kind != kind:
        preview.frame(kind,style,image)
    else:
        preview.paint(image)
    controls.title.text = doc.title
    _sync_tools()
    _sync_preview()
    _status()


func _palette_name() -> String:
    var code: String = doc.data().palette
    for label in Design.Motifs.PALETTES:
        if Design.Motifs.PALETTES[label] == code:
            return label
    return "Custom"


func _sync_tools() -> void:
    for i in TOOLS.size():
        _select(controls.tools[i], i == doc.tool)
    _select(controls.mx,doc.mirror_x)
    _select(controls.my,doc.mirror_y)
    controls.hint.text = HINTS[doc.tool]
    controls.palette.text = _palette_name()
    for i in 16:
        var hex := doc.palette[i].to_html(false).to_upper()
        controls.swatches[i].update(doc.palette[i],i == doc.color,
            "Thread %d   ·   #%s\nDouble-click to mix this colour" % [i+1,hex])
    grid.update_brush()


func _sync_preview() -> void:
    for i in Kit.IDS.size():
        _select(controls.kinds[i],kind == Kit.IDS[i])
    for i in 6:
        var c := Color(Kit.Objects.DYES[i].split(" ")[5])
        controls.dyes[i].update(c,style == i,Kit.Objects.STYLES[i])
    controls.trim_name.text = Kit.Objects.STYLES[style]
    var applying: bool = target != "" and db.objects.get(target,{}).get("kind") == kind
    controls.another.visible = applying
    controls.place.text = "Apply to " + _noun() if applying else "Place " + _noun()
    U.glyph_icon(controls.place,"check" if applying else "build",U.WHITE)


func _noun() -> String:
    return TYPES[Kit.IDS.find(kind)].to_lower()


func _status() -> void:
    if not controls or not is_instance_valid(controls.get("save")):
        return
    controls.undo.disabled = doc.past.is_empty()
    controls.redo.disabled = doc.future.is_empty()
    var saved: bool = doc.data() in shelf.library and not shelf.pending
    controls.save.text = "In library" if saved else "Save to library"
    controls.save.disabled = saved
    controls.png.disabled = saving
    controls.png.text = "Saving PNG…" if saving else "PNG to pockets"


func _tool(index: int) -> void:
    grid.finish()
    doc.tool = index as Design.Tool
    _sync_tools()


func _mirror(horizontal: bool) -> void:
    grid.finish()
    if horizontal:
        doc.mirror_x = not doc.mirror_x
    else:
        doc.mirror_y = not doc.mirror_y
    _sync_tools()


func _pick(i: int) -> void:
    doc.color = i
    if doc.tool != Design.Tool.FILL:
        doc.tool = Design.Tool.BRUSH
    _sync_tools()


func _turn() -> void:
    grid.finish()
    doc.rotate()
    _after_replace()


func _grid() -> void:
    grid.show_grid = not grid.show_grid
    U.glyph_icon(controls.grid,"grid" if grid.show_grid else "eye",U.PINE)
    grid.update_brush()


func _frame(value: String) -> void:
    if value == kind:
        return
    kind = value
    preview.frame(value,style,doc.image())
    _sync_preview()
    _remember()


func _trim(value: int) -> void:
    style = value
    preview.set_style(style)
    _sync_preview()
    _remember()


func _cycle_palette(direction: int) -> void:
    var presets := Design.Motifs.PALETTES.keys()
    var slot := presets.find(_palette_name())
    if slot < 0 and direction < 0:
        slot = 0
    _choose_palette(presets[posmod(slot+direction,presets.size())])


func _choose_palette(label: String) -> void:
    _close_modal()
    doc.begin()
    doc.palette = Design.decode_palette(Design.Motifs.PALETTES[label])
    if doc.finish():
        _after_replace()


func _history(forward: bool) -> void:
    grid.finish()
    if doc.undo(forward):
        _after_replace()


func _renamed(text: String) -> void:
    doc.begin()
    _editing = true
    doc.title = text
    _status()


func _finish_title() -> void:
    if not _editing:
        return
    _editing = false
    doc.title = Design.clean_title(doc.title)
    if controls and is_instance_valid(controls.get("title")):
        controls.title.text = doc.title
    if doc.finish():
        _committed()


func _blank() -> void:
    _replace({"name":"Untitled","palette":doc.data().palette,"pixels":"0".repeat(Design.COUNT)})
    if doc.color == 0:
        _pick(1)


func _replace(value: Dictionary) -> void:
    _close_modal()
    if not Design.valid(value):
        app.toast("That pattern couldn’t be read.","help")
        return
    _finish_title()
    if doc.replace(value):
        _after_replace()
    _tool(Design.Tool.BRUSH)


func _after_replace() -> void:
    grid.reset_anchor()
    _sync()
    _remember()


func _changed_image(image: Image) -> void:
    preview.paint(image)


func _committed() -> void:
    _remember()
    _status()


func _remember() -> void:
    shelf.remember(source,kind,style,doc.data())
    _draft_timer.start()


func _flush() -> void:
    _draft_timer.stop()
    if shelf and not shelf.flush():
        app.toast("Couldn’t save the draft. Export a PNG to keep a copy.","help")
    _status()


func _save() -> void:
    grid.finish()
    _finish_title()
    var value := doc.data()
    if value not in shelf.library and shelf.library.size() >= Shelf.CAPACITY:
        app.toast("Library full. Remove a saved design to make space.","help")
        return
    if not shelf.archive(value):
        app.toast("Couldn’t save the pattern. Try PNG to pockets.","help")
        return
    _status()
    app.toast("Saved in Pattern Studio.","check")


func _place() -> void:
    _finish_title()
    grid.finish()
    if not target or db.objects.get(target,{}).get("kind") != kind:
        _build()
        return
    var item: Dictionary = db.objects[target].duplicate(true)
    item.pattern = doc.data()
    item.style = style
    var issue: String = db.change({"put":[item]},true)
    if issue:
        app.toast(issue,"help")
        return
    _remember()
    app.close_all()
    app.toast("Updated your " + _noun() + ".","check")


func _build() -> void:
    _finish_title()
    grid.finish()
    _remember()
    app.open("build",{"kind":kind,"style":style,"pattern":doc.data()})


func _export() -> void:
    if saving:
        return
    _finish_title()
    grid.finish()
    var folder: String = db.root.path_join("Patterns")
    var status := DirAccess.make_dir_recursive_absolute(folder)
    if status != OK:
        app.toast("Couldn’t create the Patterns folder. " + error_string(status),"help")
        return
    var title := Design.clean_title(doc.title).validate_filename()
    var file := folder.path_join("Pattern - " + title)
    var destination := file + ".png"
    var part := 1
    while FileAccess.file_exists(destination):
        part += 1
        destination = "%s (%d).png" % [file,part]
    saving = true
    _status()
    var result := [ERR_CANT_CREATE]
    _task = WorkerThreadPool.add_task(_write_png.bind(doc.image(),destination,result))
    while not WorkerThreadPool.is_task_completed(_task):
        await get_tree().process_frame
    WorkerThreadPool.wait_for_task_completion(_task)
    _task = -1
    saving = false
    if result[0] == OK:
        last_file = destination
        app.service.queue_import(PackedStringArray([destination]),"bag")
    else:
        app.toast("Couldn’t save the PNG. " + error_string(result[0]),"help")
    _status()


static func _write_png(image: Image, destination: String, result: Array) -> void:
    image.resize(Design.EXPORT_SIZE,Design.EXPORT_SIZE,Image.INTERPOLATE_NEAREST)
    result[0] = image.save_png(destination)


func _input(event: InputEvent) -> void:
    if not app or not app.initialized or app.mode != "patterns" or not _session:
        return
    if not event is InputEventKey or not event.pressed or event.echo or app.busy:
        return
    if app._choosing_file():
        return
    if event.keycode == KEY_ESCAPE and is_instance_valid(_modal):
        _close_modal()
        app.consume()
        return
    if event.ctrl_pressed and event.keycode == KEY_S and not is_instance_valid(_modal):
        _save()
        app.consume()
        return
    var focus := get_viewport().gui_get_focus_owner()
    if is_instance_valid(_modal) or focus is LineEdit or focus is TextEdit:
        return
    if event.ctrl_pressed:
        if event.keycode not in [KEY_Z,KEY_Y]:
            return
        _history(event.shift_pressed or event.keycode == KEY_Y)
    elif not event.alt_pressed:
        match event.keycode:
            KEY_B: _tool(Design.Tool.BRUSH)
            KEY_G: _tool(Design.Tool.FILL)
            KEY_E: _tool(Design.Tool.ERASE)
            KEY_I: _tool(Design.Tool.SAMPLE)
            KEY_X: _mirror(true)
            KEY_Y: _mirror(false)
            KEY_R: _turn()
            KEY_H: _grid()
            _: return
    else:
        return
    app.consume()


func _close_modal() -> void:
    if not is_instance_valid(_modal):
        return
    _modal.hide()
    _modal.queue_free()
    _modal = null
    _popup = {}
    _crop = null
    _converted = {}
    if _mixer_prior:
        doc.restore(_mixer_prior)
        _mixer_prior = {}
        if is_instance_valid(grid):
            _sync()


func _shade_click(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        _close_modal()


func _dialog(title: String, small := false) -> VBoxContainer:
    _close_modal()
    _finish_title()
    grid.finish()
    var shade := ColorRect.new()
    U.bind_color(shade,^"color",&"patterns.compact_shade" if small else &"patterns.editor_shade")
    app.ui.overlay.add_child(shade)
    U.fill(shade)
    shade.gui_input.connect(_shade_click)
    _modal = shade
    var center := U.center(shade)
    U.fill(center)
    if small:
        center.offset_right = -1036
    var shell := U.sheet(center,U.PAPER,U.R_DIALOG,U.XL,U.XL)
    shell.mouse_filter = Control.MOUSE_FILTER_STOP
    _popup.shell = shell
    var body := U.col(shell,U.MD)
    var top := U.row(body)
    U.stretch(U.txt(top,title,U.HEADING,U.DARK,U.HEAVY))
    _popup.close = U.round_btn(top,"close","Cancel    Esc",_close_modal,U.TOOL)
    app.ui.open_popup(shade,center)
    return body


func _palettes() -> void:
    var body := _dialog("Thread boxes")
    U.txt(body,"Choose a set to recolour the whole design.",U.BODY,U.SOFT,U.REGULAR)
    for label: String in Design.Motifs.PALETTES:
        var colors := Design.decode_palette(Design.Motifs.PALETTES[label])
        var row := U.row(body)
        U.texture(row,ImageTexture.create_from_image(Design.image_for(colors,doc.pixels)),U.ICON_HERO).texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
        var line := U.button(row,label,_choose_palette.bind(label),U.MINT if label == _palette_name() else U.WHITE,
            U.DARK,"",U.HERO,U.XL,U.R_CARD,U.BODY)
        line.custom_minimum_size.x = 580
        line.alignment = HORIZONTAL_ALIGNMENT_LEFT
        var sample := U.row(line,U.XS,BoxContainer.ALIGNMENT_END)
        U.fill(sample,U.MD)
        for color in colors:
            var chip := U.panel(sample,color,U.R_CHIP,0,false)
            chip.custom_minimum_size.x = 23
    U.txt(body,"You can always go back with Undo.",U.SMALL,U.SOFT,U.REGULAR)


func _mix(index: int = -1) -> void:
    var body := _dialog("Mix a colour",true)
    if index >= 0:
        _pick(index)
    _mixer_prior = doc.data()
    var value := doc.palette[doc.color]
    U.txt(body,"Thread %d   ·   All matching stitches" % (doc.color + 1),U.SMALL,U.SOFT)
    var mixer := Mixer.new()
    body.add_child(mixer)
    mixer.setup(value)
    _popup.mixer = mixer
    var row := U.row(body,U.GAP)
    var current := U.panel(row,value,U.R_SMALL,0,false)
    current.custom_minimum_size = Vector2(47,45)
    _popup.chip = current
    var field := U.input(row,"#RRGGBB","#"+value.to_html(false).to_upper(),U.ACTION)
    field.max_length = 7
    U.min_width(field, U.WIDE)
    _popup.hex = field
    var line := U.row(body,U.SM)
    U.stretch(U.button(line,"Cancel",_close_modal,U.FOG,U.INK,""))
    _popup.accept = U.stretch(U.button(line,"Use colour",_use_dye,U.PINE,U.WHITE,"check"))
    mixer.picked.connect(_set_dye)
    field.text_changed.connect(_hex)
    field.text_submitted.connect(func(_t): _use_dye())


func _hex(text: String) -> void:
    var hex := text.trim_prefix("#")
    var valid := hex.length() == 6 and Color.html_is_valid(hex)
    _popup.accept.disabled = not valid
    if valid:
        var color := Color(hex)
        _popup.mixer.choose(color)
        _set_dye(color,false)


func _set_dye(value: Color, from_mixer: bool = true) -> void:
    doc.palette[doc.color] = value
    _popup.chip.add_theme_stylebox_override("panel",U.plate(value,U.R_SMALL,0,0,0,U.CLEAR,0,false))
    if from_mixer:
        _popup.hex.text = "#"+value.to_html(false).to_upper()
        _popup.accept.disabled = false
    var image := doc.image()
    grid.refresh(image)
    preview.paint(image)
    grid.update_brush()


func _use_dye() -> void:
    if not _mixer_prior or _popup.accept.disabled:
        return
    _replace(doc.data())


func _library(section: String = "") -> void:
    if not section:
        section = "Saved" if shelf.library else "Starters"
    _gallery(section)


func _photos() -> void:
    _gallery("Photos")


func _gallery(section: String, page: int = 0) -> void:
    var photos := section == "Photos"
    var body := _dialog("Start from a photo" if photos else "Pattern library")
    body.custom_minimum_size.x = 935
    var top := U.row(body,U.SM)
    _popup.options = {}
    if photos:
        U.txt(top,"Choose any photograph on your islands.",U.BODY,U.SOFT,U.REGULAR)
    else:
        for group: String in ["Saved","Starters","Recent"]:
            var tab := U.button(top,group,_library.bind(group),U.PINE if group == section else U.FOG,
                U.WHITE if group == section else U.INK,"",U.TOOL)
            _popup.options[group] = tab
    U.gap(top)
    var search := U.input(top,"Find a photo" if photos else "Find a pattern","",U.ACTION)
    search.custom_minimum_size.x = 255
    search.size_flags_horizontal = Control.SIZE_SHRINK_END
    _popup.section = section
    _popup.query = search
    _popup.body = U.col(body,U.MD)
    _popup.body.custom_minimum_size = Vector2(934,196)
    var footer := U.row(body,U.GAP)
    _popup.info = U.trim(U.txt(footer,"",U.SMALL,U.SOFT,U.REGULAR))
    _popup.left = U.round_btn(footer,"left","Previous page",_browse.bind(-1),U.TOOL)
    _popup.page = U.txt(footer,"",U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    U.min_width(_popup.page, U.ROW_SM)
    _popup.right = U.round_btn(footer,"right","Next page",_browse.bind(1),U.TOOL)
    var cards := []
    if section == "Saved":
        cards = shelf.library
    elif section == "Recent":
        for record in shelf.drafts:
            cards.append(record.value)
    elif photos:
        for item in db.objects.values():
            if item.kind == "photo" and item.has("asset"):
                cards.append({"id":item.id,"name":db.title(item.id)})
        cards.sort_custom(func(a,b): return a.name.naturalnocasecmp_to(b.name)<0)
    else:
        cards = Design.Motifs.DESIGNS
    _popup.cards = cards
    search.text_changed.connect(func(_t): _gallery_page(0))
    _gallery_page(page)


func _browse(direction: int) -> void:
    _gallery_page(_popup.number+direction)


func _gallery_page(wanted: int) -> void:
    var section: String = _popup.section
    var all: Array = _popup.cards
    var query: String = _popup.query.text.strip_edges()
    var cards := all if query.is_empty() else all.filter(func(p): return p.name.findn(query) >= 0)
    var total := maxi(1, ceili(cards.size() / 10.))
    var page := clampi(wanted,0,total-1)
    _popup.page.text = "%d / %d" % [page+1,total]
    _popup.number = page
    _popup.left.disabled = page == 0
    _popup.right.disabled = page+1 == total
    _popup.entries = []
    _popup.removes = []
    match section:
        "Saved": _popup.info.text = "%d / %d saved   ·   Select a pattern to edit a new copy." % [all.size(),Shelf.CAPACITY]
        "Starters": _popup.info.text = "Choose a design to make it your own."
        "Recent": _popup.info.text = "Latest drafts from up to %d projects and props." % Shelf.WORKING
        "Photos": _popup.info.text = "Crop the picture and match it to 16 threads. Your photo stays intact."
    U.clear(_popup.body)
    if not cards:
        var empty := U.center(_popup.body)
        U.stretch(empty,true)
        var note := U.col(empty,U.SM)
        U.texture(note,app.ui.badge("patterns"),95)
        var hint := "No matches for this search."
        if not query:
            hint = "Save a pattern or try a starter."
            if section == "Photos":
                hint = "Import an image or take a photo on the island."
            elif section == "Recent":
                hint = "Start drawing to keep your first draft here."
        U.txt(note,hint,U.LEAD,U.DARK)
        return
    var matrix := U.grid(_popup.body,5,U.MD)
    _popup.body.custom_minimum_size.y = 395. if cards.size() > 5 else 196.
    for card: Dictionary in cards.slice(page*10,(page+1)*10):
        _gallery_card(matrix,card,section)


func _gallery_card(parent: Control, card: Dictionary, section: String) -> void:
    var photos := section == "Photos"
    var slot := U.col(parent,U.SNUG)
    var action := _crop_photo.bind(card.id) if photos else _replace.bind(card)
    var button := U.button(slot,"",action,U.WHITE,U.INK,"",U.TILE_LG,0,U.R_CARD)
    U.min_width(button, U.WIDE)
    button.tooltip_text = card.name
    var image: Image = _load_photo(db.objects[card.id],true) if photos else Design.picture(card)
    if image:
        var tex := U.texture(button,ImageTexture.create_from_image(image),1.)
        if not photos:
            tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
        U.fill(tex,U.GAP)
    else:
        button.text = "No preview"
        button.disabled = true
    _popup.entries.append(button)
    var row := U.row(slot,U.XXS)
    U.trim(U.txt(row,card.name,U.SMALL,U.DARK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    if section == "Saved":
        var remove := U.round_btn(row,"trash","Remove from the library",_ask_remove.bind(card),U.DENSE,U.FOG,U.SOFT)
        _popup.removes.append(remove)


func _ask_remove(value: Dictionary) -> void:
    var body := _dialog("Remove this pattern?")
    U.texture(body,ImageTexture.create_from_image(Design.picture(value)),116).texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    U.txt(body,value.name,U.LEAD,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(body,"Placed items and exported PNGs will keep their copies.",U.SMALL,U.SOFT,U.REGULAR)
    var row := U.row(body,U.GAP)
    U.stretch(U.button(row,"Keep",_library))
    _popup.accept = U.stretch(U.button(row,"Remove from library",_remove.bind(value),U.CORAL,U.WHITE,"trash"))


func _remove(value: Dictionary) -> void:
    if not shelf.remove(value):
        app.toast("Couldn’t update the library.","help")
        return
    _library("Saved")
    _status()


func _load_photo(item: Dictionary, small: bool = false) -> Image:
    if item.get("kind") != "photo" or not str(item.get("asset","")).is_valid_filename():
        return null
    for thumbnail in [small, not small]:
        var path: String = db.image_path(item,thumbnail)
        if not FileAccess.file_exists(path):
            continue
        var image := Image.load_from_file(path)
        if image and not image.is_empty():
            return image
    return null


func _crop_photo(id: String) -> void:
    var image := _load_photo(db.objects.get(id,{}))
    if not image:
        app.toast("This photo has no local preview.","help")
        return
    _photo_title = Design.clean_title(db.title(id).get_basename())
    var body := _dialog("Frame your photo")
    var row := U.row(body,U.XL)
    _popup.photo_mode = 0
    var original := U.col(row)
    var title := U.row(original,U.SNUG)
    U.trim(U.txt(title,_photo_title))
    _crop = Crop.new()
    _popup.out = U.col(row)
    U.txt(_popup.out,"24 × 24 preview")
    _popup.preview = U.texture(_popup.out,null,317)
    _popup.preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    U.round_btn(title,"minus","Zoom out",_crop.magnify.bind(false),U.COMPACT)
    U.round_btn(title,"plus","Zoom in",_crop.magnify.bind(true),U.COMPACT)
    U.round_btn(title,"reload","Reset framing",_crop.reset,U.COMPACT)
    _popup.out.get_child(0).custom_minimum_size.y = 36
    original.add_child(_crop)
    _crop.reframed.connect(_reframe)
    var modes := U.row(body,U.GAP)
    _popup.photo_modes = []
    for i in 3:
        var label: String = ["Natural","Vivid","This palette"][i]
        var icon: String = ["sign","sample","threads"][i]
        var pick := _choice(modes,label,icon,_photo_mode.bind(i),175)
        pick.tooltip_text = [
            "Choose 16 colours from the photo",
            "Boost contrast and bring out small details",
            "Use the 16 colours already in your thread box"
        ][i]
        _popup.photo_modes.append(pick)
    _crop.setup(image)
    var bottom := U.row(body)
    U.round_btn(bottom,"back","Choose another photo",_photos,U.ACTION)
    U.stretch(U.txt(bottom,"Drag to crop   ·   Scroll to zoom",U.SMALL,U.SOFT,U.REGULAR))
    _popup.accept = U.button(bottom,"Use photo",_accept_photo,U.PINE,U.WHITE,"check")


func _photo_mode(index: int) -> void:
    _popup.photo_mode = index
    _reframe()


func _reframe() -> void:
    var mode: int = _popup.photo_mode
    for i in 3:
        _select(_popup.photo_modes[i], i == mode)
    var fixed := doc.palette if mode == 2 else PackedColorArray()
    _converted = Photo.convert(_crop.source,_photo_title,_crop.window,mode == 1,fixed)
    var image := Design.picture(_converted)
    if _popup.preview.texture:
        _popup.preview.texture.update(image)
    else:
        _popup.preview.texture = ImageTexture.create_from_image(image)


func _accept_photo() -> void:
    _replace(_converted)
