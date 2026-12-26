extends Control
## Standalone art QA. Nothing in the island preloads this project.
const Sheet := preload("sheet.gd")
const U := Sheet.U
const Canvas := preload("canvas.gd")
const Studio := preload("studio.gd")
const Motion := Studio.Motion
const Objects := Studio.Objects
const Slides := preload("thumbnails.gd")
const Sidebar := preload("controls.gd")
const Transport := preload("transport.gd")
const VIEWS := ["Face", "Full body", "Animation", "Objects"]
const CAMERAS := {"Front": Vector2(0., 5.), "¾": Vector2(37., 7.), "Profile": Vector2(90., 3.), "Back": Vector2(180., 5.)}
const RATE := 60.
const TURNTABLE := {"id": "turn", "label": "Turntable", "frames": 360, "poster": 0,
    "markers": {0: "Start", 90: "90°", 180: "180°", 270: "270°"}}

var sheet := Sheet.new()
var canvas := Canvas.new()
var studio := canvas.studio
var slides := Slides.new()
var transport := Transport.new()
var controls := Sidebar.new()
var cast := Motion.cast_list()
var props := Objects.catalog()
var subject: Dictionary
var view := "Full body"
var tab := "Poses"
var style := 0
var person := 0
var object_id := 0
var options := {}
var takes: Array[Dictionary] = []
var clip: Dictionary
var tick := 0
var running := false
var loop := true
var cycle := false
var speed := 1.
var spin := false
var step := .0
var output := ""
var stage: VBoxContainer
var _header: HBoxContainer
var _sidebar: PanelContainer
var _layout: HBoxContainer
var _message: Label
var _angle := Vector2.ZERO
var _countdown := .0
var _refresh := false


func _ready() -> void:
    theme = U.theme()
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    output = OS.get_environment("PUFFIN_GYM_OUT")
    if output.is_empty(): output = ProjectSettings.globalize_path("res://../target/godot/gym").simplify_path()
    var tone := GradientTexture2D.new()
    tone.fill = GradientTexture2D.FILL_RADIAL
    tone.fill_from = Vector2(.38, .42)
    tone.fill_to = Vector2(1.05, .66)
    tone.gradient = Gradient.new()
    tone.gradient.colors = PackedColorArray([Sheet.PAPER, Color("f5ead8")])
    tone.width = 512
    tone.height = 512
    var ground := TextureRect.new()
    ground.mouse_filter = MOUSE_FILTER_IGNORE
    ground.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    ground.texture = tone
    add_child(ground)
    ground.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    _layout = U.row(self, 0)
    _layout.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    var margin := U.pad(_layout, U.XL, U.LG)
    margin.size_flags_horizontal = Sheet.GROW
    stage = U.col(margin, U.SM)
    _header = U.row(stage, U.SM)
    stage.add_child(canvas)
    canvas.reset_requested.connect(reset_camera)
    canvas.pen_started.connect(stop)
    canvas.view_changed.connect(_dragging)
    _sidebar = PanelContainer.new()
    _sidebar.add_theme_stylebox_override("panel", sheet.box(Sheet.PAPER, U.R_TRACK, Sheet.EDGE))
    _layout.add_child(_sidebar)
    add_child(slides)
    controls.setup(self, _sidebar)
    transport.setup(self)
    _message = sheet.label(self, "", U.CAPTION, Sheet.WHITE)
    _message.add_theme_stylebox_override("normal", sheet.box(Sheet.PINE, U.R_CHIP, Sheet.CLEAR, U.MD))
    _message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _message.custom_minimum_size.y = U.px(U.COMPACT)
    _message.hide()
    resized.connect(rescale)
    rescale()
    for i in props.size():
        if props[i].kind == "computer":
            object_id = i
            break
    var args := OS.get_cmdline_user_args()
    start(PackedStringArray() if "--gym-check" in args else args)


func start(args: PackedStringArray) -> void:
    var chosen := "wave"
    var seek_to := -1
    for arg in args:
        if arg.begins_with("--actor="):
            var id := arg.trim_prefix("--actor=")
            for i in cast.size():
                if cast[i].id == id: person = i
        if arg.begins_with("--object="):
            var id := arg.trim_prefix("--object=")
            for i in props.size():
                if props[i].id == id or props[i].kind == id:
                    object_id = i
                    view = "Objects"
                    break
        if arg == "--face": view = "Face"
        if arg.begins_with("--clip="): chosen = arg.trim_prefix("--clip=")
        if arg.begins_with("--frame="): seek_to = maxi(0, arg.trim_prefix("--frame=").to_int())
    mount(chosen)
    if seek_to >= 0: seek(seek_to)


