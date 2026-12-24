extends Node
## Mirror the outer compositor's topology and attach views only where needed.
signal topology_changed

const CameraWindow := preload("res://desktop/companion_camera.gd")
const AppWindow := preload("res://desktop/companion_app.gd")
const DisplayDock := preload("res://desktop/companion_dock.gd")
const U := preload("res://ui/paint.gd")

var _app
var _folder := ""
var _state := {}
var _cameras := {}
var _apps := {}
var _docks := {}
var _placing := {}
var _destination := {}
var _launching := {}
var _play_pending := false
var _moving := false
var _menu_output := ""
var _viewpoint_save: Timer
var _moved_to := ""
var _moved_until := 0
var _camera_budget := CameraWindow.FrameBudget.new()
var _game_visible := true
var _view_paused := false
var _pause_until := 0
var _drag_output := ""


func setup(app) -> void:
    _app = app
    if not app.displays.has_companions(): return
    _folder = OS.get_environment("PUFFIN_OUTPUTS_STATE")
    _viewpoint_save = Timer.new()
    _viewpoint_save.one_shot = true
    _viewpoint_save.wait_time = .4
    _viewpoint_save.timeout.connect(func(): _app.db.persist("settings", _app.db.settings, true))
    add_child(_viewpoint_save)
    app.screen_change.connect(func(_previous: String, page: String):
        if page.is_empty(): _release_menu.call_deferred())
    var timer := Timer.new()
    timer.wait_time = .25
    add_child(timer)
    timer.timeout.connect(_poll)
    timer.start()
    var commands := Timer.new()
    commands.wait_time = .07
    add_child(commands)
    commands.timeout.connect(_take_commands)
    commands.start()
    _poll()


func has_app(slot: int) -> bool:
    return _apps.has(slot)


func focus_app(slot: int) -> bool:
    var window: Window = _apps.get(slot)
    if not window: return false
    _app.displays.focus_window(window.title)
    return true


func app_display(slot: int) -> String:
    var window: Window = _apps.get(slot)
    return _state.get("apps", {}).get(window.title, _destination.get(window.title, {}).get("output", "")) if window else ""


func open_launcher(output: String) -> bool:
    return open_page(output, "launcher")


func drop_dock(output: String) -> void:
    if not _docks.has(output): return
    if _drag_output == output: clear_app_drag()
    if output == _menu_output:
        _app.close_all()
        _release_menu()
    _docks[output].queue_free()
    _docks.erase(output)


func play_here(output: String) -> void:
    _play(output)


func move_here(output: String) -> void:
    var result: Dictionary = await _app.displays.move_focused_app(output)
    if not result.has("error"): return
    var slot: int = _app.monitors.selected
    if _app.monitors.is_focused() and _app.feeds.info(slot).get("state") == "live":
        export_app(slot, output)
    else:
        _app.toast(result.error, "desktop")


func hosted_info(title: String) -> Dictionary:
    for slot: int in _apps:
        if _apps[slot].title == title: return _app.feeds.info(slot)
    return {}


func open_page(output: String, page: String, args := {}) -> bool:
    var dock: DisplayDock = _docks.get(output)
    if not _app.initialized or not is_instance_valid(dock) or not dock.visible: return false
    if _app.mode and _menu_output != output: _app.close_all()
    _menu_output = output
    _app.ui.move_menu_to(dock.menu_canvas)
    dock.refresh_input(true)
    _app.open(page, args)
    return true


func _release_menu() -> void:
    if not _app.mode.is_empty() or _menu_output.is_empty(): return
    var dock: DisplayDock = _docks.get(_menu_output)
    _menu_output = ""
    _app.ui.move_menu_to(null)
    if is_instance_valid(dock): dock.refresh_input(false)


func launch_output() -> String:
    return _menu_output if _app.mode in ["quick_find", "app_library", "app_shortcuts"] else ""


func show_hosted(slot: int, output: String) -> void:
    if has_app(slot):
        var app: Window = _apps[slot]
        _destination[app.title] = {"output": output}
        _place_app(app)
    else:
        _launching[slot] = output
    _app.close_all()


