extends Node
## Mirror the outer compositor's topology and attach views only where needed.
signal topology_changed

const Camera := preload("res://desktop/companion_camera.gd")
const View := preload("res://desktop/flat_window.gd")
const DisplayDock := preload("res://desktop/companion_dock.gd")
const U := preload("res://ui/paint.gd")

var _app
var _folder := ""
var _state := {}
var _apps := {}
var _docks := {}
var _departing := {}
var _focused_slot := -1
var _drag_preview: View
var _play_pending := false
var _moving := false
var _menu_output := ""
var _viewpoint_save: Timer
var _moved_to := ""
var _moved_until := 0
var _camera_budget := Camera.FrameBudget.new()
var _game_visible := true
var _view_paused := false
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
    var dock: DisplayDock = _docks.get(app_display(slot))
    return is_instance_valid(dock) and dock.apps.focus_slot(slot)


func app_display(slot: int) -> String:
    return _apps.get(slot, "")


func app_visible(slot: int) -> bool:
    var dock: DisplayDock = _docks.get(app_display(slot))
    return is_instance_valid(dock) and dock.visible and dock.apps.views[slot].visible


func dialog_parent(slot: int) -> Node:
    var dock: DisplayDock = _docks.get(app_display(slot))
    return dock if is_instance_valid(dock) and dock.visible else _app


func focused_app() -> int:
    return _focused_slot

func app_pointer_held() -> bool:
    var dock: DisplayDock = _docks.get(app_display(_focused_slot))
    return is_instance_valid(dock) and is_instance_valid(dock.apps._grab)


func activate_app(slot: int) -> void:
    if _focused_slot == slot and _app.feeds.active == slot: return
    clear_app_focus()
    _app.monitors._blur()
    _focused_slot = slot
    _app.feeds.focus(slot)
    var dock: DisplayDock = _docks[app_display(slot)]
    dock.apps.refresh_selection(slot)
    dock.refresh_input(_menu_output == dock.connector)


func clear_app_focus(output := "") -> void:
    if _focused_slot < 0: return
    var origin := app_display(_focused_slot)
    if output and output != origin: return
    if _app.feeds.active == _focused_slot: _app.feeds.blur()
    _focused_slot = -1
    var dock: DisplayDock = _docks.get(origin)
    if is_instance_valid(dock):
        dock.apps.release_pointer()
        dock.apps.refresh_selection(-1)
        dock.refresh_input(_menu_output == origin)


func primary_input(event: InputEvent) -> bool:
    if _focused_slot < 0: return false
    if event is InputEventMouse:
        _app.feeds.cursor.use_viewport()
        if event is InputEventMouseButton and event.pressed: clear_app_focus()
    elif event is InputEventKey and not _app.mode and not _app.busy and not _app._choosing_file():
        var dock: DisplayDock = _docks.get(app_display(_focused_slot))
        if is_instance_valid(dock): return dock.apps.send_key(event)
    return false


func open_launcher(output: String) -> bool:
    return open_page(output, "launcher")


func drop_dock(output: String) -> void:
    if not _docks.has(output): return
    _departing.erase(output)
    if _drag_output == output: clear_app_drag()
    var dock: DisplayDock = _docks[output]
    if is_instance_valid(_app.share_picker) and dock.is_ancestor_of(_app.share_picker):
        _app.share_picker.shutdown()
    elif is_instance_valid(_app.file_picker) and dock.is_ancestor_of(_app.file_picker):
        _app.file_picker.shutdown()
    for slot: int in _apps.keys():
        if _apps[slot] == output: bring_home(slot, false)
    if output == _menu_output:
        _app.close_all()
        _release_menu()
    _docks[output].queue_free()
    _docks.erase(output)


func play_here(output: String) -> void:
    _play(output)


func move_here(output: String) -> void:
    var slot: int = _focused_slot if _focused_slot >= 0 else _app.monitors.selected
    if (_focused_slot >= 0 or _app.monitors.is_focused()) and move_app(slot, output): return
    _app.toast(L10n.text("Focus an app before moving it to another display."), "desktop")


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
    _app.close_all()
    if not move_app(slot, output): _app.monitors.workspace.open_view(slot)


