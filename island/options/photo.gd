extends Node
## The normal orbit controller still owns the follow camera and collision.
## Pan in the camera plane so moving the frame never moves the character.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const GLASS := &"camera_overlay.glass"
const LENSES := [17.35, 10.72, 5.36, 3.57]
var app
var stage
var saving := false
var last_file := ""
var _saved := {}
var _writer: Thread
var _file := ""
var _panning := false
var _pan := Vector2.ZERO
var _guides: Control
var _grid: Button
var _wave: Button
var _hide: Button
var _shutter: Button
var _lens_buttons := []
var _lens := -1
var _distances := LENSES.duplicate()
var _pan_speed := 1.
var _pan_response := 20.


func setup(controller) -> void:
    app = controller
    stage = app.stage
    _configure()
    Config.watch(self,["photo.camera"],_configure)
    set_process(false)


func _configure() -> void:
    var presets := ["wide_distance", "standard_distance", "zoom_in_distance", "close_distance"]
    for i in presets.size():
        var configured := Config.number("photo.camera",presets[i],LENSES[i])
        _distances[i] = stage.clamp_zoom(configured,stage.SNAPSHOT_CAMERA)
    _pan_speed = Config.number("photo.camera","pan_speed",1.,.1,4.)
    _pan_response = Config.number("photo.camera","pan_response",20.,1.,100.)
    for i in _lens_buttons.size(): _lens_buttons[i].text = _lens_label(i)


func _lens_label(index: int) -> String:
    return str(snappedf(_distances[1] / _distances[index],.1)).trim_suffix(".0") + "×"


func open() -> void:
    if _saved.is_empty():
        _saved = {
            "orbit": stage.orbit, "zoom": stage.zoom, "pitch": stage.pitch,
            "h": stage.camera.h_offset, "v": stage.camera.v_offset,
            "visible": stage.player.visible
        }
        _reset()
    stage.free_cam = true
    var overlay: Control = app.ui.overlay
    _guides = U.layer(overlay)
    _guides.name = "Guides"
    _guides.visible = false
    for part in [1., 2.]:
        var x := U.panel(_guides, &"camera_overlay.grid", 0)
        x.anchor_left = part / 3.
        x.anchor_right = x.anchor_left
        x.anchor_bottom = 1.
        x.offset_right = 1.45
        var y := U.panel(_guides, &"camera_overlay.grid", 0)
        y.anchor_top = part / 3.
        y.anchor_bottom = y.anchor_top
        y.anchor_right = 1.
        y.offset_bottom = 1.45
    var left := U.row(overlay, U.GAP)
    U.anchor(left, Control.PRESET_TOP_LEFT, Vector2(294, 56), Vector2(32, 28))
    var back := U.round_btn(left, "close", "Leave camera    Esc", app.back, U.LARGE, U.PAPER, U.PINE)
    back.name = "LeaveCamera"
    var chip := U.sheet(left, GLASS, U.R_GROUP, U.MD, U.SM)
    chip.size_flags_vertical = U.MID
    var logo := U.row(chip, U.SM)
    U.texture(logo, app.ui.badge("camera"), U.ICON_XL)
    U.txt(logo, "Camera", U.BODY, U.WHITE, U.HEAVY)
    var right := U.row(overlay, U.GAP, BoxContainer.ALIGNMENT_END)
    U.anchor(right, Control.PRESET_TOP_RIGHT, Vector2(435, 56), Vector2(-32, 28))
    _grid = U.round_btn(right, "grid", "Rule of thirds    G", _toggle_grid, U.LARGE, GLASS, U.WHITE)
    _grid.name = "PhotoGrid"
    U.round_btn(right, "undo", "Reset view    Middle click", _reset, U.LARGE, GLASS, U.WHITE).name = "ResetPhoto"
    U.button(right, "Album", app.open.bind("album"), U.PAPER, U.PINE, app.ui.badge("album"), U.LARGE, U.LG, U.R_GROUP).name = "PhotoAlbum"
    var bottom := U.row(overlay, U.LG, BoxContainer.ALIGNMENT_CENTER)
    U.anchor(bottom, Control.PRESET_CENTER_BOTTOM, Vector2(720, 94), Vector2(0, -67))
    var lens_plate := U.sheet(bottom, GLASS, U.R_FRAME, U.SNUG, U.SNUG)
    lens_plate.custom_minimum_size.x = 268
    lens_plate.size_flags_vertical = U.MID
    var lenses := U.row(lens_plate, U.XS)
    _lens_buttons.clear()
    for i in LENSES.size():
        var choice := U.button(lenses, _lens_label(i), _set_lens.bind(i), U.CLEAR, U.WHITE, "", U.ACTION, U.SM, U.R_GROUP)
        choice.name = "Lens" + str(i)
        U.stretch(choice)
        _lens_buttons.append(choice)
    _shutter = U.round_btn(bottom, "camera", "Take photo    Space", snapshot, U.SHUTTER, U.WHITE, U.PINE)
    _shutter.name = "Shutter"
    _shutter.disabled = saving
    U.icon_width(_shutter, U.ICON_FEATURE)
    _shutter.add_theme_stylebox_override("normal", U.plate(&"camera_overlay.shutter_normal",U.R_FRAME,0,0,6,&"camera_overlay.shutter_border",U.RIM))
    _shutter.add_theme_stylebox_override("hover", U.plate(&"camera_overlay.shutter_hover",U.R_FRAME,0,0,6,&"camera_overlay.shutter_border",U.RIM))
    _shutter.add_theme_stylebox_override("pressed", U.plate(&"camera_overlay.shutter_pressed",U.R_FRAME,0,0,6,&"camera_overlay.shutter_border",U.RIM))
    var tools := U.sheet(bottom, GLASS, U.R_FRAME, U.SNUG, U.SNUG)
    tools.size_flags_vertical = U.MID
    tools.custom_minimum_size.x = 268
    var actions := U.row(tools, U.XS)
    _wave = U.button(actions, "Wave", _pose, U.CLEAR, U.WHITE, "heart", U.ACTION, U.LG, U.R_GROUP, U.SMALL)
    _wave.name = "Wave"
    _hide = U.button(actions, "Hide me", _visibility, U.CLEAR, U.WHITE, "eye", U.ACTION, U.LG, U.R_GROUP, U.SMALL)
    _hide.name = "HidePlayer"
    U.stretch(_wave)
    U.stretch(_hide)
    var tips := U.sheet(overlay, GLASS, U.R_CARD, U.LG, U.SNUG)
    tips.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var legend := U.row(tips, U.GAP)
    for entry in [["Drag", "Pan"], ["Right drag", "Orbit"], ["Wheel", "Zoom"], ["Space", "Take photo"]]:
        U.key(legend, entry[0])
        U.txt(legend, entry[1], U.SMALL, U.WHITE)
    U.anchor(tips, Control.PRESET_CENTER_BOTTOM, Vector2.ZERO, Vector2(0, -21))
    _lens = -2
    _reflect()
    set_process(true)


