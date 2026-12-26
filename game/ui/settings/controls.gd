extends RefCounted
## System controls share one native job at a time. A drag keeps its own slider
## and replaces only the pending sample, even while the previous write runs.
const U := preload("res://ui/paint.gd")
const Widgets := preload("res://runtime/media/widgets.gd")
const BRICK := &"settings.warning_text"
const PROFILES := {
    "power-saver": ["Power saver", "PowerSaver", "Reduce energy use to extend battery life."],
    "balanced": ["Balanced", "PowerBalanced", "Balance performance and energy use."],
    "performance": ["Performance", "PowerPerformance", "Prioritise speed and use more power."]
}
const SESSION := {
    "lock": ["Lock", "lock", "can_lock"], "sleep": ["Sleep", "moon", "can_suspend"],
    "restart": ["Restart", "reload", "can_restart"], "shutdown": ["Shut down", "power", "can_shutdown"]
}
const LOCKERS := {
    "system": "System default", "puffin-bay": "Landside", "omarchy": "Omarchy",
    "swaylock": "Swaylock", "custom": "Custom locker"
}

var _request: Callable
var _session: Callable
var _body: VBoxContainer
var _tab := ""
var _picker := ""
var _state := {}
var _active := {}
var _pending := {}
var _drag := ""
var _delay := 0.
var _poll := 0.
var _problem := ""
var _levels := {}
var _audio := {}
var _battery: Label
var _source_title: Label
var _battery_icon: TextureRect
var _line_icon: TextureRect
var _charge: ProgressBar
var _supply: Label
var _profile: Label
var _choices: HBoxContainer
var _lock_provider: OptionButton
var _lock_hint: Label
var _actions := {}
var _status: Label
var _refresh: Button
var _quick_level := ""
var _checking_level := false


func setup(_controller, host) -> void:
    _request = host.request
    _session = host.session


func draw(parent: VBoxContainer, tab: String) -> void:
    _body = U.col(parent, U.MD)
    U.stretch(_body, true)
    _tab = tab
    _render()
    if _active.is_empty(): _read()


func draw_level(parent: VBoxContainer, key: String, current: Dictionary) -> HSlider:
    # Start with a known measurement so the popover never jumps from a loading page.
    _state = current.duplicate()
    _quick_level = key
    _checking_level = true
    _tab = "quick" if key == "volume" else "brightness"
    _body = U.col(parent,U.SM)
    _render()
    var slider: HSlider = _levels[key].bar
    slider.name = "Dock" + key.capitalize() + "Level"
    slider.focus_mode = Control.FOCUS_ALL
    U.slider_focus(slider)
    if key == "volume": _audio.quick_mute.name = "DockMute"
    # Hardware keys and other apps can change a device while the dock is
    # hidden. Do not send a relative adjustment based on a stale reading.
    if _active.is_empty(): _send({"action":"summary"})
    return slider


func leave() -> void:
    _body = null
    _quick_level = ""
    _checking_level = false
    _picker = ""
    _tab = ""
    _drag = ""
    _problem = ""
    _state.clear()
    _levels.clear()
    _audio.clear()
    _actions.clear()
    # A final sample must reach the device even if the user closes immediately.
    _delay = 0.
    _flush()


func cancel_prompt() -> bool:
    if not _picker: return false
    _picker = ""
    _render()
    return true


func tick(dt: float) -> void:
    if not is_instance_valid(_body) or not _body.is_visible_in_tree(): return
    _delay -= dt
    _poll -= dt
    if not _active.is_empty(): return
    if not _pending.is_empty():
        if _delay <= 0.: _flush()
    elif _poll <= 0. and not _picker and not _drag and not _state.is_empty():
        _send({"action":"summary"})


func _read() -> void:
    if _active.is_empty() and _pending.is_empty():
        _problem = ""
        _send({"action":"status"})


func _change(action: String, value: Variant) -> void:
    if action == "profile" and value == _state.get("profile") and not _busy(action): return
    _pending[action] = value
    _delay = 0.
    if _active.is_empty(): _flush()
    else: _sync()


func _flush() -> void:
    if not _active.is_empty() or _pending.is_empty(): return
    var key: String = _pending.keys()[0]
    var value: Variant = _pending[key]
    _pending.erase(key)
    _problem = ""
    _send({"action":key, "value":value})


func _send(args: Dictionary) -> void:
    _active = args
    if is_instance_valid(_body): _sync()
    _request.call("controls", args, _received)