func _output_rect(output: Dictionary) -> Rect2:
    var frame: Dictionary = output.rect
    return Rect2(frame.x, frame.y, frame.width, frame.height)


func app_drop_target(window: Window, point: Vector2, anchor: Vector2, size: Vector2) -> Dictionary:
    var viewport := window.get_visible_rect()
    if not viewport.has_area() or viewport.has_point(point): return {}
    var source: String = window.connector if window is DisplayDock else str(_state.get("game", ""))
    var source_rect := Rect2()
    var frame: Dictionary = _state.get("game_rect", {})
    if not window is DisplayDock and not frame.is_empty():
        source_rect = Rect2(frame.x, frame.y, frame.width, frame.height)
    else:
        for output: Dictionary in _state.get("outputs", []):
            if output.name == source: source_rect = _output_rect(output)
    if not source_rect.has_area(): return {}
    var at := source_rect.position + (point - viewport.position) * source_rect.size / viewport.size
    for output: Dictionary in _state.get("outputs", []):
        if output.name == source: continue
        var rect := _output_rect(output)
        if not rect.has_point(at): continue
        var primary: bool = output.name == _state.get("game")
        var destination: Window = _app.get_window() if primary else _docks.get(output.name)
        if not is_instance_valid(destination) or not destination.visible: return {}
        if primary and not frame.is_empty(): rect = Rect2(frame.x, frame.y, frame.width, frame.height)
        var target := destination.get_visible_rect()
        if not rect.has_area() or not target.has_area(): return {}
        var scale := target.size / rect.size
        var extent := (size * source_rect.size / viewport.size).min(rect.size)
        var corner := (at - anchor * extent).clamp(rect.position, rect.end - extent)
        return {"output": output.name, "at": target.position + (corner - rect.position) * scale, "size": extent * scale}
    return {}


func preview_app_drag(view: View, target: Dictionary) -> void:
    var output: String = target.get("output", "")
    if _drag_output != output: clear_app_drag()
    if output.is_empty() or not view.source.has_area() or not view._texture: return
    var dock: DisplayDock = _docks.get(output)
    var canvas: Control
    if output == _state.get("game"):
        canvas = _app.monitors.workspace
    elif is_instance_valid(dock) and dock.visible:
        canvas = dock.apps
    if not canvas: return
    if not is_instance_valid(_drag_preview):
        _drag_preview = View.new()
        canvas.add_child(_drag_preview)
        _drag_preview.setup_preview(_app.monitors)
        _drag_output = output
    var density := Vector2(canvas.get_window().size) / canvas.get_viewport_rect().size
    _drag_preview.present_preview(Rect2(target.at * density, target.size * density),
        view._texture, view.source, view._caption.text, view._appearance)
    if dock: dock._repaint()


func clear_app_drag() -> void:
    if is_instance_valid(_drag_preview):
        _drag_preview.hide()
        _drag_preview.queue_free()
        _drag_preview = null
        var dock: DisplayDock = _docks.get(_drag_output)
        if dock: dock._repaint()
    _drag_output = ""


func move_app(slot: int, output: String, at: Variant = null) -> bool:
    var space = _app.monitors.workspace
    if not space or output.is_empty() or _app.feeds.info(slot).get("state") not in ["starting", "live"]: return false
    if output == _state.get("game"): return bring_home(slot, true, at)
    var dock: DisplayDock = _docks.get(output)
    if not is_instance_valid(dock) or not dock.visible: return false
    var origin := app_display(slot)
    if origin == output: return dock.apps.focus_slot(slot)
    var view: View
    if not origin.is_empty():
        view = _detach_app(slot)
    _apps[slot] = output
    if not view: view = space.take_display_view(slot)
    dock.apps.add_view(view, at)
    dock.apps.focus_slot(slot)
    _app.monitors.refresh_surfaces()
    return true


