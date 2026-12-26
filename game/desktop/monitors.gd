extends Node3D
## The screens belong to this game session. The only reference to a Windows
## window is in feeds, never in the island save or in a mesh's metadata.
const Surface = preload("res://desktop/monitor_surface.gd")
const Lens = preload("res://desktop/monitor_camera.gd")
const Controls = preload("res://desktop/monitor_controls.gd")
const FlatWindow = preload("res://desktop/flat_window.gd")
const Spatial = preload("res://desktop/spatial_gesture.gd")
const PanelTransition = preload("res://desktop/panel_transition.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Config = preload("res://config/game_config.gd")
const NATIVE_CAPTURE_SLOTS := 10
enum Mode { WALK, PICK, USE, EDIT }
signal mode_changed

var app
var feeds
var screens: Dictionary[int, Surface] = {}
var selected := -1
var mode := Mode.WALK
var lens := Lens.new()
var controls := Controls.new()
var flat := FlatWindow.new()
var workspace
var mac_desktop
var spatial := Spatial.new()
var panel_transition := PanelTransition.new()
var layout := preload("res://desktop/monitor_layout.gd").new()
var close_up := true

# The public island trial has no desktop seat. No input state is simulated there.
var _client_input = ClassDB.instantiate(&"NookenAppInput") if ClassDB.class_exists(&"NookenAppInput") else null
var _keyboard: bool:
    get: return _client_input != null and _client_input.keyboard()
var _pending_focus: bool:
    get: return _client_input != null and _client_input.pending()
var _settings_screen := ""
var _held: int:
    get: return _client_input.held() if _client_input else 0
var _last_pixel: Vector2i:
    get: return _client_input.pixel() if _client_input else Vector2i.ZERO
var _mac_hover := -1
var _picker
var _saved := {}
var _spatial_equipment: Callable
var _spatial_view := false
var _pending_case: Surface
var _host_check := 0.

func setup(controller, service) -> void:
    app = controller
    feeds = service
    layout.desk = self
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    add_child(lens)
    lens.setup(app.stage, func(): return app.db.settings.get("hud_animation"))
    add_child(controls)
    controls.setup(self)
    controls.add_child(flat)
    if "nested" in feeds and feeds.nested:
        workspace = preload("res://desktop/workspace.gd").new()
        controls.add_child(workspace)
        workspace.setup(self)
    flat.setup(self)
    controls.add_child(panel_transition)
    add_child(spatial)
    spatial.setup(self)
    get_viewport().size_changed.connect(_resize)
    get_window().focus_exited.connect(_focus_out)
    get_window().focus_entered.connect(_focus_in)
    app.screen_change.connect(_changed)
    set_process(false)

func shutdown() -> void:
    # A normal quit goes through leave() before the scene exits. Do not
    # resume the radio, video decoder or PiP on the way out.
    app.work_focus.shutdown()
    leave()
    set_process(false)
    for id in screens.keys():
        remove_screen(id)

func _changed(before: String, after: String) -> void:
    if before == "app_library" and layout.pending >= 0:
        layout.cancel()
    if OS.get_name() == "macOS":
        if after == "settings" and mode == Mode.USE:
            _settings_screen = feeds.info(selected).get("token","")
        elif not after and _settings_screen:
            var restore := _settings_screen
            _settings_screen = ""
            if screens.has(selected) and feeds.info(selected).get("token") == restore:
                focus_screen.call_deferred(selected,close_up)
    if after:
        if workspace: workspace.palette.dismiss(false)
        var travel: bool = after in app.work_focus.TRAVEL_PANELS
        if workspace and (mode==Mode.USE and (after=="quick_find" or travel) or travel and workspace.showing):
            _blur()
        else:
            leave(after in app.work_focus.DESKTOP_PANELS, after == "app_library" and mode == Mode.PICK)
    elif mode==Mode.USE and before in app.work_focus.TRAVEL_PANELS:
        restore_launcher_input()
    elif workspace and app.work_focus.active: workspace.check_focus.call_deferred()
    if workspace: workspace.refresh_dock()

func is_focused() -> bool:
    return mode != Mode.WALK

func app_has_keyboard() -> bool:
    return mode == Mode.USE and _keyboard and feeds.active == selected

func focus_client(id: int, starting := false, resizing := false) -> bool:
    if not _client_input.request(starting, resizing): return false
    var accepted: bool = feeds.focus(id)
    _client_input.focused(accepted)
    return accepted

func restore_launcher_input() -> void:
    focus_client(selected, feeds.info(selected).get("state") == "starting", flat.resizing())

func remember_client(token: String) -> void:
    if _client_input: _client_input.remember(token)

func client_key_down(code: int) -> bool:
    return _client_input != null and _client_input.key_down(code)

func has_client_keys() -> bool:
    return _client_input != null and _client_input.any_key()

func cancel_workspace_input() -> bool:
    return workspace.dock.dismiss() or workspace.cancel_preview() or (flat.visible and flat.cancel())

func back_from_app() -> void:
    if workspace and workspace.fullscreen_id >= 0:
        workspace.toggle_fullscreen(workspace.fullscreen_id)
    elif workspace and workspace.zoomed >= 0 and not workspace.compact_agent(workspace.zoomed):
        workspace.zoom(workspace.zoomed)
    else:
        _return_to_island()

func island_window_rects() -> Array[Rect2]:
    var rects: Array[Rect2] = []
    if workspace: rects = workspace.window_rects()
    elif flat.is_visible_in_tree(): rects.append(flat.viewport_bounds())
    var media = app.modules.get("media")
    if media:
        var picture: Window = media.pip_window
        if is_instance_valid(picture) and picture.visible and picture.is_embedded():
            rects.append(Rect2(picture.position, picture.size))
    if not rects.is_empty() and workspace and workspace.dock.bar.is_visible_in_tree():
        rects.append(workspace.dock.bar.get_global_rect())
    return rects

func _focus_out() -> void:
    if workspace: workspace.keys.reset()
    # Release held keys immediately. A slot may be reused while the game's
    # outer window is inactive, so restore only its exact live client token.
    var token := ""
    if (workspace or OS.get_name() == "macOS") and mode == Mode.USE and (_keyboard or _pending_focus):
        token = feeds.info(selected).get("token","")
    if panel_transition.returning(): panel_transition.complete()
    _blur()
    remember_client(token)

func _focus_in() -> void:
    if not _client_input: return
    if mode != Mode.USE or app.mode:
        remember_client("")
        return
    var info: Dictionary = feeds.info(selected)
    var available: bool = not info.get("minimized", false)
    if workspace:
        available = available and not workspace.palette.visible and not workspace.hidden(selected) and workspace.belongs(info, workspace.computer)
    if _client_input.restore(info.get("token", ""), available):
        focus_client(selected, info.get("state") == "starting", flat.resizing())

func _blur(keep_transition := false) -> void:
    if not keep_transition: panel_transition.finish()
    spatial.clear()
    if workspace:
        feeds.cursor.leave()
        workspace.cancel_preview()
        workspace.dock.dismiss()
    flat.cancel()
    if _client_input and _client_input.blur():
        feeds.blur()
    lens.hold(false)

func wearing_visor() -> bool:
    return _spatial_view

func spatial_available() -> bool:
    return _spatial_equipment.is_valid()

func set_spatial_equipment(equip: Callable) -> void:
    _spatial_equipment = equip
    if not spatial_available() and _spatial_view:
        set_spatial_view(false)
    else:
        _refresh_spatial_controls()
    if workspace: workspace.refresh_dock()

func request_spatial_view(equipped: bool, save_now := true) -> bool:
    return spatial_available() and _spatial_equipment.call(equipped, save_now)

func _refresh_spatial_controls() -> void:
    controls.refresh_spatial()
    flat.refresh_spatial_button()
    if workspace:
        for view in workspace.views.values(): view.refresh_spatial_button()

func assigned(id: int) -> bool:
    if not screens.has(id): return false
    return _assigned(id, feeds.info(id))

func _assigned(id: int, info: Dictionary) -> bool:
    if info.get("suspended",false) or app.companions.has_app(id): return false
    if workspace:
        return workspace.pages.number(id) == workspace.pages.current() and workspace.belongs(info,workspace.computer)
    return info.get("state","") in ["live","starting","paused","minimized"]

# A reusable compositor slot has no world presence until an app occupies
# it or the user explicitly previews a new neighbour.
func _in_world(screen: Surface, info: Dictionary) -> bool:
    if workspace and app.work_focus.active: return false
    # A board or display showing the window is its one place in the world.
    if screen.hosted: return false
    if not (wearing_visor() or screen.dropped) or screen.area != app.db.area or flat.visible or app.stage.flight.active:
        return false
    if workspace and workspace.showing: return false
    if screen.preview: return mode in [Mode.EDIT, Mode.PICK]
    return _assigned(screen.id, info)

func refresh_surfaces() -> void:
    for screen: Surface in screens.values():
        screen.visible = _in_world(screen, feeds.info(screen.id))
        if screen.visible and mode == Mode.WALK: screen.project_view(app.stage.camera, false)

## True when any screen can stand in the world: with the headset on, or one dropped in.
func in_world() -> bool:
    if wearing_visor(): return true
    for screen: Surface in screens.values():
        if screen.dropped and not screen.hosted: return true
    return false

## Drop a window into the world without the headset: it stands on the
## ground under `point` (else in front of the player), facing the camera,
## and comes back there whenever its app is open. Returns false if it can't.
func drop_in_world(id: int, point := Vector2.INF) -> bool:
    if not screens.has(id) or not app.stage.player or not Apps.running(feeds.info(id)): return false
    var screen := screens[id]
    layout.remember_view(id)
    layout.bring(id, false)
    var spot = _ground(point)
    if spot != null:
        var pose := screen.global_transform
        var yaw: Vector3 = app.stage.camera.global_position - spot
        yaw.y = 0.
        var axes := Basis.looking_at(-yaw.normalized()) if yaw.length() > .01 else layout.facing()
        var extent: Vector2 = (screen.aperture * .5 + Vector2.ONE * Surface.RIM) * pose.basis.get_scale().x
        var lift: float = Config.number("desktop.spatial", "dropped_lift_m", .35, 0., 3.)
        screen.global_transform = Transform3D(axes.scaled(pose.basis.get_scale()), spot + Vector3.UP * (lift + extent.y))
    screen.area = app.db.area
    screen.dropped = true
    screen.hosted = ""
    screen.placed = true
    screen.recalled_at = Vector3.INF
    if workspace: workspace.places.save_screen(id)
    if is_focused() or (workspace and workspace.showing): leave()
    refresh_surfaces()
    return true

## The ground under a screen point within reach, or null.
func _ground(point: Vector2) -> Variant:
    var camera: Camera3D = app.stage.camera
    if not camera or not point.is_finite(): return null
    var origin := camera.project_ray_origin(point)
    var toward := camera.project_ray_normal(point)
    var foot: Vector3 = app.stage.player.global_position
    var hit = Plane(Vector3.UP, foot.y).intersects_ray(origin, toward)
    if hit == null: return null
    var reach: float = Config.number("desktop.spatial", "drop_reach_m", 14., 2., 60.)
    var flat := Vector2(hit.x - foot.x, hit.z - foot.z)
    if flat.length() > reach: flat = flat.normalized() * reach
    var at := Vector2(foot.x, foot.z) + flat
    var height: float = app.stage.altitude(at) if app.stage.has_method("altitude") else foot.y
    return Vector3(at.x, height, at.y)

## island.screen_drop took something: a window shown on a plugin screen
## leaves the world (it moves there), and one lifted off a plugin screen
## comes back as a standing screen.
func screen_dropped(what: Dictionary, reply: Dictionary) -> void:
    var id := int(what.get("window", reply.get("window", -1)))
    if not screens.has(id): return
    if what.has("window"):
        screens[id].hosted = str(reply.get("name", reply.get("title", "A screen")))
        if selected == id and mode == Mode.WALK: spatial.clear()
    elif what.has("lift"):
        screens[id].hosted = ""
    refresh_surfaces()

## Which windows plugin screens show now, so a window cleared or replaced
## on a board comes back to where it stood.
func _check_hosts() -> void:
    if not app.has_method("screen_drop"): return
    for screen: Surface in screens.values():
        var reply: Dictionary = app.screen_drop(Vector2.INF, {"showing": screen.id}, false)
        screen.hosted = str(reply.get("title", "")) if reply and not reply.has("error") else ""

func set_spatial_view(equipped: bool) -> void:
    if _spatial_view == equipped or (equipped and not spatial_available()): return
    _spatial_view = equipped
    spatial.clear()
    if not wearing_visor(): app.stage.screen_view.clear()
    if not wearing_visor() and (mode in [Mode.EDIT, Mode.PICK] or (mode == Mode.USE and not close_up)):
        leave()
    refresh_surfaces()
    if wearing_visor() and mode == Mode.WALK:
        var fresh := screens.values().filter(func(s): return s.visible and not s.placed)
        if fresh: lens.frame_walk(fresh,false)
    _refresh_spatial_controls()

func show_in_world(id: int) -> bool:
    if not spatial_available() or not screens.has(id): return false
    layout.remember_view(id)
    if not wearing_visor() and not request_spatial_view(true): return false
    selected = id
    leave()
    layout.bring(id)
    refresh_surfaces()
    return true

func _restore_screen() -> void:
    panel_transition.finish()
    if workspace: workspace.hide_views()
    flat.clear()
    spatial.clear()

func _enter(next: Mode, id: int, refresh_dock := true) -> void:
    var animate_hud: bool = next == Mode.USE and not app.mode
    if workspace and next != Mode.USE: workspace.set_focus(false)
    _restore_screen()
    if app.mode:
        app.close_all()
    _blur()
    app.carry.cancel()
    app.moving_view = false
    app.stage.footpath.cancel()
    app.stage.velocity = Vector2.ZERO
    app.stage.interest = ""
    app.ui.set_play_visible(false, animate_hud)
    selected = id
    mode = next
    mode_changed.emit()
    refresh_surfaces()
    controls.clear()
    # A flat workspace refreshes after setting showing. Until then its
    # transition looks like a spatial app focus and would hide the dock.
    if workspace and refresh_dock: workspace.refresh_dock()

func _save_edits() -> void:
    if mode != Mode.EDIT: return
    spatial.cancel()
    var changed := false
    for id: int in _saved:
        if not assigned(id): continue
        var screen := screens[id]
        var before: Array = _saved[id]
        if screen.area != before[0] or not screen.global_transform.is_equal_approx(before[1]) \
            or screen.frame != before[4] or screen.stretch_content != before[5]:
            screen.placed = true
            screen.recalled_at = app.stage.camera.global_position
            if workspace and workspace.places.save_screen(id,false): changed = true
    if changed: app.db.remember(true)

func leave(keep_focus := false, keep_add := false) -> void:
    var desktop_was_visible: bool = workspace and workspace.showing
    if workspace and not keep_focus: workspace.set_focus(false)
    _save_edits()
    if not keep_add: layout.cancel()
    if mode == Mode.EDIT and _saved and not keep_add and wearing_visor():
        var frames := screens.values().filter(func(s): return s.visible and assigned(s.id))
        if frames: lens.frame_walk(frames)
    _restore_screen()
    controls.clear()
    if not is_focused() and not desktop_was_visible:
        return
    _blur()
    var was_using_app := mode == Mode.USE or desktop_was_visible
    mode = Mode.WALK
    mode_changed.emit()
    refresh_surfaces()
    if workspace: workspace.refresh_dock()
    lens.restore()
    var show_hud: bool = not app.mode and not app.work_focus.active
    app.ui.set_play_visible(show_hud, show_hud and was_using_app)
    _saved.clear()

func _resize() -> void:
    panel_transition.complete()
    spatial.clear()
    if workspace: workspace.reflow()
    if mode == Mode.PICK and screens[selected].visible:
        lens.frame_screen(screens[selected], controls.SIDEBAR, false)
    elif mode == Mode.USE and close_up and not workspace:
        flat.refit()
    elif mode == Mode.EDIT:
        lens.frame_group(screens, false)

func _process(dt: float) -> void:
    if workspace: workspace.poll()
    _host_check -= dt
    if _host_check <= 0.:
        _host_check = Config.number("desktop.spatial", "host_check_seconds", .5, .1, 5.)
        _check_hosts()
    var camera := get_viewport().get_camera_3d()
    for screen: Surface in screens.values():
        if workspace and workspace.native_windows.pictures.has(screen.id): continue
        var info: Dictionary = feeds.info(screen.id)
        if app.companions.has_app(screen.id):
            screen.visible = false
            screen.present(info, feeds.texture(screen.id))
            app.companions.update_app(screen.id, screen, info)
            continue
        # Even a screen in another room can own the last frame. Keep the slot
        # available for the picker and spatial placement after its app exits.
        if workspace and info.get("state") == "closed" and not screen.preview and (screen.id != selected or not is_focused()):
            if screen.visible: screen.hide()
            if screen.state != "closed":
                screen.present(info, null)
                workspace.update_view(screen.id, screen, info)
            continue
        screen.visible = _in_world(screen, info)
        if screen.visible and camera: screen.project_view(camera, mode == Mode.EDIT or mode == Mode.PICK)
        var here: bool = screen.area == app.db.area or (workspace and workspace.showing)
        if not here and mode not in [Mode.PICK, Mode.EDIT]:
            if screen.id == selected and is_focused():
                leave()
            continue
        var before := screen.pixels
        screen.present(info, feeds.texture(screen.id) if info else null)
        if workspace: workspace.update_view(screen.id,screen,info)
        if screen.id != selected or not is_focused():
            continue
        if before != screen.pixels and mode == Mode.PICK:
            _resize()
        if mode == Mode.USE:
            if close_up and not workspace:
                flat.refresh(screen, info)
            if _pending_focus and screen.state == "live" and not flat.resizing():
                focus_client(selected)
            elif (_keyboard and feeds.active != selected) or screen.state not in ["starting", "live"]:
                _blur()
        controls.tick(dt, info, _keyboard)

func prepare_screens() -> void:
    if not screens.is_empty():
        return
    for i in 3:
        add_screen()
    selected = 0

func start_mac_desktop() -> void:
    mac_desktop = preload("res://desktop/mac_desktop.gd").new()
    add_child(mac_desktop)
    mac_desktop.setup(self)

func open_desktop() -> void:
    if workspace:
        workspace.pick(workspace.computer)
        return
    prepare_screens()
    if not screens.has(selected) or screens[selected].area != app.db.area:
        var present := _local_ids()
        if present.is_empty():
            arrange()
            present = _local_ids()
            if present.is_empty():
                var slot := layout.free_slot()
                if slot < 0: return
                screens[slot].area = app.db.area
                present.append(slot)
        selected = present[0]
    pick_window(selected)

func open_mac(kind: String, url: String = "") -> void:
    if mac_desktop and not mac_desktop.projecting:
        mac_desktop.open(kind,url)
        return
    prepare_screens()
    var free := -1
    for id in _local_ids():
        var current: Dictionary = feeds.info(id)
        if not current or current.get("state") in ["closed","error"]:
            if free < 0: free = id
        elif current.get("kind") == kind and not url:
            focus_screen(id)
            return
    if free < 0: free = add_screen()
    if free < 0:
        open_desktop()
        controls.warning("Disconnect a screen to make room for this app.")
        return
    pick_window(free)
    controls._launch(kind,kind.capitalize(),url)

# A shortcut resumes a running app or finds a free screen. A new app should
# never displace an existing workspace without the user choosing a slot.
func open_linux(kind: String, computer := "") -> void:
    if workspace: workspace.launch(kind,computer)

func cycle_app(direction: int) -> void:
    var order: Array[int] = []
    if workspace: order = workspace.dock.window_order()
    if order.is_empty():
        var ids: Array[int] = workspace.pages.members() if workspace else _local_ids()
        order = ids.filter(func(id: int) -> bool: return feeds.info(id).get("state") == "live")
    var target: int = ClassDB.class_call_static(&"NookenDesktopCommands", &"cycle", order, selected, direction)
    if target < 0:
        open_desktop()
        return
    focus_screen(target)

func _local_ids() -> Array[int]:
    var ids: Array[int] = []
    for screen: Surface in screens.values():
        if screen.area == app.db.area:
            ids.append(screen.id)
    ids.sort()
    return ids

func _default_pose(index: int) -> Transform3D:
    return layout.initial(index)

func can_allocate_screen() -> bool:
    return workspace != null or screens.size() < NATIVE_CAPTURE_SLOTS

func add_screen() -> int:
    if not can_allocate_screen(): return -1
    var id := 0
    while screens.has(id): id += 1
    var screen := Surface.new()
    screen.hide()
    add_child(screen)
    screen.setup(id, app.db.area, controls.window_icon)
    screen.case_deferred.connect(_defer_case)
    screen.global_transform = _default_pose(id)
    screens[id] = screen
    selected = id
    set_process(true)
    return id

# Coalesce a hidden window's resize stream, but never leave a group of
# expensive mesh builds for the first frame with the visor on.
func _defer_case(screen: Surface) -> void:
    if is_instance_valid(_pending_case) and _pending_case != screen:
        _pending_case.finish_case()
    _pending_case = screen

func remove_screen(id: int) -> void:
    if not screens.has(id):
        return
    if id == selected:
        leave()
    if feeds.info(id):
        feeds.release(id)
    var screen := screens[id]
    if workspace: workspace.forget(id)
    else: flat.forget(id)
    screens.erase(id)
    screen.present({}, null)
    screen.queue_free()
    if screens.is_empty():
        selected = -1
        set_process(workspace != null and workspace.has_windows())
    if workspace: workspace.refresh_dock()

func arrange() -> void:
    layout.cancel()
    layout.gather()
    refresh_surfaces()
    if mode == Mode.EDIT:
        lens.frame_group(screens)
        controls.edit_status()

func pick_window(id: int) -> void:
    if not screens.has(id):
        return
    if not app.allow_host_apps():
        return
    var info: Dictionary = feeds.info(id)
    if workspace and info.get("state") in ["starting","live"] and not workspace.belongs(info,workspace.computer):
        if not workspace.select_computer(info.get("computer","")): return
    layout.remember_view(id)
    _save_edits()
    if layout.pending != id: layout.cancel()
    _enter(Mode.PICK, id)
    if screens[id].visible: lens.frame_screen(screens[id], controls.SIDEBAR)
    else: lens.restore()
    var ids: Array[int] = []
    if workspace:
        ids = workspace.ids(workspace.computer)
    else:
        for slot in _local_ids():
            if assigned(slot): ids.append(slot)
    if id not in ids: ids.append(id)
    ids.sort()
    controls.picker(ids, feeds.info(id))

func bind_window(id: int, token: String, take_focus := true) -> Dictionary:
    if not screens.has(id):
        return {"error":"Screen unavailable."}
    var result: Dictionary = feeds.bind_window(id, token)
    if not result.has("error"):
        if layout.pending == id:
            if workspace:
                workspace.forget(id)
                workspace.pages.bind(id,feeds.info(id).get("computer",""))
                if result.get("float_on_launch",false): workspace.tiles.float_window(id)
            else: flat.forget(id)
            finish_add(id)
            return result
        screens[id].placed = false
        screens[id].recalled_at = Vector3.INF
        screens[id].flat_size = Vector2.ZERO
        screens[id].set_frame(Vector2.ZERO)
        if workspace:
            workspace.forget(id)
            workspace.pages.bind(id,feeds.info(id).get("computer",""))
            if result.get("float_on_launch",false): workspace.tiles.float_window(id)
            workspace.places.bind(id)
        else: flat.forget(id)
        screens[id].present(feeds.info(id), feeds.texture(id))
        if take_focus: focus_screen(id)
    return result

func finish_add(id: int) -> void:
    var target := screens[layout.pending]
    var pose := target.global_transform
    var size := target.aperture
    layout.cancel()
    var screen := screens[id]
    screen.global_transform = pose
    screen.area = app.db.area
    screen.placed = true
    screen.recalled_at = app.stage.camera.global_position
    screen.set_frame(size)
    screen.present(feeds.info(id), feeds.texture(id))
    if workspace:
        workspace.pages.place(id,workspace.pages.current())
        workspace.remember_focus(id)
        workspace.places.save_screen(id)
    selected = id
    edit()

func cancel_picker() -> void:
    if layout.pending >= 0 and assigned(layout.anchor):
        selected = layout.anchor
        layout.cancel()
        edit()
    else:
        leave()

func stop() -> void:
    if workspace:
        workspace.minimize(selected)
        if mode == Mode.PICK: leave()
        return
    _blur()
    feeds.release(selected)
    screens[selected].present({}, null)
    pick_window(selected)

func open_panel(id: int) -> void:
    var duration := PanelTransition.seconds(app.db.settings.get("hud_animation"))
    var start := PackedVector3Array()
    if duration > 0. and screens.has(id) and screens[id].visible:
        start = PanelTransition.project(screens[id], get_viewport().get_camera_3d())
    _focus_screen(id, true, true)
    if not start.is_empty() and mode == Mode.USE and flat.id == id and flat.is_visible_in_tree():
        app.ui.hover("", "", get_viewport().get_mouse_position())
        panel_transition.play(start, flat, duration)

func _return_to_island() -> void:
    var spatial_panel: bool = workspace._panel_view == selected if workspace else flat.centered
    var screen: Surface = screens.get(selected)
    if mode == Mode.USE and flat.visible and spatial_panel and not app.work_focus.active and wearing_visor() \
            and screen and screen.area == app.db.area and assigned(selected):
        var duration := PanelTransition.seconds(app.db.settings.get("hud_animation"))
        if duration > 0.:
            var camera: Camera3D = app.stage.camera
            screen.project_view(camera, false)
            var world := PanelTransition.project(screen, camera)
            if not world.is_empty():
                _blur(true)
                if panel_transition.play(world, flat, duration, leave): return
    leave()

func focus_screen(id: int, near_view := true) -> void:
    _focus_screen(id, near_view, false)

func _focus_screen(id: int, near_view: bool, from_panel: bool) -> void:
    panel_transition.finish()
    if workspace: id = workspace.native_windows.focus_target(id)
    if not screens.has(id):
        return
    var info: Dictionary = feeds.info(id)
    if not info or info.get("state") in ["closed", "error"]:
        pick_window(id)
        return
    if workspace and not workspace.sessions.available(info.get("computer","")): return
    if not wearing_visor() or screens[id].area != app.db.area: near_view = true
    if workspace:
        if near_view:
            workspace.open_view(id, workspace.OpenMode.PANEL if from_panel else workspace.OpenMode.DESK)
            return
        workspace.set_focus(false)
        if workspace.hidden(id): feeds.suspend(id,false)
        if not workspace.belongs(info,workspace.computer) and not workspace.select_computer(info.get("computer","")): return
        workspace.pages.reveal(id)
        workspace.remember_focus(id)
    _enter(Mode.USE, id)
    close_up = near_view
    lens.restore()
    if close_up:
        flat.centered = from_panel
        flat.open(id, screens[id], info)
        refresh_surfaces()
    else:
        controls.focus_bar(info)
    if info.get("state") in ["starting", "live"]:
        focus_client(id, info.state == "starting")

func await_resize() -> void:
    var resume := _keyboard or _pending_focus
    _blur()
    if resume: _client_input.request(false, true)

func point_for(id: int, pixel: Vector2) -> Vector2:
    if workspace and workspace.showing and workspace.views.has(id) and workspace.views[id].visible:
        return workspace.views[id].point_for(pixel)
    if flat.id == id:
        return flat.point_for(pixel)
    return get_viewport().get_camera_3d().unproject_position(screens[id].point_for(pixel))

func ray_at(point: Vector2) -> Dictionary:
    if workspace and workspace.showing: return workspace.hit(point)
    if flat.visible:
        var foreground := flat.hit(point)
        if foreground:
            return foreground
    if not in_world(): return {}
    var camera := get_viewport().get_camera_3d()
    var origin := camera.project_ray_origin(point)
    var direction := camera.project_ray_normal(point)
    if not _picker: _picker = ClassDB.instantiate(&"NookenMonitorPicker")
    _picker.begin(origin, direction, camera.near, camera.far, mode in [Mode.WALK, Mode.EDIT])
    for screen: Surface in screens.values():
        if screen.visible and screen.area == app.db.area:
            screen.consider(_picker)
    var best: Dictionary = _picker.finish()
    if best and not lens.current and not screens[best.id].foreground:
        # The island uses transformed prop bounds instead of physics bodies.
        # An occluding desk or wall must receive the ordinary game click.
        var prop: String = app.stage.pick(point)
        if app.stage.boxes.has(prop):
            var box: Dictionary = app.stage.boxes[prop]
            var inv: Transform3D = box.inv
            if box.box.intersects_segment(inv * origin, inv * (origin + direction * best.distance)) != null:
                return {}
    return best

func hovering(point: Vector2) -> bool:
    var hit := {}
    if in_world() and not app.moving_view and not app.blocks_pointer() and not app.carry.source:
        hit = ray_at(point)
    spatial.hover(hit, point)
    return not hit.is_empty()

# Interactive control events return false so Godot can dispatch them to its
# GUI. The island skips its own shortcuts and unhandled actions while focused.
func handle(event: InputEvent) -> bool:
    if event is InputEventMouseMotion and OS.get_name() == "macOS":
        var previous := _mac_hover
        _mac_hover = -1
        var used := _handle(event)
        if previous >= 0 and previous != _mac_hover:
            feeds._call("leave_pointer",previous)
        return used
    if not workspace or not event is InputEventMouse or not feeds.cursor.enabled:
        return _handle(event)
    var pointer = feeds.cursor
    pointer.claimed = false
    var handled := _handle(event)
    if not pointer.claimed:
        # Godot sends a synthetic release for every wheel step. Wayland
        # has no corresponding button release and the pointer hasn't left.
        if event is InputEventMouseButton and not event.pressed and event.button_index in [4,5,6,7]:
            return handled
        pointer.leave()
        return handled
    # The app owns this motion. Godot would otherwise select the surrounding
    # Control's arrow after our input handler, even for a stationary cursor.
    return true

func _handle(event: InputEvent) -> bool:
    if panel_transition.returning(): return true
    if workspace and workspace._niri_drag and event is InputEventMouse:
        return workspace.strip_input(event)
    if event is InputEventMouse and not _held and not flat._drag and not flat._button_down and not spatial.busy() and (not workspace or not workspace._split):
        if app.ui.removable_drives.routes_pointer(event) or feeds.stats.routes_pointer(event) or (workspace and workspace.dock.accepts(event)):
            flat.hide_edge_actions()
            if workspace: workspace.hide_title()
            return false
    if panel_transition.visible and event is InputEventMouse:
        var hit := panel_transition.client_hit(event.position, _held != 0)
        if hit or _held: _app_input(event, hit, true)
        return true
    if panel_transition.visible and event is InputEventPanGesture:
        if OS.get_name() in ["macOS", "Linux"] and _keyboard and not _held:
            var hit := panel_transition.client_hit(event.position)
            if hit: feeds.scroll(selected, event, hit.pixel, event.delta)
        return true
    if mode == Mode.WALK:
        if spatial.busy():
            return spatial.handle(event, {})
        if screens.is_empty() or app.mode or app.moving_view or app.carry.source or app.blocks_pointer():
            return false
        if not in_world(): return _lift(event)
        if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E and not event.ctrl_pressed and not event.alt_pressed:
            var hit := ray_at(get_viewport().get_mouse_position())
            if hit:
                if event.shift_pressed and not hit.get("case",false): focus_screen(hit.id, false)
                else: open_panel(hit.id)
                return true
        elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
            var hit := ray_at(event.position)
            return spatial.handle(event, hit) if hit else _lift(event)
        return false
    if event is InputEventKey:
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if code == KEY_ESCAPE and not (workspace and app_has_keyboard()):
            if event.pressed and not event.echo:
                if flat.visible and flat.cancel():
                    return true
                if mode == Mode.EDIT:
                    reset_edits()
                    _saved.clear()
                if mode == Mode.PICK:
                    cancel_picker()
                    return true
                back_from_app()
            return true
        if mode == Mode.PICK:
            return controls.picker_key(event)
        if mode == Mode.USE:
            # E and Enter can open a screen. Their unmatched releases, and
            # releases after a focus change, must stay out of the new window.
            if _client_input.allows_key(code, event.pressed):
                if feeds.key(selected, event):
                    if event.pressed:
                        _client_input.pressed(code)
                elif event.pressed:
                    controls.warning("This shortcut is unavailable inside the screen.")
            return true
        return false
    # macOS and Linux Wayland report two-finger touchpad scrolling as pan
    # gestures. Never switch focus, move the camera or scroll through the title bar.
    if event is InputEventPanGesture and OS.get_name() in ["macOS", "Linux"]:
        if mode != Mode.USE or not _keyboard or _held or flat._drag or flat._button_down or controls.accepts(event):
            return false
        var target := ray_at(event.position)
        if not target or target.id != selected or target.pixel.x < 0 or screens[selected].state != "live":
            return false
        return feeds.scroll(selected, event, target.pixel, event.delta)
    if not event is InputEventMouse:
        return false
    if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and feeds.nested:
        take_client_window_move()
    if not _held and not flat._drag and not flat._button_down and not spatial.busy() and controls.accepts(event):
        flat.hide_edge_actions()
        if workspace: workspace.hide_title()
        return false
    if mode == Mode.USE:
        if workspace and (event is InputEventMouseButton or _held or flat._drag):
            workspace.hide_title()
        if flat.visible and not _held:
            if workspace and not flat._drag and not flat._button_down:
                if workspace.strip_input(event) or workspace.split_input(event):
                    flat.hide_edge_actions()
                    workspace.hide_title()
                    return true
                var front: Dictionary = workspace.hit(event.position)
                if event is InputEventMouseMotion:
                    if front and front.id != selected: flat.hide_edge_actions()
                    else: flat.hover_edge_actions(event.position)
                    if flat.edge_actions_visible(): workspace.hide_title()
                    else: workspace.hover_title(front,event.position)
                if front and front.id != selected:
                    if event is InputEventMouseButton and event.pressed:
                        if workspace.native_windows.focus_target(front.id) != front.id:
                            workspace.open_view(front.id)
                            return true
                        workspace.open_view(front.id)
                    else:
                        if event is InputEventMouseMotion and front.inside and front.pixel.x >= 0:
                            feeds.cursor.hover(front.id,front.pixel)
                        return false
            if flat.wants_gui(event):
                return false
            if flat.handle(event): return true
            if flat._drag: return true
        return _app_input(event)
    if not lens.ready_for_input():
        return event is InputEventMouseButton
    if mode == Mode.EDIT:
        return _edit_input(event)
    if event is InputEventMouseButton and event.pressed:
        var hit := ray_at(event.position)
        if not hit:
            cancel_picker()
        elif selected != hit.id:
            pick_window(hit.id)
        elif feeds.info(selected):
            open_panel(selected)
        return true
    return false

## A press on a board or display showing a window: dragging it lifts the
## window off as a standing screen (see island.screen_drop).
func _lift(event: InputEvent) -> bool:
    if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return false
    var answer: Dictionary = app.screen_drop(event.position, {"lift": true}, false)
    var id := int(answer.get("window", -1))
    if not screens.has(id) or not assigned(id): return false
    spatial.lift(event, id, answer)
    return true

## Take the window off its plugin screen and stand it where it was shown.
func pop_out(id: int, point: Vector2, at: Vector3) -> bool:
    var reply: Dictionary = app.screen_drop(point, {"lift": true}, true)
    if int(reply.get("window", -1)) != id or not screens.has(id): return false
    var screen := screens[id]
    layout.remember_view(id)
    layout.bring(id, false)
    var camera: Camera3D = app.stage.camera
    var yaw: Vector3 = camera.global_position - at
    yaw.y = 0.
    var axes := Basis.looking_at(-yaw.normalized()) if yaw.length() > .01 else layout.facing()
    screen.global_transform = Transform3D(axes.scaled(screen.global_transform.basis.get_scale()), at + yaw.normalized() * .12)
    screen.area = app.db.area
    screen.dropped = true
    screen.hosted = ""
    screen.placed = true
    refresh_surfaces()
    return true

func take_client_window_move() -> void:
    if (not app_has_keyboard() or not _client_input.movable(selected)
        or not flat.is_visible_in_tree() or flat.id != selected or panel_transition.visible):
        return
    if flat._frameless and (not workspace or not workspace.can_restore_drag(selected)):
        return
    if not feeds._call("take_move", selected).get("requested", false):
        return
    # Hand the pressed pointer over to the same drag used by our title bar.
    var release := InputEventMouseButton.new()
    release.button_index = MOUSE_BUTTON_LEFT
    if not feeds.pointer(selected, release, _last_pixel): return
    var transfer: Dictionary = _client_input.take_move(selected)
    if not transfer: return
    feeds.cursor.leave()
    lens.hold(false)
    flat.begin_drag(transfer.press * flat.density, Vector2.ZERO, MOUSE_BUTTON_LEFT)
    flat._motion(transfer.point * flat.density)

func _app_input(event: InputEventMouse, hit := {}, projected := false) -> bool:
    var held := _held
    var grabbed: bool = held != 0 and flat.visible and feeds.nested
    if not projected:
        if not held:
            hit = ray_at(event.position)
        elif flat.visible:
            hit = flat.hit(event.position, true)
        else:
            var camera := get_viewport().get_camera_3d()
            hit = screens[selected].ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position), true)
    var button := event as InputEventMouseButton
    var pressed := button != null and button.pressed
    var index := button.button_index if button else MOUSE_BUTTON_NONE
    var pixel: Vector2i = hit.get("pixel", Vector2i(-1, -1))
    var action: String = _client_input.pointer(selected, hit.get("id", -1), pixel, index, pressed,
        screens.has(selected) and screens[selected].state == "live", grabbed)
    match action:
        "Ignore": return false
        "Consume": return true
        "Select":
            focus_screen(hit.id, close_up)
            return true
        "Outside":
            if not app.work_focus.active: _return_to_island()
            return true
        "Captured": pixel = _last_pixel
        "Activate":
            if not focus_client(selected):
                controls.warning(feeds.last_problem if feeds.last_problem else "Can’t focus this window. Choose the app again with F8.")
                return true

    var sent := false
    var left_drag: bool = not projected and feeds.nested and held & MOUSE_BUTTON_MASK_LEFT and feeds.cursor._can_drag
    var copying := false
    if left_drag and workspace and (not button or (not pressed and index == MOUSE_BUTTON_LEFT)):
        var other: Dictionary = ray_at(event.position)
        if other and other.id != selected and other.get("inside",true) and other.pixel.x>=0:
            var result: int = feeds.native.desktop_drag_to(selected,other.id,other.pixel,button != null)
            sent = result != 0
            if sent: feeds.cursor.track(selected)
            if result == 2 and button:
                workspace.native_windows.focus_drop.call_deferred(selected,other.id,feeds.info(other.id).token)
        elif not other and feeds.cursor.can_drop_on_island and not workspace.dock.accepts(event) and not controls.accepts(event):
            copying = app.app_content_drag(selected,event.position,button != null)
            sent = copying
            if sent: feeds.cursor.track(selected)
    if not sent: sent = feeds.pointer(selected, event, pixel)
    if sent and not button and OS.get_name() == "macOS":
        _mac_hover = selected
    if sent and left_drag and not button: feeds.cursor.drag_motion(event.position,copying)
    if left_drag and not pressed and index == MOUSE_BUTTON_LEFT and workspace:
        if grabbed and feeds.cursor._drag_revision and not copying:
            workspace.native_windows.released(selected,event.position)
        feeds.cursor.end_drag()
    held = _client_input.delivered(selected, index, pressed, sent, event.position, pixel)
    if button:
        lens.hold(held != 0)
        if projected: panel_transition.hold(held != 0)
    if not sent and pressed:
        controls.warning("Can’t send input to this window.")
    return button != null or held != 0