func leave() -> void:
    if _saved.is_empty():
        return
    _panning = false
    stage.free_cam = false
    stage.orbit = _saved.orbit
    stage.pitch = _saved.pitch
    stage.zoom = _saved.zoom
    stage.camera.h_offset = _saved.h
    stage.camera.v_offset = _saved.v
    stage.player.visible = _saved.visible
    stage.player_action = ""
    _saved.clear()
    _lens_buttons.clear()
    set_process(saving)


func _toggle_grid() -> void:
    _guides.visible = not _guides.visible
    _highlight(_grid, _guides.visible, "grid")


func _reset() -> void:
    stage.orbit = _saved.orbit
    stage.pitch = _saved.pitch
    var walking_distance: float = stage.clamp_zoom(_saved.zoom,stage.WALKING_CAMERA)
    stage.zoom = stage.clamp_zoom(walking_distance,stage.SNAPSHOT_CAMERA)
    _pan = Vector2.ZERO


func _visibility() -> void:
    stage.player.visible = not stage.player.visible
    if not stage.player.visible:
        stage.player_action = ""
    _reflect()


func _pose() -> void:
    var poses := ["", "wave", "joy", "thinking", "sleepy"]
    stage.player_action = poses[(poses.find(stage.player_action)+1)%poses.size()]
    _reflect()


func _reflect() -> void:
    _wave.disabled = not stage.player.visible or not stage.sit.is_empty()
    _wave.tooltip_text = "Stand up to pose" if stage.sit else "Cycle through poses for the camera"
    _wave.text = {"":"Wave", "wave":"Wave", "joy":"Joy", "thinking":"Thinking", "sleepy":"Sleepy"}.get(stage.player_action, "Pose")
    _hide.text = "Hide me" if stage.player.visible else "Show me"
    _highlight(_hide, not stage.player.visible, "eye")
    _highlight(_wave, not stage.player_action.is_empty(), "heart")


func _set_lens(index: int) -> void:
    stage.zoom = _distances[index]
    _mark_lens(index)


func _mark_lens(index: int) -> void:
    if _lens == index: return
    _lens = index
    for i in _lens_buttons.size():
        _highlight(_lens_buttons[i], i == index)


func _highlight(button: Button, on: bool, icon: String = "") -> void:
    var text := &"camera_overlay.tool_selected_text" if on else &"camera_overlay.tool_text"
    var resting := GLASS if button == _grid else U.CLEAR
    var radius := roundi(button.custom_minimum_size.y * .5)
    var pad := 12 if button == _hide or button == _wave else 0
    button.add_theme_stylebox_override("normal", U.plate(&"camera_overlay.tool_selected" if on else resting, radius, pad))
    button.add_theme_stylebox_override("hover", U.plate(&"camera_overlay.tool_selected_hover" if on else &"camera_overlay.tool_hover", radius, pad))
    for state in [&"font_color", &"font_focus_color", &"font_hover_color"]:
        U.font_color(button,text,state)
    if icon:
        U.glyph_icon(button,icon,text)