func _detach_app(slot: int) -> View:
    var origin := app_display(slot)
    if _focused_slot == slot: clear_app_focus(origin)
    _apps.erase(slot)
    var dock: DisplayDock = _docks.get(origin)
    return dock.apps.take_view(slot) if is_instance_valid(dock) else null


func bring_home(slot: int, focus: bool, at: Variant = null) -> bool:
    if not has_app(slot): return false
    var view := _detach_app(slot)
    if not view: return false
    _app.monitors.workspace.accept_display_view(view, at, focus)
    if focus: _app.get_window().grab_focus()
    _app.monitors.refresh_surfaces()
    return true


func update_app(slot: int, screen, info: Dictionary) -> void:
    var state: String = info.get("state", "")
    if state in ["closed", "error"]:
        forget_app(slot)
        return
    var dock: DisplayDock = _docks.get(app_display(slot))
    if not is_instance_valid(dock): return
    if state == "live" and _focused_slot == slot and _app.feeds.active != slot:
        _app.feeds.focus(slot)
    dock.apps.update_view(slot, screen, info)


func forget_app(slot: int) -> void:
    if not has_app(slot): return
    var view := _detach_app(slot)
    if view: view.queue_free()


func move_game(output: String, request: Callable) -> Dictionary:
    if _moving: return {"error": "A display move is already in progress."}
    _moving = true
    var origin: String = _moved_to if not _moved_to.is_empty() else str(_state.get("game") if _state.get("game") != null else "")
    var dock: DisplayDock = _docks.get(output)
    var target: Camera = dock.camera if is_instance_valid(dock) else null
    var follow := func() -> Transform3D: return _app.stage.camera.global_transform
    # A timer owned by the controller also completes if an unplug removes the destination mid-flight.
    if is_instance_valid(target) and not target.covered:
        target.approach(follow)
        if not U.reduced_motion: await get_tree().create_timer(Camera.HANDOFF_SECONDS).timeout
    var start: Transform3D = follow.call()
    var result: Dictionary = await request.call({"action": "move", "output": output})
    _moving = false
    if result.get("game") == output and origin != output:
        _moved_to = output
        _moved_until = Time.get_ticks_msec() + 600
        if not origin.is_empty(): _departing[origin] = start
        for slot: int in _apps.keys():
            if _apps[slot] == output: bring_home(slot, false)
        if is_instance_valid(dock): dock.hide()
        _poll()
    else:
        if is_instance_valid(target): target.park()
    return result


func _parked(output: String) -> Transform3D:
    var poses: Variant = _app.db.settings.get("display_viewpoints", {})
    var value: Variant = poses.get(output) if poses is Dictionary else null
    if value is Array and value.size() == 6 and value.all(func(x):
        return (x is float or x is int) and is_finite(float(x))):
        return Transform3D(Basis.from_euler(Vector3(value[3], value[4], value[5])), Vector3(value[0], value[1], value[2]))
    var pose := Camera.default_view(_app.stage.camera.global_transform)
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


