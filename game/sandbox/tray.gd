extends Node
## The status bar shares Nooken's host policy. Expose the Windows settings
## pages on Windows and WSLg, and live device levels on native Linux.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DockStatus := preload("res://desktop/dock_status.gd")
const Controls := preload("res://sandbox/device_level.gd")
const DockSettings := preload("res://sandbox/hud/dock_settings.gd")
const Settings := preload("res://sandbox/settings.gd")
const HOST_ACTIONS := {"volume":["Sound", "volume"], "brightness":["Display", "desktop"],
    "wifi":["Wi-Fi", "wifi"], "bluetooth":["Bluetooth", "bluetooth"], "power":["Power", "power"]}

var _scene
var _windows := preload("res://runtime/window_layout.gd").new()
var _system := preload("res://ui/settings/system_panel.gd").new()
var _controls: Array[Controls] = []
var _preferences := Settings.new()
var _dock_settings := DockSettings.new()
var _time: Label
var _today := Vector3i.ZERO
var _wifi := ""
var _network_pending := false


func setup(scene) -> void:
    _scene = scene
    _scene.hud.clock_changed.connect(_update_time)
    _windows.setup(get_window(), {}, true)
    _preferences.setup(scene)
    _windows.fullscreen_settled.connect(_preferences.sync_fullscreen)
    set_process(false)
    if scene.qa_path or not scene.desktop.host.feeds or DockStatus.windows_host() \
            or OS.get_name() != "Linux": return
    var jobs := preload("res://runtime/services.gd").new()
    jobs.db = scene.desktop.host.db
    add_child(jobs)
    connect_controls(jobs.request)
    if DisplayServer.get_name() == "Wayland" and not OS.has_environment("SSH_CONNECTION"):
        scene.battery_saver.setup(jobs.request)


func connect_controls(transport: Callable) -> void:
    _system.transport = transport
    _system.levels_changed.connect(_scene.update_status)
    var poll := Timer.new()
    add_child(poll)
    poll.timeout.connect(_sample)
    poll.start(10.)
    _sample()


func _sample() -> void:
    _system.sample_levels()
    if _network_pending: return
    _network_pending = true
    _system.request("wifi", {"action":"connectivity"}, func(result: Dictionary):
        _network_pending = false
        _wifi = result.get("connectivity", "")
        _scene.update_status())


func status() -> Dictionary:
    var state := {"windows":DockStatus.windows_host()}
    if _wifi in ["full", "portal", "limited", "none"]: state.wifi = _wifi != "none"
    var levels := _system.levels
    if levels.get("available", false):
        for key in ["volume", "brightness", "battery"]:
            if levels.get(key, -1) >= 0: state[key] = int(levels[key])
        state.muted = levels.get("muted", false)
        state.charging = levels.get("battery_status", "") == "Charging"
    return state


func draw(body: VBoxContainer, id: String, search: LineEdit = null) -> void:
    if id == "dock_settings":
        _dock_settings.open(_scene.dock_pins, body, search)
        _scene.desktop.refresh_apps()
        return
    match id:
        "clock": _calendar(body, _scene.hud.datetime())
        "system": _draw_system(body)
        "sound":
            if DockStatus.windows_host(): _host_action(body, "volume")
            elif not _draw_level(body, "volume"): _unavailable(body)
        "power":
            if DockStatus.windows_host(): _host_action(body, "power")
            else: _draw_power(body)
        "wifi", "bluetooth":
            if DockStatus.windows_host(): _host_action(body, id)
            else: _draw_radio(body, id)
    set_process(not _controls.is_empty())


func _draw_system(body: VBoxContainer) -> void:
    var settings := Enamel.menu_row(U.secondary(body, L10n.text("Settings"),
        _scene.action.bind("launch:settings"), "settings"))
    settings.name = "Settings"
    if DockStatus.windows_host():
        var grid := U.grid(body, 2, U.SM)
        for key in ["volume", "brightness", "wifi", "bluetooth"]: _host_action(grid, key)
    else:
        for key in ["volume", "brightness"]: _draw_level(body, key)


func _host_action(body: Container, key: String) -> void:
    var info: Array = HOST_ACTIONS[key]
    var title := L10n.text(info[0])
    var action := Enamel.button(U.secondary(body, title, _settings.bind(key), info[1], U.TOOL), false, U.SM)
    action.tooltip_text = L10n.text("Open Windows %s settings") % title
    U.stretch(action)


