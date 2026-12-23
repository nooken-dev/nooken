extends Node
## The normal orbit controller still owns the follow camera and collision.
## Pan in the camera plane so moving the frame never moves the character.
const U = preload("res://ui/paint.gd")
const Config = preload("res://config/game_config.gd")
const LENSES := [17.35, 10.72, 5.36, 3.57]
var app
var stage
var saving := false
var last_file := ""
var _saved := {}
var _writer: Thread
var _restore_capture := Callable()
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
    var frame := U.layer(overlay)
    frame.name = "Viewfinder"
    frame.anchor_left = .08
    frame.anchor_top = .11
    frame.anchor_right = .92
    frame.anchor_bottom = .84
    _guides = U.layer(frame)
    _guides.name = "Guides"
    _guides.visible = false
    for part in [1., 2.]:
        var x := U.panel(_guides, &"camera_overlay.grid", 0)
        x.anchor_left = part / 3.
        x.anchor_right = x.anchor_left
        x.anchor_bottom = 1.
        x.offset_right = U.px(U.FOCUS)
        var y := U.panel(_guides, &"camera_overlay.grid", 0)
        y.anchor_top = part / 3.
        y.anchor_bottom = y.anchor_top
        y.anchor_right = 1.
        y.offset_bottom = U.px(U.FOCUS)
    for corner in [Control.PRESET_TOP_LEFT, Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_LEFT, Control.PRESET_BOTTOM_RIGHT]:
        var side := U.panel(frame, U.KEYCAP, 0)
        var end := U.panel(frame, U.KEYCAP, 0)
        var place := func() -> void:
            var length := roundf(minf(overlay.size.x, overlay.size.y) * .06)
            U.anchor(side, corner, Vector2(U.px(U.RIM), length))
            U.anchor(end, corner, Vector2(length, U.px(U.RIM)))
        frame.resized.connect(place)
        place.call()
    var top := U.row(overlay, U.MD, BoxContainer.ALIGNMENT_CENTER)
    top.name = "CameraHeader"
    var back := U.button(top, L10n.text("Done"), app.back, U.FACE, U.INK, "close")
    back.tooltip_text = L10n.text("Leave camera    Esc")
    back.name = "LeaveCamera"
    _grid = U.button(top, L10n.text("Show grid"), _toggle_grid, U.FACE, U.INK, "grid")
    _grid.tooltip_text = L10n.text("Rule of thirds    G")
    _grid.name = "PhotoGrid"
    U.round_btn(top, "undo", L10n.text("Reset view    Middle click"), _reset).name = "ResetPhoto"
    U.button(top, L10n.text("Album"), app.open.bind("album"), U.FACE, U.INK, "photos").name = "PhotoAlbum"
    var bottom := U.row(overlay, U.XXL, BoxContainer.ALIGNMENT_CENTER)
    bottom.name = "CameraControls"
    var lens_plate := U.sheet(bottom, U.PAPER, U.R_GROUP, U.SM, U.SM)
    lens_plate.size_flags_vertical = U.MID
    var lenses := U.row(lens_plate, U.SM)
    _lens_buttons.clear()
    for i in LENSES.size():
        var choice := U.button(lenses, _lens_label(i), _set_lens.bind(i))
        choice.name = "Lens" + str(i)
        U.stretch(choice)
        _lens_buttons.append(choice)
    _shutter = U.round_btn(bottom, "camera", L10n.text("Take photo    Space"), snapshot, U.SHUTTER, U.ACTIVE, U.ACTIVE_INK)
    _shutter.name = "Shutter"
    _shutter.disabled = saving
    U.icon_width(_shutter, U.ICON_FEATURE)
    U.style_shortcut(_shutter, true, U.SHUTTER)
    for state in ["normal", "hover", "pressed", "hover_pressed"]:
        var paint := _shutter.get_theme_stylebox(state)
        var role: String = "pressed" if state == "hover_pressed" else state
        U.bind_color(paint, ^"bg_color", StringName("camera_overlay.shutter_" + role))
        U.bind_color(paint, ^"border_color", &"camera_overlay.shutter_border", "border")
    var tools := U.sheet(bottom, U.PAPER, U.R_GROUP, U.SM, U.SM)
    tools.size_flags_vertical = U.MID
    var actions := U.row(tools, U.SM)
    _wave = U.button(actions, L10n.text("Wave"), _pose, U.FACE, U.INK, "heart")
    _wave.name = "Wave"
    _hide = U.button(actions, L10n.text("Hide me"), _visibility, U.FACE, U.INK, "eye")
    _hide.name = "HidePlayer"
    U.stretch(_wave)
    U.stretch(_hide)
    # Keep the shutter on the optical axis as a pose name or lens value changes.
    var balance := func() -> void:
        var width := maxf(lens_plate.get_minimum_size().x, tools.get_minimum_size().x)
        lens_plate.custom_minimum_size.x = width
        tools.custom_minimum_size.x = width
    lenses.minimum_size_changed.connect(balance)
    actions.minimum_size_changed.connect(balance)
    balance.call()
    _place_row(top, false)
    _place_row(bottom, true)
    _lens = -2
    _reflect()
    set_process(true)