func _input(event: InputEvent) -> void:
    if _saved.is_empty() or app.busy:
        return
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G and not event.ctrl_pressed:
        _toggle_grid()
        app.consume()
    elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        if _panning:
            _panning = false
            app.consume()
    elif event is InputEventMouseMotion and _panning:
        if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
            _panning = false
            return
        var height := get_viewport().get_visible_rect().size.y
        var span: float = 2. * stage.distance * tan(deg_to_rad(stage.camera.fov * .5))
        _pan += Vector2(-event.relative.x, event.relative.y) * (_pan_speed * span / maxf(height, 1.))
        app.consume()


func _unhandled_input(event: InputEvent) -> void:
    if _saved.is_empty() or app.busy:
        return
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            _panning = true
            app.consume()
        elif event.button_index == MOUSE_BUTTON_MIDDLE:
            _reset()
            app.consume()


func _process(dt: float) -> void:
    if _writer and not _writer.is_alive():
        var result: int = _writer.wait_to_finish()
        _writer = null
        _finish(result)
    if _saved.is_empty():
        return
    var zoom: float = stage.clamp_zoom(stage.zoom,stage.SNAPSHOT_CAMERA)
    var index := _lens
    if index < 0 or not is_equal_approx(zoom,_distances[index]):
        index = -1
        for i in _distances.size():
            if is_equal_approx(zoom,_distances[i]):
                index = i
                break
    _mark_lens(index)
    if _wave.disabled != (not stage.player.visible or not stage.sit.is_empty()):
        _reflect()
    if stage.player_action in stage.Actor.PHOTO_POSES:
        # Face the lens just for the portrait, without changing saved heading.
        var ray: Vector3 = stage.camera.get_camera_transform().origin - stage.player.position
        stage.player.rotation.y = atan2(ray.x, ray.z)
    # Keep the shifted lens above the island at the lowest permitted pitch.
    var limit := minf(4., maxf(.1, stage.camera.position.y - .46))
    _pan = _pan.clamp(Vector2(-6., -limit), Vector2(6., 4.))
    var blend := 1. - exp(-_pan_response * dt)
    stage.camera.h_offset = lerpf(stage.camera.h_offset, _pan.x, blend)
    stage.camera.v_offset = maxf(-limit, lerpf(stage.camera.v_offset, _pan.y, blend))


func snapshot() -> void:
    if saving or app.mode != "camera" or _saved.is_empty() or app.busy:
        return
    saving = true
    _shutter.disabled = true
    app.sound.cue("camera")
    var startup_visible: bool = is_instance_valid(app.startup) and app.startup.visible
    if startup_visible:
        app.startup.visible = false
    var desktop: CanvasLayer = app.monitors.controls
    var desktop_visible := desktop.visible
    desktop.hide()
    app.ui.visible = false
    await RenderingServer.frame_post_draw
    var image := get_viewport().get_texture().get_image()
    app.ui.visible = true
    desktop.visible = desktop_visible
    if startup_visible and is_instance_valid(app.startup):
        app.startup.visible = true
    if app.mode == "camera":
        var flash := ColorRect.new()
        U.bind_color(flash,^"color",U.config_color("photo.camera","flash_color",&"camera_overlay.flash"))
        flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
        app.ui.overlay.add_child(flash)
        U.fill(flash)
        var fade := flash.create_tween()
        fade.tween_property(flash, "modulate:a", 0., Config.number("photo.camera","flash_seconds",.18,0.,2.))
        fade.tween_callback(flash.queue_free)
    if image == null or image.is_empty():
        _finish(ERR_CANT_ACQUIRE_RESOURCE)
        return
    var directory: String = app.db.root.path_join("Snapshots")
    var status := DirAccess.make_dir_recursive_absolute(directory)
    if status != OK:
        _finish(status)
        return
    var timestamp := Time.get_datetime_string_from_system(false, true).replace(":", ".")
    var base := directory.path_join("Puffin Bay " + timestamp)
    _file = base + ".png"
    var index := 1
    while FileAccess.file_exists(_file):
        index += 1
        _file = "%s (%d).png" % [base, index]
    # A single private image can be encoded off the game thread. Import and
    # all changes to the live island happen back on the main thread.
    _writer = Thread.new()
    if _writer.start(_write.bind(image, _file)) != OK:
        _writer = null
        _finish(_write(image, _file))


static func _write(image: Image, destination: String) -> int:
    return image.save_png(destination)


func _finish(result: int) -> void:
    saving = false
    if is_instance_valid(_shutter):
        _shutter.disabled = false
    if result == OK:
        last_file = _file
        app.service.queue_import(PackedStringArray([_file]), "bag")
    else:
        app.toast("Couldn’t save your photo. " + error_string(result), "help")
    _file = ""
    set_process(not _saved.is_empty())


func _exit_tree() -> void:
    if _writer:
        _writer.wait_to_finish()

