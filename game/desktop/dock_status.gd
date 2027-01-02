extends RefCounted
## A dock reads the same clock and device state as the HUD and Settings. Host-owned
## controls are launchers, never synthetic readings or a second audio mixer.
const U = preload("res://ui/paint.gd")
const Items = preload("res://desktop/dock_items.gd")
const Platform = preload("res://desktop/platform.gd")
const ITEMS := ["wifi","bluetooth","volume","brightness","battery","clock"]
const LEVELS := ["volume","brightness","battery"]
const HOST_PAGES := {
    "wifi":"network-wifi", "bluetooth":"bluetooth", "volume":"sound",
    "brightness":"display", "clock":"dateandtime", "power":"powersleep"
}
const EXPLORER := "/mnt/c/Windows/explorer.exe"

var _dock
var _app
var _buttons := {}
var _controls := preload("res://ui/settings/controls.gd").new()
var _open := false
var _next := 0
var _time := ""
var _network := ""
var _devices_pending := false


func setup(dock) -> void:
    _dock = dock
    _app = dock.space.desk.app


static func windows_host() -> bool:
    return OS.get_name() == "Windows" or (OS.get_name() == "Linux" and not Platform.computer_settings())


static func item_label(key: String) -> String:
    if key == "brightness" and windows_host(): return L10n.text("Display")
    return L10n.text(Items.CONTROLS[key][0])


static func host_hint(key: String) -> String:
    var title := item_label(key)
    if key == "volume": title = L10n.text("Sound")
    if key == "clock": title = L10n.text("Date & time")
    return L10n.text("Open Windows %s settings") % title


func _available(key: String) -> bool:
    if windows_host(): return HOST_PAGES.has(key)
    if key not in LEVELS: return true
    if not _app.modules.has("options"): return false
    var state: Dictionary = _app.modules.options.system.levels
    return state.get("available",false) and state.get(key,-1) >= 0


func begin() -> void:
    _devices_pending = false
    _buttons.clear()
    _next = 0
    _time = ""
    _network = ""


func button(row: Control, key: String) -> void:
    if not _available(key): return
    var name: String = "Dock" + key.capitalize()
    var hint := host_hint(key) if windows_host() else item_label(key)
    var control: Button
    if key == "clock":
        control = U.button(row,"",_activate.bind(key),U.CLEAR,U.INK,"",_dock.item_size,U.XS,U.R_CHIP,
            _dock.caption_size if _dock.compact else U.SMALL,true,"",true)
        control.name = name
        U.reserve_labels(control,["00:00","08:08","23:59"],U.MINI)
        control.set_meta(&"clock_hint",hint)
        _clock(control)
    else:
        control = _dock._tool(row,name,Items.CONTROLS[key][1],"",hint,_activate.bind(key))
        if key in LEVELS and not windows_host(): _reading(control,key)
    _buttons[key] = control


func tick(dt: float) -> void:
    if _open: _controls.tick(dt)
    if _devices_pending and _can_rebuild(): _update_devices()
    var now := Time.get_ticks_msec()
    if now < _next: return
    _next = now + 1000
    if _buttons.has("clock"): _clock(_buttons.clock)
    if windows_host(): return
    if _buttons.has("wifi"): _wifi(_buttons.wifi)
    if not _app.modules.has("options") or not LEVELS.any(func(key): return key in _dock.items): return
    var system = _app.modules.options.system
    if not system.levels_changed.is_connected(_update_devices):
        system.levels_changed.connect(_update_devices,CONNECT_DEFERRED)
    if not _open: system.sample_levels()


# A task-only refresh must still show the clock and readings a new shelf would
# display. Leave changes in the set of devices to the normal layout pass.
func refresh_existing() -> bool:
    if not windows_host(): _read_levels()
    if _devices_pending: return false
    _next = 0
    _time = ""
    if _buttons.has("clock"): _clock(_buttons.clock)
    return true


func _read_levels() -> void:
    _devices_pending = false
    for key: String in LEVELS:
        if key not in _dock.items: continue
        if _available(key) != _buttons.has(key):
            _devices_pending = true
        elif _buttons.has(key):
            _reading(_buttons[key],key)


func _update_devices() -> void:
    if not is_instance_valid(_dock) or not _dock.is_inside_tree(): return
    _read_levels()
    if _dock.companion: _dock.companion.request_frame()
    if _devices_pending and _can_rebuild():
        _dock._last = ""
        _dock.refresh()