func _draw_level(body: VBoxContainer, key: String) -> bool:
    if not status().has(key): return false
    var section := U.col(U.pad(body, U.XS, U.XXS))
    var control := Controls.new()
    control.setup(_scene, _system)
    control.draw_level(section, key, _system.levels)
    _controls.append(control)
    return true


func _unavailable(body: Control) -> void:
    Enamel.label(U.wrap(U.txt(body, L10n.text("System controls are unavailable in this session."),
        U.SMALL, &"sandbox.muted")))


func _draw_power(body: VBoxContainer) -> void:
    var current := status()
    if not _system.levels.get("available", false):
        _unavailable(body)
        return
    var label := L10n.text("AC power") if _system.levels.get("ac", false) else L10n.text("No battery detected")
    if current.has("battery"): label = "%s  ·  %d%%" % [L10n.text("Battery"), current.battery]
    Enamel.label(U.wrap(U.txt(body, label, U.BODY, &"sandbox.readout")))
    _draw_level(body, "brightness")


func _draw_radio(body: VBoxContainer, id: String) -> void:
    var title := L10n.text(HOST_ACTIONS[id][0])
    var label := Enamel.label(U.wrap(U.txt(body, L10n.text("Checking %s…") % title,
        U.SMALL, &"sandbox.readout")))
    _system.request(id, {"action":"status"}, func(result: Dictionary):
        if not is_instance_valid(label) or not label.is_inside_tree(): return
        if result.has("error"): label.text = result.error
        elif not result.get("available", false):
            label.text = L10n.text("%s unavailable") % title
        elif result.get("powered", false): label.text = L10n.text("%s is on") % title
        else: label.text = L10n.text("%s is off") % title)


func refresh_settings() -> void:
    if _scene: _preferences.refresh()


func return_to_settings() -> void:
    _scene.desktop.launch("settings")
    _preferences.focus_dock()


func _settings(key: String) -> void:
    if _scene.qa_path: return
    _scene.close_panel()
    if not DockStatus.open_windows_settings(key):
        _scene.desktop.notice.emit(L10n.text("Open Windows Settings on the host computer."))


func is_fullscreen() -> bool:
    return _windows.is_fullscreen()


func toggle_fullscreen() -> void:
    _windows.fullscreen(not _windows.is_fullscreen())
    _preferences.sync_fullscreen()


func _calendar(body: VBoxContainer, now: Dictionary) -> void:
    _today = Vector3i(now.year, now.month, now.day)
    _time = Enamel.label(U.txt(body, "", U.CLOCK, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER), true)
    Enamel.label(U.wrap(U.txt(body, L10n.date_label(now),
        U.BODY, &"sandbox.readout", U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)))
    var grid := U.grid(body, 7, U.XS)
    for day in L10n.SHORT_DAYS:
        U.stretch(Enamel.label(U.txt(grid, L10n.text(day).trim_suffix("."), U.SMALL, &"sandbox.windows", U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)))
    var start := posmod(now.weekday - now.day + 1, 7)
    for i in start: U.gap(grid)
    var next_month := {"year":now.year + int(now.month == 12), "month":now.month % 12 + 1, "day":1}
    var last := Time.get_date_dict_from_unix_time(Time.get_unix_time_from_datetime_dict(next_month) - 1)
    for i in range(1, last.day + 1):
        var cell := U.key(grid, str(i), &"sandbox.windows" if i == now.day else U.CLEAR,
            &"sandbox.ink" if i == now.day else &"sandbox.readout")
        if i == now.day: Enamel.key(cell, true)
        else:
            Enamel.typeface(cell.get_child(0))
            U.type_size(cell.get_child(0), U.CAPTION)
        U.stretch(cell)
    _update_time(now)


func _update_time(now: Dictionary) -> void:
    if not _time: return
    if Vector3i(now.year, now.month, now.day) != _today:
        _scene.reopen_clock()
    else:
        _time.text = "%02d:%02d" % [now.hour, now.minute]


func _process(delta: float) -> void:
    for control in _controls: control.tick(delta)


func leave() -> void:
    _dock_settings.close()
    set_process(false)
    for control in _controls: control.leave()
    _controls.clear()
    _time = null