func app_drop_target(slot: int, point: Vector2, anchor: Vector2) -> Dictionary:
    var frame: Dictionary = _state.get("game_rect", {})
    if frame.is_empty() or has_app(slot): return {}
    var viewport: Rect2 = _app.get_viewport().get_visible_rect()
    if not viewport.has_area() or viewport.has_point(point): return {}
    var at := Vector2(frame.x, frame.y) + (point - viewport.position) * Vector2(frame.width, frame.height) / viewport.size
    for output: Dictionary in _state.get("outputs", []):
        if output.name == _state.get("game"): continue
        var rect := Rect2(output.rect.x, output.rect.y, output.rect.width, output.rect.height)
        if not rect.has_point(at): continue
        var info: Dictionary = _app.feeds.info(slot)
        if info.get("state") != "live": return {}
        var size := Vector2(AppWindow.preferred_size(info))
        var corner := (at - anchor * size).clamp(rect.position, (rect.end - size).max(rect.position))
        return {"output": output.name, "at": [roundi(corner.x), roundi(corner.y)],
                "preview": Rect2(corner - rect.position, size)}
    return {}


func preview_app_drag(slot: int, target: Dictionary) -> void:
    var output: String = target.get("output", "")
    if _drag_output != output: clear_app_drag()
    var dock: DisplayDock = _docks.get(output)
    if is_instance_valid(dock) and dock.visible:
        _drag_output = output
        dock.preview_window(_app.feeds.texture(slot), target.preview)


func clear_app_drag() -> void:
    var dock: DisplayDock = _docks.get(_drag_output)
    if is_instance_valid(dock): dock.preview_window(null)
    _drag_output = ""


func export_app(slot: int, output: String, at := []) -> bool:
    var space = _app.monitors.workspace
    if not space or output.is_empty() or output == _state.get("game") or has_app(slot): return false
    var info: Dictionary = _app.feeds.info(slot)
    if info.get("state") != "live": return false
    var window := AppWindow.new()
    _apps[slot] = window
    window.setup(_app, slot, info, output)
    window.return_requested.connect(_return_app.bind(slot))
    _destination[window.title] = {"output": output, "at": at}
    space._removed(slot)
    _app.monitors.refresh_surfaces()
    _place_app(window)
    return true


func move_game(output: String, request: Callable) -> Dictionary:
    if _moving: return {"error": "A display move is already in progress."}
    _moving = true
    var origin: String = _moved_to if not _moved_to.is_empty() else str(_state.get("game") if _state.get("game") != null else "")
    var target: CameraWindow = _cameras.get(output)
    var follow := func() -> Transform3D: return _app.stage.camera.global_transform
    # A timer owned by the controller also completes if an unplug removes the destination mid-flight.
    if is_instance_valid(target) and not target.covered:
        target.approach(follow)
        if not U.reduced_motion: await get_tree().create_timer(CameraWindow.HANDOFF_SECONDS).timeout
    var start: Transform3D = follow.call()
    var outgoing: CameraWindow
    if origin != output and _live_mode(origin):
        outgoing = _make_camera(origin, start)
        if is_instance_valid(outgoing) and not outgoing.layered:
            _remove_camera(origin)
            outgoing = null
    var result: Dictionary = await request.call({"action": "move", "output": output})
    _moving = false
    if result.get("game") == output and origin != output:
        _moved_to = output
        _moved_until = Time.get_ticks_msec() + 600
        _remove_camera(output)
        if _live_mode(origin):
            if not is_instance_valid(outgoing): outgoing = _make_camera(origin, start)
            if is_instance_valid(outgoing): outgoing.park()
    else:
        if is_instance_valid(outgoing): _remove_camera(origin)
        if is_instance_valid(target): target.park()
    return result


func _live_mode(output: String) -> bool:
    return _state.get("backgrounds", {}).get(output, {}).get("mode") == "camera"


func _parked(output: String) -> Transform3D:
    var poses: Variant = _app.db.settings.get("display_viewpoints", {})
    var value: Variant = poses.get(output) if poses is Dictionary else null
    if value is Array and value.size() == 6 and value.all(func(x):
        return (x is float or x is int) and is_finite(float(x))):
        return Transform3D(Basis.from_euler(Vector3(value[3], value[4], value[5])), Vector3(value[0], value[1], value[2]))
    var pose := CameraWindow.default_view(_app.stage.camera.global_transform)
    _remember_pose(pose, output)
    return pose