func _can_rebuild() -> bool:
    # A device arriving between press and release must not replace the
    # target. Let open menus finish unless their own device went away.
    if _dock._captured: return false
    return not is_instance_valid(_dock.menu) or (_open and not keep_menu(_dock.menu))


func _clock(control: Button) -> void:
    var now: Dictionary = _app.ui.local_datetime()
    var time := "%02d:%02d" % [now.hour,now.minute]
    if _time == time: return
    _time = time
    control.text = time
    control.tooltip_text = L10n.date_label(now,true) + "\n" + control.get_meta(&"clock_hint")
    control.accessibility_name = time + " · " + control.tooltip_text
    if _dock.companion: _dock.companion.request_frame()


func _wifi(control: Button) -> void:
    # Reuse the captive-portal watcher. Merely showing the dock never starts a scan.
    var state: String = _app.ui.wifi_signin.connectivity
    if state == _network: return
    _network = state
    var hint := L10n.text("Wi-Fi")
    match state:
        "none": hint += " · " + L10n.text("Disconnected")
        "full": hint += " · " + L10n.text("Connected")
        "portal": hint += " · " + L10n.text("Sign in")
        "limited": hint += " · " + L10n.text("Limited connection")
    U.glyph_icon(control,"wifi_off" if state == "none" else "wifi",U.INK)
    control.tooltip_text = hint
    control.accessibility_name = hint
    if _dock.companion: _dock.companion.request_frame()


func _reading(control: Button, key: String) -> void:
    var state: Dictionary = _app.modules.options.system.levels
    var hint := L10n.text(Items.CONTROLS[key][0]) + " · %d%%" % int(state[key])
    if key == "volume":
        var muted: bool = state.get("muted",false)
        U.glyph_icon(control,"mute" if muted else "volume",U.INK)
        if muted: hint += " · " + L10n.text("Muted")
    elif key == "battery":
        var level := int(state.battery)
        var charging: bool = state.get("battery_status") == "Charging"
        var icon := "battery_low" if level <= 30 else ("battery_half" if level <= 70 else "battery")
        U.glyph_icon(control,"battery_charging" if charging else icon,U.INK)
        if charging or state.get("ac") == true: hint += " · " + L10n.text("Plugged in")
        elif state.get("battery_status") == "Discharging": hint += " · " + L10n.text("On battery")
    control.tooltip_text = hint
    control.accessibility_name = hint


func _activate(key: String) -> void:
    if windows_host():
        _dock.dismiss()
        _host_page(key)
    elif key in ["wifi","bluetooth"]:
        _page("connections",{"radio":key})
    elif key in ["clock","battery"]:
        _page("system_panel",{"tab":"clock" if key == "clock" else "power"})
    elif _available(key) and _dock._menu("Dock"+key.capitalize()+"Menu",U.LIMIT):
        _open = true
        _dock.menu.set_meta(&"device",key)
        var body := U.col(_dock.menu,U.GAP)
        var system = _app.modules.options.system
        _controls.setup(_app,system)
        var slider := _controls.draw_level(body,key,system.levels)
        var sound := key == "volume"
        var more := U.button(body,L10n.text("Sound settings") if sound else L10n.text("Power settings"),
            _page.bind("system_panel",{"tab":"sound" if sound else "power"}),U.MINT,U.PINE,"settings",U.COMPACT)
        more.name = "DockDeviceSettings"
        _dock._position_menu(_buttons[key])
        _dock._focus_menu(slider)


func keep_menu(menu: Control) -> bool:
    var key: String = menu.get_meta(&"device","")
    return _open and key in _dock.items and _available(key)


func close() -> void:
    if not _open: return
    _open = false
    _controls.leave()
    _next = 0


func _page(page: String, args: Dictionary) -> void:
    _dock.dismiss()
    if _dock.companion: _dock.companion.open_page(page,args)
    else: _app.open(page,args)


func _host_page(key: String) -> void:
    if _app.service.qa or not HOST_PAGES.has(key): return
    if not open_windows_settings(key):
        _app.toast(L10n.text("Open Windows Settings on the host computer."),"help")


static func open_windows_settings(key: String) -> bool:
    if not windows_host() or not HOST_PAGES.has(key): return false
    # Launch only a built-in settings URI on a deliberate click. No shell or
    # command text supplied by the profile, plugin or hosted application.
    var uri: String = "ms-settings:" + HOST_PAGES[key]
    if OS.get_name() == "Windows":
        return OS.shell_open(uri) == OK
    return FileAccess.file_exists(EXPLORER) and OS.create_process(EXPLORER,[uri]) > 0