func rescale() -> void:
    sheet.compact = size.x < 1280. or size.y < 785.
    _sidebar.custom_minimum_size.x = clampf(roundf(size.x * .277), 336., 504.)
    if not subject.is_empty():
        sync()
        canvas.fit.call_deferred()


func _clear(parent: Node) -> void:
    for child in parent.get_children():
        parent.remove_child(child)
        child.queue_free()


func mount(preferred := "", keep_camera := false) -> void:
    stop()
    options.clear()
    subject = props[object_id] if view == "Objects" else cast[person]
    studio.mount(subject, view == "Objects", style)
    if not studio.model:
        notify("Model unavailable · " + subject.label)
        return
    if studio.prop:
        takes = [TURNTABLE]
        if studio.objects.motion:
            takes.push_front({"id": "mechanism", "label": studio.objects.motion, "frames": 360, "poster": 0,
                "markers": {0: "0 s", 60: "1 s", 120: "2 s", 180: "3 s", 240: "4 s", 300: "5 s"}})
        tab = "Library" if tab not in ["Inspect", "Light", "Compare"] else tab
    else:
        takes = Motion.clips(subject.id)
    clip = find_take(preferred)
    tick = clip.poster
    if not keep_camera: reset_camera()
    canvas.marks.clear()
    studio.sample(clip.id, tick)
    _angle = studio.orbit
    sync()


func find_take(id: String) -> Dictionary:
    for take in takes:
        if take.id == id: return take
    return takes[0]


func select_view(title: String) -> void:
    if view == title: return
    var changed := (view == "Objects") != (title == "Objects")
    view = title
    tab = {"Objects": "Library", "Animation": "Keys"}.get(title, "Poses")
    if changed:
        style = 0
        mount("walk" if title == "Animation" else "wave")
        return
    reset_camera()
    if view == "Animation" and clip.group != "Motion":
        choose("walk")
    else:
        sync()


func select_actor(index: int) -> void:
    person = index
    style = 0
    if tab in ["Face", "Hands"] and person != 0: tab = "Poses"
    mount(clip.id)


func select_object(entry: Dictionary) -> void:
    object_id = props.find(entry)
    style = 0
    mount()


func show_tab(name: String) -> void:
    tab = name
    sync()


func set_style(index: int) -> void:
    var at := tick
    style = index
    mount(clip.id, true)
    seek(at)


func show_surface(mode: String, solo := "") -> void:
    studio.surface(mode, solo)
    canvas.queue_redraw()
    sync()


func focus(part: String) -> void:
    studio.framing = part
    studio.pan = Vector2.ZERO
    studio.magnification = 1.
    studio.follow(true)
    canvas.queue_redraw()
    transport.reflect()


func reset_camera() -> void:
    spin = false
    studio.orthographic = false
    studio.lens = 65.
    var start_angle: Vector2 = subject.angle if studio.prop else Vector2(-12., 6.)
    studio.orbit = start_angle
    _angle = start_angle
    focus("face" if view == "Face" else "body")


func camera_at(angle: Vector2) -> void:
    spin = false
    studio.orbit = angle
    _dragging()
    studio.frame_subject()
    canvas.queue_redraw()


func _dragging() -> void:
    spin = false
    _angle = studio.orbit
    if clip.id == "turn": _angle.x -= 360. * tick / clip.frames
    transport.reflect()


func reset() -> void:
    canvas.ink(false)
    canvas.show_rig = false
    canvas.gesture = false
    canvas.compare("Single")
    canvas.marks.clear()
    studio.mode = "lit"
    studio.light_angle = -35.
    studio.lighting = "Window"
    studio.lighting_gain = 1.
    studio.light()
    speed = 1.
    loop = true
    style = 0
    mount("idle")


func choose(id: String, frame := -1, play := false) -> void:
    stop()
    options.clear()
    if studio.prop: studio.orbit = _angle
    clip = find_take(id)
    seek(clip.poster if frame < 0 else frame)
    running = play
    sync()


func seek(frame: int, pause := true) -> void:
    if pause: stop()
    tick = clampi(frame, 0, clip.frames - 1)
    if clip.id == "turn":
        studio.orbit.x = _angle.x + 360. * tick / clip.frames
    studio.sample(clip.id, tick, options)
    canvas.queue_redraw()
    transport.reflect()
    controls.reflect()


func stop() -> void:
    running = false
    cycle = false
    step = .0
    transport.reflect()