func _received(result: Dictionary) -> void:
    var action: String = _active.action
    _active = {}
    _poll = 8.
    if is_instance_valid(_body):
        var first := _state.is_empty()
        if first and action != "status":
            # Reopened during an earlier write. A summary lacks device lists.
            _read()
        else:
            var available: bool = _state.get("available", false)
            if result.has("error"):
                _problem = result.error
            else:
                _state.merge(result, true)
                if _quick_level and result.has(_quick_level): _checking_level = false
            if first or available != _state.get("available", false):
                _picker = ""
                _render()
            else:
                _sync()
    if _delay <= 0.: _flush()


func _render() -> void:
    U.clear(_body)
    _levels.clear()
    _audio.clear()
    _actions.clear()
    if _tab == "quick":
        _quick_sound()
        return
    if _tab == "brightness":
        var title := L10n.text("Screen brightness")
        U.txt(_body,title,U.SMALL,U.DARK,U.HEAVY)
        var row := U.row(_body,U.SNUG)
        U.glyph(row,"sun",U.ICON,U.PINE)
        _level(row,"brightness","DockBrightnessLevel",title,L10n.text("No brightness control"))
        U.min_width(_levels.brightness.label,U.HERO)
        _status = U.trim(U.txt(_body,"",U.CAPTION,BRICK))
        _sync()
        return
    if not _state.get("available", false):
        var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
        U.stretch(panel, true)
        var empty := U.col(panel, U.MD, BoxContainer.ALIGNMENT_CENTER)
        U.glyph(U.row(empty, 0, BoxContainer.ALIGNMENT_CENTER), "volume" if _tab == "sound" else "power", U.ICON_FEATURE, U.PINE)
        var hint := L10n.text("Checking this computer…") if _state.is_empty() and not _problem else L10n.text("System controls unavailable")
        U.txt(empty, hint, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
        if _state.get("message", ""):
            U.wrap(U.txt(empty, _state.message, U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    elif _picker:
        _devices()
    elif _tab == "sound":
        _sound_card("output", L10n.text("Sound output"), "volume", "volume", "mute")
        _sound_card("input", L10n.text("Microphone"), "mic", "mic_volume", "mic_mute")
    else:
        _power()
    var footer := U.row(_body, U.GAP)
    _status = U.trim(U.txt(footer, "", U.SMALL, U.SOFT))
    _status.mouse_filter = Control.MOUSE_FILTER_PASS
    _refresh = U.button(footer, L10n.text("Refresh"), _read, U.MINT, U.PINE, "reload", U.TOOL)
    _refresh.name = "RefreshControls"
    _sync()


func _sync() -> void:
    if not _picker and _state.get("available", false):
        if _tab == "sound":
            for key: String in _audio: _sync_audio(key)
        elif _tab == "power":
            _sync_power()
        for key: String in _levels:
            var item: Dictionary = _levels[key]
            var value := int(_state.get(key, -1))
            item.bar.visible = value >= 0
            item.label.visible = value >= 0
            item.hint.visible = value < 0
            if _drag != key and value >= 0:
                if _active.get("action") == key: value = int(_active.value)
                if _pending.has(key): value = int(_pending[key])
                item.bar.set_value_no_signal(value)
                item.label.text = "%d%%" % value
    if _tab == "quick":
        var available := int(_state.get("volume", -1)) >= 0
        var mute: Button = _audio.quick_mute
        var muted: bool = _state.get("muted", false)
        mute.visible = available
        mute.disabled = _busy("mute")
        U.glyph_icon(mute,"mute" if muted else "volume",U.PINE)
        mute.tooltip_text = L10n.text("Unmute this computer") if muted else L10n.text("Mute this computer")
        mute.accessibility_name = mute.tooltip_text
        var level: Dictionary = _levels.volume
        level.bar.visible = available
        level.label.visible = available
        level.hint.visible = not available
        level.hint.text = L10n.text("Checking sound output…") if _busy("status") else L10n.text("No volume control")
    if _tab in ["quick","brightness"]:
        if _quick_level:
            _levels[_quick_level].bar.editable = not _checking_level
            if _quick_level == "volume": _audio.quick_mute.disabled = _checking_level or _busy("mute")
        _status.visible = not _problem.is_empty()
    else:
        _refresh.visible = not _picker
        _refresh.disabled = not _active.is_empty() or not _pending.is_empty()
    var hint := L10n.text("Changes apply to all apps on this computer.")
    if _tab == "power": hint = L10n.text("You’ll confirm before this computer sleeps, restarts or shuts down.")
    if _picker: hint = L10n.text("Choose the default device for this computer.")
    if not _state.get("available", false): hint = ""
    elif _active.get("action") == "status": hint = L10n.text("Reading system settings…")
    elif _active.get("action", "summary") != "summary": hint = L10n.text("Applying changes…")
    _status.name = "ControlsError" if _problem else "ControlsStatus"
    _status.text = _problem if _problem else hint
    _status.tooltip_text = _status.text
    U.font_color(_status,BRICK if _problem else U.SOFT)


func _level(row: HBoxContainer, key: String, id: String, title: String, hint: String) -> void:
    var bar := Widgets.slider(row, 0, false)
    bar.name = id
    bar.accessibility_name = title
    bar.min_value = 1. if key == "brightness" else 0.
    bar.max_value = 100.
    bar.step = 1.
    U.min_height(bar, U.TOOL)
    bar.focus_mode = Control.FOCUS_CLICK
    U.stretch(bar)
    var label := U.txt(row, "", U.LEAD, U.PINE, U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT)
    label.name = id + "Value"
    U.min_width(label, U.ROW_SM)
    _levels[key] = {"bar":bar, "label":label, "hint":U.wrap(U.txt(row, hint, U.SMALL, U.SOFT, U.REGULAR))}
    bar.drag_started.connect(func(): _drag = key)
    bar.value_changed.connect(_sample.bind(key))
    bar.drag_ended.connect(_released)


func _sample(value: float, key: String) -> void:
    _levels[key].label.text = "%d%%" % roundi(value)
    if not _pending.has(key): _delay = .12
    _pending[key] = roundi(value)


func _released(_changed: bool) -> void:
    _drag = ""
    _delay = 0.
    if not _pending.is_empty(): _flush()
    elif is_instance_valid(_body): _sync()


func _quick_sound() -> void:
    U.txt(_body, L10n.text("Device volume"), U.SMALL, U.DARK, U.HEAVY)
    var row := U.row(_body, U.SNUG)
    _audio.quick_mute = U.round_btn(row, "volume", L10n.text("Mute this computer"),
        func(): _change("mute", not _state.get("muted", false)), U.DENSE, U.FOG, U.PINE)
    _audio.quick_mute.name = "PhoneMute"
    _level(row, "volume", "PhoneVolume", L10n.text("Device volume"), "")
    U.min_height(_levels.volume.bar, U.DENSE)
    U.min_width(_levels.volume.label, U.HERO)
    _status = U.trim(U.txt(_body, "", U.CAPTION, BRICK))
    _sync()


func _sound_card(key: String, title: String, icon: String, level: String, mute: String) -> void:
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    var card := U.col(panel, U.XL, BoxContainer.ALIGNMENT_CENTER)
    var header := U.row(card)
    U.glyph(U.sheet(header, U.MINT if key == "output" else U.SEA, U.R_CARD, U.MD, U.MD), icon, U.ICON_LG, U.PINE)
    var text := U.col(header, U.TIGHT)
    U.stretch(text)
    var heading := U.row(text, U.GAP)
    U.txt(heading, title, U.HEADING, U.DARK, U.HEAVY)
    var muted := U.badge(heading, L10n.text("Muted"), &"settings.warning_background", BRICK, U.CAPTION)
    var device := U.trim(U.txt(text, "", U.SMALL, U.SOFT, U.REGULAR))
    device.name = "System" + key.capitalize() + "Name"
    device.mouse_filter = Control.MOUSE_FILTER_PASS
    var choose := U.button(header, _device_picker_title(key), _pick.bind(key), U.MINT, U.PINE, "down", U.TOOL)
    choose.name = "System" + key.capitalize()
    choose.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    var row := U.row(card, U.LG)
    var id := "System" if key == "output" else "SystemMic"
    _level(row, level, id + "Volume", title + L10n.text(" level"), "")
    var toggle := U.button(row, "", Callable(), U.FOG, U.DARK, "", U.TOOL)
    toggle.name = id + "Mute"
    U.min_width(toggle, U.NORMAL)
    toggle.pressed.connect(func(): _change(mute, not _state.get(mute + "d", false)))
    _audio[key] = {"level":level, "mute":mute, "device":device, "choose":choose, "toggle":toggle, "muted":muted}


func _busy(key: String) -> bool:
    return _active.get("action") == key or _pending.has(key)


func _sync_audio(key: String) -> void:
    var card: Dictionary = _audio[key]
    var devices: Array = _state.get(key + "s", [])
    var found := int(_state.get(card.level, -1)) >= 0
    var title := L10n.text("System default") if found else L10n.text("No default device")
    for entry: Dictionary in devices:
        if entry.id == _state.get(key):
            title = _name(entry)
            break
    card.device.text = title
    card.device.tooltip_text = title
    card.choose.disabled = devices.is_empty() or _busy(key)
    _levels[card.level].bar.editable = found and not _busy(key)
    if not found:
        var hint := L10n.text("Connect speakers or headphones, then refresh.") if key == "output" else L10n.text("Connect a microphone, then refresh.")
        _levels[card.level].hint.text = hint if devices.is_empty() else L10n.text("Choose a device to check its volume controls.")
    var muted: bool = _state.get(card.mute + "d", false)
    card.muted.visible = muted and found
    card.toggle.visible = found
    card.toggle.disabled = _busy(key) or _busy(card.mute)
    card.toggle.text = L10n.text("Unmute") if muted else L10n.text("Mute")
    card.toggle.accessibility_name = card.toggle.text + " " + key


func _name(entry: Dictionary) -> String:
    return str(entry.get("name", entry.id)).replace("\n", " ").replace("\r", " ")


func _pick(key: String) -> void:
    _picker = key
    _render()


func _device_picker_title(key: String) -> String:
    return L10n.text("Choose output") if key == "output" else L10n.text("Choose input")


func _devices() -> void:
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    var card := U.col(panel, U.MD)
    var header := U.row(card)
    U.round_btn(header, "back", L10n.text("Back to sound"), cancel_prompt, U.TOOL).name = "CancelDevice"
    U.txt(header, _device_picker_title(_picker), U.HEADING, U.DARK, U.HEAVY)
    var list := U.col(U.scroll(card), U.SM)
    U.stretch(list)
    var devices: Array = _state[_picker + "s"]
    for i in devices.size():
        var entry: Dictionary = devices[i]
        var current: bool = entry.id == _state.get(_picker)
        var icon := "volume" if _picker == "output" else "mic"
        var button := U.button(list, _name(entry), _choose.bind(entry.id), U.MINT if current else U.FOG,
            U.PINE if current else U.DARK, "check" if current else icon, U.ACTION)
        button.name = "System" + _picker.capitalize() + str(i)
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.clip_text = true
        button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        button.tooltip_text = _name(entry)


func _choose(id: String) -> void:
    var key := _picker
    cancel_prompt()
    if id != _state.get(key): _change(key, id)


func _power() -> void:
    var row := U.row(_body)
    U.stretch(row, true)
    var battery := U.sheet(row, U.WHITE, U.R_GROUP, U.XL, U.LG)
    battery.custom_minimum_size.x = 262
    var left := U.col(battery, U.SM, BoxContainer.ALIGNMENT_CENTER)
    var heading := U.row(left, U.SM)
    _battery_icon = U.glyph(heading, "battery", U.ICON_LG, U.PINE)
    _line_icon = U.glyph(heading, "power", U.ICON_LG, U.PINE)
    _source_title = U.txt(heading, "", U.LEAD, U.DARK, U.HEAVY)
    _battery = U.txt(heading, "", U.HEADING, U.PINE, U.HEAVY, HORIZONTAL_ALIGNMENT_RIGHT)
    U.stretch(_battery)
    _battery.name = "SystemBattery"
    _charge = U.progress_bar(left, U.GAP)
    _supply = U.trim(U.txt(left, "", U.SMALL, U.SOFT))
    _supply.name = "SystemPowerSource"
    var screen := U.sheet(row, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(screen)
    var right := U.col(screen, U.MD, BoxContainer.ALIGNMENT_CENTER)
    var title := U.row(right, U.GAP)
    U.glyph(title, "sun", U.ICON_LG, U.PINE)
    U.txt(title, L10n.text("Screen brightness"), U.LEAD, U.DARK, U.HEAVY)
    _level(U.row(right), "brightness", "SystemBrightness", L10n.text("Screen brightness"),
        L10n.text("Use the brightness controls on your display."))
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    var profiles := U.col(panel, U.LG, BoxContainer.ALIGNMENT_CENTER)
    var line := U.row(profiles, U.GAP)
    U.glyph(line, "settings", U.ICON_LG, U.PINE)
    U.txt(line, L10n.text("Power profile"), U.LEAD, U.DARK, U.HEAVY)
    _profile = U.trim(U.txt(line, "", U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_RIGHT))
    _profile.name = "SystemPowerProfile"
    _choices = U.row(profiles, U.SM)
    var lock_panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.GAP)
    var lock_row := U.col(lock_panel, U.XS)
    var lock_line := U.row(lock_row, U.SM)
    U.glyph(lock_line, "lock", U.ICON_LG, U.PINE)
    var lock_title := U.txt(lock_line, L10n.text("Lock screen"), U.LEAD, U.DARK, U.HEAVY)
    U.stretch(lock_title)
    _lock_provider = U.dropdown(lock_line, L10n.text("Lock screen"))
    _lock_provider.name = "LockScreenProvider"
    _lock_provider.item_selected.connect(_choose_locker)
    _lock_hint = U.wrap(U.txt(lock_row, "", U.SMALL, U.SOFT))
    var buttons := U.row(_body, U.GAP)
    for action: String in SESSION:
        var info: Array = SESSION[action]
        var danger := action == "shutdown"
        var button := U.button(buttons, L10n.text(info[0]), _session.bind(action), &"settings.warning_background" if danger else U.FOG,
            BRICK if danger else U.DARK, info[1], U.ACTION)
        U.stretch(button)
        button.name = "Session" + action.capitalize()
        _actions[action] = button


func _sync_power() -> void:
    var level := int(_state.get("battery", -1))
    _source_title.text = L10n.text("Battery") if level >= 0 else L10n.text("Power source")
    _battery_icon.visible = level >= 0
    _line_icon.visible = level < 0
    _battery.text = "%d%%" % level if level >= 0 else ""
    _charge.visible = level >= 0
    U.progress_to(_charge, level)
    var status: String = _state.get("battery_status", "")
    var plugged: bool = _state.get("ac") == true
    if level < 0: status = L10n.text("AC power") if plugged else L10n.text("No battery detected")
    elif status in ["", "Unknown"]: status = L10n.text("Plugged in") if plugged else L10n.text("Charge remaining")
    elif plugged and status != "Charging": status = L10n.text("Plugged in · ") + status.to_lower()
    elif status == "Discharging": status = L10n.text("On battery")
    _supply.text = status
    _supply.tooltip_text = status
    _charge.add_theme_stylebox_override("fill", U.plate(U.CORAL if level <= 15 else &"slider_fill", U.R_TRACK))
    for action: String in _actions:
        var button: Button = _actions[action]
        button.disabled = not _state.get(SESSION[action][2], false)
        button.tooltip_text = L10n.text("Unavailable in this session") if button.disabled else ""
    _sync_locker()
    var profiles: Array = _state.get("profiles", [])
    var current: String = _state.get("profile", "")
    # Keep profile buttons under the pointer during brightness updates.
    if _choices.get_meta("options", []) == [profiles, current]: return
    _choices.set_meta("options", [profiles, current])
    U.clear(_choices)
    _choices.visible = not profiles.is_empty()
    _profile.text = L10n.text("Power profiles unavailable") if profiles.is_empty() else ""
    for key: String in PROFILES:
        if key not in profiles: continue
        var info: Array = PROFILES[key]
        var selected := current == key
        var button := U.button(_choices, L10n.text(info[0]), _change.bind("profile", key), U.PINE if selected else U.FOG,
            U.WHITE if selected else U.DARK, "check" if selected else "", U.TOOL)
        U.stretch(button)
        button.name = info[1]
        button.tooltip_text = L10n.text(info[2])
        if selected: _profile.text = button.tooltip_text


func _choose_locker(index: int) -> void:
    var provider: String = _lock_provider.get_item_metadata(index)
    _change("lock_provider", provider)


func _sync_locker() -> void:
    var state: Variant = _state.get("lock_screen")
    var providers: Array = state.get("providers", []) if state is Dictionary else []
    var current: String = state.get("provider", "system") if state is Dictionary else "system"
    var options := [providers, "" if current in providers else current]
    if _lock_provider.get_meta("options", []) != options:
        _lock_provider.set_meta("options", options)
        _lock_provider.clear()
        for provider: String in LOCKERS:
            if provider != current and provider not in providers: continue
            _lock_provider.add_item(L10n.text(LOCKERS[provider]))
            _lock_provider.set_item_metadata(_lock_provider.item_count - 1, provider)
            _lock_provider.set_item_disabled(_lock_provider.item_count - 1, provider not in providers)
    for index in _lock_provider.item_count:
        if _lock_provider.get_item_metadata(index) == current:
            _lock_provider.select(index)
            break
    _lock_provider.disabled = providers.size() < 2 or _busy("lock_provider")
    if _busy("lock_provider"):
        _lock_hint.text = L10n.text("Changing the lock screen…")
    elif providers.is_empty():
        _lock_hint.text = L10n.text("Lock screen choices require a local Linux Wayland session.")
    elif "puffin-bay" not in providers:
        _lock_hint.text = L10n.text("Landside requires Wayland session locking and a Linux password policy.")
    else:
        _lock_hint.text = L10n.text("Used by the game and by Linux shortcuts and lid actions connected to Landside.")
