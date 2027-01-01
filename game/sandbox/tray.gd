extends Node
## The status bar shares Nooken's host policy. Expose the Windows settings
## pages on Windows and WSLg, and live device levels on native Linux.
const U := preload("res://ui/paint.gd")
const Enamel := preload("res://sandbox/hud/skin.gd")
const DockStatus := preload("res://desktop/dock_status.gd")
const Controls := preload("res://sandbox/device_level.gd")

var _scene
var _windows := preload("res://runtime/window_layout.gd").new()
var _system := preload("res://ui/settings/system_panel.gd").new()
var _controls: Array[Controls] = []
var _fullscreen: Button
var _motion: Button
var _dock: Button
var _time: Label
var _today := Vector3i.ZERO
var _wifi := ""
var _network_pending := false


func setup(scene) -> void:
    _scene = scene
    _scene.hud.clock_changed.connect(_update_time)
    _windows.setup(get_window(), {}, true)
    _windows.fullscreen_settled.connect(_sync_toggles)
    set_process(false)
    if scene.qa_path or not scene.desktop.host.feeds or DockStatus.windows_host() \
            or OS.get_name() != "Linux": return
    var jobs := preload("res://runtime/services.gd").new()
    jobs.db = scene.desktop.host.db
    add_child(jobs)
    connect_controls(jobs.request)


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


func draw(body: VBoxContainer, id: String) -> void:
    if id == "clock":
        _calendar(body, _scene.hud.datetime())
    else:
        _fullscreen = _toggle(body, L10n.text("Full screen"), _windows.is_fullscreen(), toggle_fullscreen)
        _motion = _toggle(body, L10n.text("Reduce motion"), _scene.reduced_motion, _toggle_motion)
        _dock = _toggle(body, L10n.text("Auto-hide dock"), _scene.auto_hide_dock, _toggle_dock)
        _dock.name = "AutoHideDock"
        _dock.disabled = _scene.dock_preference_managed()
        if DockStatus.windows_host():
            var grid := U.grid(body, 2, U.SM)
            for entry: Array in [["volume", L10n.text("Sound"), "volume"],
                    ["brightness", L10n.text("Display"), "desktop"],
                    ["wifi", L10n.text("Wi-Fi"), "wifi"], ["bluetooth", L10n.text("Bluetooth"), "bluetooth"]]:
                var action := Enamel.button(U.secondary(grid, entry[1], _settings.bind(entry[0]), entry[2], U.TOOL), false, U.SM)
                action.tooltip_text = DockStatus.host_hint(entry[0])
                U.stretch(action)
        else:
            var levels := status()
            for key in ["volume", "brightness"]:
                if key not in levels: continue
                var section := U.col(U.sheet(body, &"sandbox.panel", 0, U.SM, U.XS))
                var control := Controls.new()
                control.setup(_scene, _system)
                control.draw_level(section, key, _system.levels)
                _controls.append(control)
    set_process(not _controls.is_empty())


func _settings(key: String) -> void:
    if _scene.qa_path: return
    _scene.close_panel()
    if not DockStatus.open_windows_settings(key):
        _scene.desktop.notice.emit(L10n.text("Open Windows Settings on the host computer."))


func _toggle(body: Control, label: String, on: bool, callback: Callable) -> Button:
    var row := U.row(body, U.SM)
    Enamel.label(U.wrap(U.txt(row, label, U.BODY, &"sandbox.readout")))
    var button := U.toggle(row, label, on, callback)
    Enamel.toggle(button, on)
    return button


func _toggle_motion() -> void:
    _scene.reduced_motion = not _scene.reduced_motion
    _sync_toggles()


func _toggle_dock() -> void:
    _scene.toggle_dock()
    _sync_toggles()


func toggle_fullscreen() -> void:
    _windows.fullscreen(not _windows.is_fullscreen())
    _sync_toggles()


func _sync_toggles() -> void:
    if _fullscreen: Enamel.toggle(_fullscreen, _windows.is_fullscreen())
    if _motion: Enamel.toggle(_motion, _scene.reduced_motion)
    if _dock: Enamel.toggle(_dock, _scene.auto_hide_dock)


func _calendar(body: VBoxContainer, now: Dictionary) -> void:
    _today = Vector3i(now.year, now.month, now.day)
    _time = Enamel.label(U.txt(body, "", U.CLOCK, &"sandbox.readout", U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER), true)
    Enamel.label(U.wrap(U.txt(body, L10n.date_label(now),
        U.BODY, &"sandbox.keycap", U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)))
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
            U.type_size(cell.get_child(0), U.BODY)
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
    set_process(false)
    for control in _controls: control.leave()
    _controls.clear()
    _fullscreen = null
    _motion = null
    _dock = null
    _time = null
