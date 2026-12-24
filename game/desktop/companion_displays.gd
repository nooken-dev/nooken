extends Node
## Mirror the outer compositor's topology and attach views only where needed.
signal topology_changed

const CameraWindow := preload("res://desktop/companion_camera.gd")
const AppWindow := preload("res://desktop/companion_app.gd")
const DisplayDock := preload("res://desktop/companion_dock.gd")

var _app
var _folder := ""
var _state := {}
var _cameras := {}
var _apps := {}
var _docks := {}
var _catalog: Array = []
var _catalog_changed := 0
var _placing := {}
var _destination := {}
var _play_pending := false
var _game_visible := true
var _view_paused := false
var _pause_until := 0


func setup(app) -> void:
    _app = app
    if not app.displays.has_companions(): return
    _folder = OS.get_environment("PUFFIN_OUTPUTS_STATE")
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
    return _state.get("apps", {}).get(window.title, _destination.get(window.title, "")) if window else ""


func open_launcher(output: String) -> bool:
    var dock: DisplayDock = _docks.get(output)
    if not dock or not _state.get("panels", {}).get(output, {}).get("visible", false): return false
    dock.command("open-apps")
    return true


func export_app(slot: int, output: String) -> void:
    var space = _app.monitors.workspace
    if not space or output.is_empty() or output == _state.get("game") or has_app(slot): return
    var info: Dictionary = _app.feeds.info(slot)
    if info.get("state") != "live": return
    var window := AppWindow.new()
    _apps[slot] = window
    window.setup(_app, slot, info, output)
    window.return_requested.connect(_return_app.bind(slot))
    _destination[window.title] = output
    space._removed(slot)
    _app.monitors.refresh_surfaces()
    _place(window, output)


func approach(output: String) -> void:
    var camera: CameraWindow = _cameras.get(output)
    if not camera or camera.covered: return
    camera.approach()
    await get_tree().create_timer(CameraWindow.HANDOFF_SECONDS).timeout
    if is_instance_valid(camera): camera.end_approach()


func _poll() -> void:
    var data := _read("outputs.json")
    if data.is_empty(): return
    var changed: bool = data.get("outputs") != _state.get("outputs") or data.get("game") != _state.get("game")
    _state = data
    _sync_game_view(data.get("game_visible", true))
    var names: Array = data.outputs.map(func(output): return output.name)
    _sync_docks(data.get("panels", {}))
    for name: String in _cameras.keys():
        var mode: String = data.backgrounds.get(name, {}).get("mode", "")
        if name not in names or name == data.game or mode != "camera":
            _cameras[name].queue_free()
            _cameras.erase(name)
    for output: Dictionary in data.outputs:
        var name: String = output.name
        if name == data.game or data.backgrounds.get(name, {}).get("mode") != "camera": continue
        if not _cameras.has(name):
            if name in data.covered: continue
            var camera := CameraWindow.new()
            _cameras[name] = camera
            camera.setup(_app, name, Vector2i(output.rect.width, output.rect.height))
            camera.play_requested.connect(_play.bind(name))
        var window: CameraWindow = _cameras[name]
        window.covered = name in data.covered
        if window.output_rect != output.rect:
            _place(window, name, output.rect)
    for slot: int in _apps.keys():
        var app: AppWindow = _apps[slot]
        var info: Dictionary = _app.feeds.info(slot)
        if app.token != info.get("token") or info.get("state") in ["closed", "error"]:
            _forget_app(slot)
        elif _destination.has(app.title):
            var target: String = _destination[app.title]
            if target in names: _place(app, target)
            else: _return_app(slot, false)
    if changed: topology_changed.emit()


func _sync_docks(panels: Dictionary) -> void:
    for output: String in _docks.keys():
        if not panels.has(output):
            _docks[output].queue_free()
            _docks.erase(output)
    if panels.is_empty(): return
    var catalog_path := _folder.path_join("dock-apps.json")
    if FileAccess.file_exists(catalog_path):
        var changed := FileAccess.get_modified_time(catalog_path)
        if changed != _catalog_changed:
            _catalog = _read("dock-apps.json").get("apps", [])
            _catalog_changed = changed
    var edge: String = _app.monitors.workspace.dock.edge if _app.monitors.workspace else "top"
    for output: String in panels:
        if not _docks.has(output):
            var dock := DisplayDock.new()
            add_child(dock)
            dock.setup(_folder, output, _app.monitors.workspace)
            _docks[output] = dock
        _docks[output].present(panels[output], _catalog, edge)


func _place(window: Window, output: String, rect := {}) -> void:
    var id := window.get_instance_id()
    if _placing.has(id): return
    _placing[id] = true
    var result: Dictionary = await _app.displays.place_window(output, window.title)
    _placing.erase(id)
    if not is_instance_valid(window) or not result.get("placed", false): return
    if window is CameraWindow: window.output_rect = rect
    else: _destination.erase(window.title)


func _sync_game_view(visible: bool) -> void:
    if not visible and not _view_paused:
        _pause_view()
    elif visible and _view_paused and (not _game_visible or Time.get_ticks_msec() >= _pause_until):
        RenderingServer.viewport_set_update_mode(_app.get_window().get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
        _view_paused = false
    _game_visible = visible


func _pause_view() -> void:
    _view_paused = true
    _pause_until = Time.get_ticks_msec() + 1000
    RenderingServer.viewport_set_update_mode(_app.get_window().get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_DISABLED)


func _take_commands() -> void:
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
                if _docks.has(command.output): _docks[command.output].command(command.key)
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