func _place_row(row: HBoxContainer, lower: bool) -> void:
    var overlay: Control = row.get_parent()
    var place := func() -> void:
        var margin: float = app.ui.EDGE_MARGIN
        row.size = row.get_combined_minimum_size()
        var fit := minf(1., (overlay.size.x - 2. * margin) / maxf(1., row.size.x))
        row.scale = Vector2.ONE * fit
        var x := (overlay.size.x - row.size.x * fit) * .5
        var y := overlay.size.y - margin - row.size.y * fit if lower else margin
        row.position = Vector2(x, y).round()
    row.minimum_size_changed.connect(place)
    overlay.resized.connect(place)
    row.tree_exiting.connect(overlay.resized.disconnect.bind(place), CONNECT_ONE_SHOT)
    place.call()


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
    _grid.text = L10n.text("Hide grid") if _guides.visible else L10n.text("Show grid")


func _reset() -> void:
    if is_instance_valid(_guides) and _guides.visible: _toggle_grid()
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
    _wave.tooltip_text = L10n.text("Stand up to pose") if stage.sit else L10n.text("Cycle through poses for the camera")
    _wave.text = {"":"Wave", "wave":"Wave", "joy":"Joy", "thinking":"Thinking", "sleepy":"Sleepy"}.get(stage.player_action, "Pose")
    _hide.text = L10n.text("Hide me") if stage.player.visible else L10n.text("Show me")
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
    U.set_choice(button, on, false)
    var text := &"camera_overlay.tool_selected_text" if on else &"camera_overlay.tool_text"
    if on: U.bind_color(button.get_theme_stylebox("normal"), ^"bg_color", &"camera_overlay.tool_selected")
    U.bind_color(button.get_theme_stylebox("hover"), ^"bg_color",
        &"camera_overlay.tool_selected_hover" if on else &"camera_overlay.tool_hover")
    for state in [&"font_color", &"font_focus_color", &"font_hover_color"]:
        U.font_color(button, text, state)
    if icon: U.glyph_icon(button, icon, text)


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
    # Wayland keeps notifications above the workspace on a separate canvas.
    var notices: Control = app.ui.notices
    var notices_visible := notices.visible
    notices.hide()
    desktop.hide()
    app.ui.visible = false
    _restore_capture = func():
        app.ui.visible = true
        desktop.visible = desktop_visible
        notices.visible = notices_visible
        if startup_visible and is_instance_valid(app.startup): app.startup.visible = true
    await RenderingServer.frame_post_draw
    if not _restore_capture.is_valid(): return
    var image := get_viewport().get_texture().get_image()
    _restore_capture.call()
    _restore_capture = Callable()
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
        app.toast(L10n.text("Couldn’t save your photo. ") + error_string(result), "help")
    _file = ""
    set_process(not _saved.is_empty())


func stop() -> void:
    leave()
    if _restore_capture.is_valid():
        _restore_capture.call()
        _restore_capture = Callable()
        saving = false
    if _writer:
        var status: int = _writer.wait_to_finish()
        _writer = null
        _finish(status)
    set_process(false)


func _exit_tree() -> void:
    if _writer:
        _writer.wait_to_finish()