func _remember_pose(pose: Transform3D, output: String) -> void:
    var saved: Variant = _app.db.settings.get("display_viewpoints", {})
    var poses: Dictionary = saved.duplicate() if saved is Dictionary else {}
    var position := pose.origin
    var angles := pose.basis.get_euler()
    poses[output] = [position.x, position.y, position.z, angles.x, angles.y, angles.z]
    _app.db.settings.display_viewpoints = poses
    _viewpoint_save.start()


func _make_camera(name: String, start: Variant = null) -> CameraWindow:
    if _cameras.has(name): return _cameras[name]
    for output: Dictionary in _state.get("outputs", []):
        if output.name != name: continue
        var camera := CameraWindow.new()
        camera.setup(_app, name, Vector2i(output.rect.width, output.rect.height), _parked(name), start)
        camera.viewpoint_changed.connect(_remember_pose.bind(name))
        camera.play_requested.connect(_play.bind(name))
        camera.close_requested.connect(_remove_camera.bind(name).call_deferred)
        _cameras[name] = camera
        return camera
    return null


func _remove_camera(output: String) -> void:
    var camera: CameraWindow = _cameras.get(output)
    _cameras.erase(output)
    if is_instance_valid(camera):
        camera.hide()
        camera.queue_free()


func _poll() -> void:
    var data := _read("outputs.json")
    if data.is_empty(): return
    var names: Array = data.outputs.map(func(output): return output.name)
    if data.game != _moved_to and _moved_to in names and Time.get_ticks_msec() < _moved_until:
        data.game = _moved_to
    else:
        _moved_to = ""
    var changed: bool = data.get("outputs") != _state.get("outputs") or data.get("game") != _state.get("game")
    var disconnected: bool = changed and _state.get("outputs", []).any(func(output): return output.name not in names)
    _state = data
    if _app.initialized:
        if disconnected and _app.stage.light.pause_distance_blur_after_disconnect():
            _app.stage.apply_graphics()
            _app.modules.options._paint_switch("focus")
        _sync_game_view(data.get("game_visible", true))
    _sync_docks(data.get("panels", {}))
    var main_refresh := 0.
    var camera_refresh := 0.
    for name: String in _cameras.keys():
        if name not in names or (name == data.game and not _moving) or not _live_mode(name):
            _remove_camera(name)
    for output: Dictionary in data.outputs:
        var name: String = output.name
        var refresh := float(output.get("refresh", 0)) / 1000.
        if name == data.game:
            main_refresh = refresh
            continue
        if not _live_mode(name): continue
        if not _cameras.has(name):
            if name in data.covered: continue
            _make_camera(name)
        var window: CameraWindow = _cameras[name]
        window.covered = name in data.covered
        if not window.covered: camera_refresh = maxf(camera_refresh, window.nominal_rate(refresh))
        if not window.layered and window.output_rect != output.rect:
            _place_camera(window, name, output.rect)
    var active_rate := main_refresh if _game_visible and not _app.world_rendering.is_idling() else 0.
    if Engine.max_fps > 0: active_rate = minf(active_rate, Engine.max_fps)
    var limit: float = _camera_budget.sample(active_rate, camera_refresh, Engine.get_frames_per_second(), Time.get_ticks_msec())
    for output: Dictionary in data.outputs:
        if _cameras.has(output.name): _cameras[output.name].use_refresh(float(output.get("refresh", 0)) / 1000., limit)
    for slot: int in _launching.keys():
        var info: Dictionary = _app.feeds.info(slot)
        var output: String = _launching[slot]
        if output not in names or info.get("state") in ["closed", "error"]:
            _launching.erase(slot)
        elif info.get("state") == "live":
            _launching.erase(slot)
            if output != data.game: export_app(slot, output)
    for slot: int in _apps.keys():
        var app: AppWindow = _apps[slot]
        var info: Dictionary = _app.feeds.info(slot)
        if app.token != info.get("token") or info.get("state") in ["closed", "error"]:
            _forget_app(slot)
        elif _destination.has(app.title):
            if _destination[app.title].output in names: _place_app(app)
            else: _return_app(slot, false)
    if changed: topology_changed.emit()