func _poll() -> void:
    if not _app.initialized: return
    var data := _read("outputs.json")
    if data.is_empty(): return
    var names: Array = data.outputs.map(func(output): return output.name)
    if data.get("game") not in names: return
    if data.game != _moved_to and _moved_to in names and Time.get_ticks_msec() < _moved_until:
        data.game = _moved_to
        for output: Dictionary in data.outputs:
            data.panels[output.name].visible = output.name != _moved_to
            if output.name == _moved_to: data.game_rect = output.rect
    else:
        _moved_to = ""
    var changed: bool = data.get("outputs") != _state.get("outputs") or data.get("game") != _state.get("game")
    _state = data
    if changed and _app.stage.light.distance_blur_requires_fullscreen:
        _app.modules.options._paint_switch("focus")
    _sync_game_view(data.get("game_visible", true))
    for slot: int in _apps.keys():
        if _apps[slot] == data.game or _apps[slot] not in names: bring_home(slot, false)
    _sync_docks(data.get("panels", {}), data.get("backgrounds", {}), data.get("covered", []))
    var main_refresh := 0.
    var camera_refresh := 0.
    for output: Dictionary in data.outputs:
        var name: String = output.name
        var refresh := float(output.get("refresh", 0)) / 1000.
        if name == data.game:
            main_refresh = refresh
            continue
        var dock: DisplayDock = _docks.get(name)
        if is_instance_valid(dock) and dock.visible and dock.camera and not dock.camera.covered:
            camera_refresh = maxf(camera_refresh, dock.camera.nominal_rate(refresh))
    var active_rate := main_refresh if _game_visible and not _app.world_rendering.is_idling() else 0.
    if Engine.max_fps > 0: active_rate = minf(active_rate, Engine.max_fps)
    var limit: float = _camera_budget.sample(active_rate, camera_refresh, Engine.get_frames_per_second(), Time.get_ticks_msec())
    for output: Dictionary in data.outputs:
        var dock: DisplayDock = _docks.get(output.name)
        if is_instance_valid(dock) and dock.visible and dock.camera:
            dock.camera.use_refresh(float(output.get("refresh", 0)) / 1000., limit)
    if changed: topology_changed.emit()


func _sync_docks(panels: Dictionary, backgrounds: Dictionary, covered: Array) -> void:
    for output: String in _docks.keys():
        if not panels.has(output): drop_dock(output)
    if panels.is_empty(): return
    var edge: String = _app.monitors.workspace.dock.edge if _app.monitors.workspace else "top"
    for output: String in panels:
        var panel: Dictionary = panels[output]
        if output in covered: panel = panel.merged({"visible": false}, true)
        var dock: DisplayDock = _docks.get(output)
        if not dock and panel.visible:
            dock = DisplayDock.new()
            dock.setup(self, output, _app.monitors.workspace, panel.rect)
            _docks[output] = dock
        if not dock: continue
        if panel.visible:
            dock.set_background(backgrounds.get(output, {}), _departing.get(output))
            _departing.erase(output)
        elif output == _menu_output:
            _app.close_all()
            _release_menu()
        dock.present(panel, edge, _menu_output == output)


func _sync_game_view(visible: bool) -> void:
    if not visible and not _view_paused:
        _pause_view()
    elif visible and _view_paused:
        RenderingServer.viewport_set_update_mode(_app.get_window().get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
        _app.world_rendering.set_host_visible(true)
        _view_paused = false
    _game_visible = visible


func _pause_view() -> void:
    _view_paused = true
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
            "dock":
                if command.get("key") == "open-apps":
                    var output: String = app_display(_focused_slot) if _focused_slot >= 0 else command.output
                    if output == _state.get("game") and _game_visible: _app.open("launcher")
                    else: open_launcher(output)
            "play": _play(command.output)
            "app":
                var origin: String = app_display(_focused_slot) if _focused_slot >= 0 else str(_state.get("game", ""))
                var target: String = command.get("targets", {}).get(origin, command.get("output", ""))
                if not target.is_empty(): move_here(target)
            "workspace":
                var output: String = app_display(_focused_slot) if _focused_slot >= 0 else command.output
                var dock: DisplayDock = _docks.get(output)
                if output == _state.get("game"):
                    _app.monitors.workspace.pages.go(int(command.index), command.get("move", false))
                elif is_instance_valid(dock):
                    dock.apps.choose_page(int(command.index), command.get("move", false))
            "close-app":
                var dock: DisplayDock = _docks.get(app_display(_focused_slot))
                if is_instance_valid(dock): dock.apps.close_app(_focused_slot)
                elif _app.monitors.is_focused(): _app.monitors.workspace.close_app(_app.monitors.selected)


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


func _read(file: String) -> Dictionary:
    var path := _folder.path_join(file)
    if not FileAccess.file_exists(path): return {}
    var value = JSON.parse_string(FileAccess.get_file_as_string(path))
    return value if value is Dictionary else {}