func play() -> void:
    if running: stop()
    else:
        if tick == clip.frames - 1: seek(0)
        running = true
    transport.reflect()
    controls.reflect()


func sequence(direction: int, animate := false) -> void:
    var index := posmod(takes.find(clip) + direction, takes.size())
    choose(takes[index].id, 0 if animate else -1, animate)
    cycle = animate
    controls.reflect()


func _process(delta: float) -> void:
    if _message.visible:
        _countdown -= delta
        if _countdown <= .0: _message.hide()
    if subject.is_empty(): return
    if spin:
        studio.orbit.x = wrapf(studio.orbit.x + delta * 27., -180., 180.)
        studio.frame_subject()
        canvas.queue_redraw()
    if not running: return
    step += delta * RATE * speed
    var frames := floori(step)
    if not frames: return
    step -= frames
    var target := tick + frames
    if target >= clip.frames:
        if cycle:
            sequence(1, true)
            return
        if not loop:
            seek(clip.frames - 1)
            return
        target %= int(clip.frames)
    seek(target, false)


func sync() -> void:
    if _refresh: return
    _refresh = true
    _rebuild.call_deferred()


func _rebuild() -> void:
    _refresh = false
    _clear(_header)
    var heading := "Object Gym" if studio.prop else "Character Gym"
    var title := sheet.label(_header, heading, U.HEADING if sheet.compact else U.DISPLAY, Sheet.TEXT, sheet.serif)
    title.size_flags_horizontal = SIZE_SHRINK_BEGIN
    if size.x >= 1320.:
        sheet.label(_header, "%02d" % (object_id + 1 if studio.prop else person + 1), U.MICRO, Sheet.RUST, sheet.mono)
    U.gap(_header)
    var menu := sheet.panel(_header)
    menu.size_flags_vertical = SIZE_SHRINK_CENTER
    var bar := U.row(U.pad(menu, U.XS, U.XS), U.XXS)
    for title_text in VIEWS:
        var button := sheet.button(bar, title_text, select_view.bind(title_text))
        sheet.paint(button, view == title_text)
    var clay := sheet.button(bar, "Clay", _clay)
    sheet.paint(clay, studio.mode == "clay")
    var sun := sheet.button(bar, "" if sheet.compact else "Lighting", show_tab.bind("Light"), "sun", "Studio lighting")
    sheet.paint(sun, tab == "Light")
    transport.build()
    controls.build()


func _clay() -> void:
    show_surface("lit" if studio.mode == "clay" else "clay", studio.solo)


func notify(words: String) -> void:
    _message.text = words
    _message.reset_size()
    _message.position = Vector2((stage.size.x - _message.size.x) * .5, U.px(U.GUTTER))
    _message.show()
    _countdown = 2.6


func save() -> void:
    await RenderingServer.frame_post_draw
    var full := get_viewport().get_texture().get_image()
    var image := full.get_region(Rect2i(canvas.get_global_rect()))
    if DirAccess.make_dir_recursive_absolute(output) != OK:
        notify("Could not create export folder")
        return
    var filename := "%s-%s-%03d-%d.png" % [subject.label.validate_filename(), clip.id, tick, Time.get_ticks_msec()]
    var path := output.path_join(filename)
    if image.save_png(path) == OK:
        print("Gym capture ", path)
        notify("Saved  " + filename)
    else:
        notify("Could not save capture")


func _input(event: InputEvent) -> void:
    if not event is InputEventKey or not event.pressed or not is_visible_in_tree(): return
    var owner := get_viewport().gui_get_focus_owner()
    if owner is LineEdit or owner is TextEdit: return
    if owner is Range and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END]: return
    match event.keycode:
        KEY_SPACE:
            if not event.echo: play()
        KEY_LEFT, KEY_RIGHT:
            var direction := 1 if event.keycode == KEY_RIGHT else -1
            if event.shift_pressed: transport.marker(direction)
            else: seek(tick + direction)
        KEY_HOME: seek(0)
        KEY_END: seek(clip.frames - 1)
        KEY_F: reset_camera()
        KEY_R: reset()
        KEY_D:
            canvas.ink(not canvas.draw_over)
            controls.build()
        KEY_S:
            if not event.is_command_or_control_pressed(): return
            save()
        KEY_Z:
            if not event.is_command_or_control_pressed(): return
            canvas.marks.pop_back()
            canvas.queue_redraw()
        KEY_ESCAPE:
            canvas.ink(false)
            canvas.compare("Single")
            stop()
            sync()
        _: return
    get_viewport().set_input_as_handled()