func edit() -> void:
    if not wearing_visor() or not screens.has(selected): return
    if not assigned(selected):
        for id: int in screens:
            if assigned(id):
                selected = id
                break
        if not assigned(selected):
            controls.warning("Choose an app before arranging screens.")
            return
    layout.remember_view(selected)
    _enter(Mode.EDIT, selected)
    _saved.clear()
    for screen: Surface in screens.values():
        _saved[screen.id] = [screen.area, screen.global_transform, screen.placed, screen.recalled_at,
            screen.frame, screen.stretch_content]
    layout.begin_edit()
    lens.frame_group(screens)
    controls.editor()

func reset_edits() -> void:
    spatial.cancel()
    layout.cancel()
    for id in _saved:
        if screens.has(id):
            screens[id].area = _saved[id][0]
            screens[id].global_transform = _saved[id][1]
            screens[id].placed = _saved[id][2]
            screens[id].recalled_at = _saved[id][3]
            screens[id].set_frame(_saved[id][4], _saved[id][5])
    refresh_surfaces()
    if mode == Mode.EDIT:
        lens.frame_group(screens)
        controls.edit_status()

func _edit_input(event: InputEventMouse) -> bool:
    if spatial.busy():
        spatial.handle(event,{})
        controls.edit_status()
        return true
    if not event is InputEventMouseButton or not event.pressed: return false
    var hit := ray_at(event.position)
    if layout.pending >= 0:
        if event.button_index == MOUSE_BUTTON_LEFT:
            if hit.get("id",-1) == layout.pending: pick_window(layout.pending)
            else: cancel_picker()
        return true
    if not hit:
        hit = spatial.edge_hit(lens, screens[selected], event.position)
    if hit: selected = hit.id
    if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
        var direction := 1. if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.
        if event.shift_pressed:
            var screen := screens[selected]
            screen.global_position = ClassDB.class_call_static(&"NookenSpatialGesture", &"depth_step",
                screen.global_position, lens.global_position, direction > 0.)
        else:
            layout.resize(direction)
    elif hit:
        spatial.handle(event,hit)
    elif event.button_index == MOUSE_BUTTON_LEFT:
        leave()
        return true
    controls.edit_status()
    return true