func _sync_docks(panels: Dictionary) -> void:
    for output: String in _docks.keys():
        if not panels.has(output): drop_dock(output)
    if panels.is_empty(): return
    var edge: String = _app.monitors.workspace.dock.edge if _app.monitors.workspace else "top"
    for output: String in panels:
        if not _docks.has(output) and panels[output].get("visible", false):
            var dock := DisplayDock.new()
            dock.setup(self, output, _app.monitors.workspace, panels[output].rect)
            _docks[output] = dock
        if _docks.has(output):
            if output == _menu_output and not panels[output].get("visible", false):
                _app.ui.move_menu_to(null)
                _menu_output = ""
            _docks[output].present(panels[output], edge, _menu_output == output)


func _place_camera(window: CameraWindow, output: String, rect: Dictionary) -> void:
    var id := window.get_instance_id()
    if _placing.has(id): return
    _placing[id] = true
    var result: Dictionary = await _app.displays.place_window(output, window.title)
    _placing.erase(id)
    if not is_instance_valid(window) or not result.get("placed", false): return
    window.output_rect = rect


func _place_app(window: Window) -> void:
    var id := window.get_instance_id()
    if _placing.has(id): return
    var target: Dictionary = _destination[window.title]
    _placing[id] = true
    var result: Dictionary = await _app.displays.place_window(target.output, window.title, target.get("at", []))
    _placing.erase(id)
    if is_instance_valid(window) and result.get("placed", false) and _destination.get(window.title) == target:
        _destination.erase(window.title)


func _sync_game_view(visible: bool) -> void:
    if not visible and not _view_paused:
        _pause_view()
    elif visible and _view_paused and (not _game_visible or Time.get_ticks_msec() >= _pause_until):
        RenderingServer.viewport_set_update_mode(_app.get_window().get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
        _app.world_rendering.set_host_visible(true)
        _view_paused = false
    _game_visible = visible


func _pause_view() -> void:
    _view_paused = true
    _pause_until = Time.get_ticks_msec() + 1000
    RenderingServer.viewport_set_update_mode(_app.get_window().get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_DISABLED)
    if _app.initialized: _app.world_rendering.set_host_visible(false)


func _take_commands() -> void:
    if not _app.initialized: return
    # Each shortcut leaves its own file so rapid presses remain ordered.
    for file: String in DirAccess.get_files_at(_folder):
        if not file.begins_with("command-"): continue
        var command := _read(file)
        DirAccess.remove_absolute(_folder.path_join(file))
        match command.get("action"):
            "pause-view":
                _pause_view()
                var ack := FileAccess.open(_folder.path_join("paint-paused-" + str(command.ticket)), FileAccess.WRITE)
                if ack: ack.close()
            "dock":
                if command.get("key") == "open-apps":
                    if command.output == _state.get("game") and _game_visible: _app.open("launcher")
                    else: open_launcher(command.output)
            "play": _play(command.output)
            "app":
                var slot: int = _app.monitors.selected
                if _app.monitors.is_focused() and _app.feeds.info(slot).get("state") == "live":
                    export_app(slot, command.output)
                else:
                    _app.toast(L10n.text("Focus an app before moving it to another display."), "desktop")
            "return":
                for slot: int in _apps.keys():
                    if command.window == _apps[slot].title: _return_app(slot)


func _play(output: String) -> void:
    if _play_pending: return
    _play_pending = true
    var result: Dictionary = await _app.displays.move_to(output)
    _play_pending = false
    if result.has("error"):
        _app.toast(result.error, "desktop")
    else:
        _app.monitors.leave()
        _app.close_all()


func _forget_app(slot: int) -> void:
    var window: Window = _apps[slot]
    _destination.erase(window.title)
    _apps.erase(slot)
    window.hide()
    window.queue_free()
    if _app.monitors.workspace: _app.monitors.workspace.refresh_dock()


func _return_app(slot: int, focus := true) -> void:
    _forget_app(slot)
    if focus:
        var output = _state.get("game")
        if output is String and not output.is_empty(): await _app.displays.move_to(output)
        _app.monitors.workspace.open_view(slot)
    else:
        _app.monitors.refresh_surfaces()


func _read(file: String) -> Dictionary:
    var path := _folder.path_join(file)
    if not FileAccess.file_exists(path): return {}
    var value = JSON.parse_string(FileAccess.get_file_as_string(path))
    return value if value is Dictionary else {}
