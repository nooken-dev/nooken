extends RefCounted
## The live display follows the same local clock as the HUD. The bridge
## owns system changes and reports the settings the machine actually uses.
const U := preload("res://ui/paint.gd")
const BRICK := &"settings.warning_text"
const DAYS := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS := ["January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"]

var _request: Callable
var _authorize: Callable
var _body: VBoxContainer
var _state := {}
var _task := {}
var _prompt := ""
var _problem := ""
var _retry := {}
var _zones := []
var _matches := PackedStringArray()
var _date: Label
var _time: Label
var _last_second := -1
var _draft_date := ""
var _draft_time := ""


func setup(_controller, host) -> void:
    _request = host.request
    _authorize = host.authorize


func draw(parent: VBoxContainer) -> void:
    _body = U.col(parent, 12)
    U.stretch(_body, true)
    if _task.is_empty(): _send({"action":"status"})
    else: _render()


func leave() -> void:
    _body = null
    _state = {}
    _problem = ""
    _clear_prompt()


func _clear_prompt() -> void:
    _prompt = ""
    _zones = []
    _matches.clear()
    _draft_date = ""
    _draft_time = ""
    _retry = {}


func cancel_prompt() -> bool:
    if not _prompt: return false
    _clear_prompt()
    _problem = ""
    _render()
    return true


func tick(_dt: float) -> void:
    if not is_instance_valid(_body) or not is_instance_valid(_time): return
    var second := int(Time.get_unix_time_from_system())
    if second == _last_second: return
    _last_second = second
    var now := Time.get_datetime_dict_from_system()
    _time.text = "%02d:%02d:%02d" % [now.hour, now.minute, now.second]
    _date.text = "%s, %d %s %d" % [DAYS[now.weekday], now.day, MONTHS[now.month-1], now.year]


func _send(args: Dictionary) -> void:
    if not _task.is_empty(): return
    _task = args
    _prompt = ""
    _problem = ""
    _render()
    _request.call("clock", args, _received.bind(_body.get_instance_id()))


func _received(result: Dictionary, page_id: int) -> void:
    var args := _task
    _task = {}
    if not is_instance_valid(_body): return
    if page_id != _body.get_instance_id():
        # Never reopen a prompt from an earlier visit.
        _send({"action":"status"})
        return
    if result.has("error"):
        _problem = result.error
        if args.action == "time": _prompt = "manual"
    elif result.get("needs_auth", false):
        _retry = args
        _prompt = "auth"
    elif args.action == "zones":
        _zones = result.zones
        _prompt = "zones"
    else:
        _state = result
        _clear_prompt()
    _render()


func _render() -> void:
    U.clear(_body)
    _time = null
    if _prompt == "zones":
        _picker()
    elif _prompt == "auth":
        _approval()
    elif _prompt == "manual":
        _editor()
    else:
        _overview()


func _overview() -> void:
    var busy := not _task.is_empty()
    var automatic: bool = _state.get("ntp", false)
    var header := U.sheet(_body, U.WHITE, 26, 22, 16, 0)
    U.stretch(header, true)
    var line := U.row(header, 18)
    var icon := U.sheet(line, U.MINT, 28, 18, 18, 0)
    icon.size_flags_vertical = U.MID
    U.glyph(icon, "history", 42, U.PINE)
    var clock := U.col(line, -6, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(clock)
    _time = U.txt(clock, "", 47, U.DARK, 960)
    _time.name = "LocalTime"
    _date = U.txt(clock, "", 18, U.SOFT, 800)
    _date.name = "LocalDate"
    _last_second = -1
    tick(0.)
    var hint := "Changes apply to all apps on this computer."
    if not _state.is_empty():
        var manual := U.button(line, "Set manually", _manual, U.MINT, U.PINE, "edit", 46, 16, 16, 17)
        manual.name = "SetClock"
        manual.disabled = busy or automatic
        if automatic:
            hint = "Turn off automatic time to set the clock manually."
            manual.tooltip_text = hint
        var zone := _setting("location", "Time zone", _state.timezone.replace("_", " "), "ClockZone")
        var choose := U.button(zone, "Change zone", _send.bind({"action":"zones"}),
            U.MINT, U.PINE, "find", 44, 16, 16, 17)
        choose.name = "ChooseZone"
        choose.disabled = busy
        var detail := "Off · The clock is set manually."
        if not _state.can_ntp: detail = "No network time service is available."
        elif automatic:
            detail = "On · Synchronized with network time." if _state.synchronized else "On · Waiting to synchronize."
        var ntp := _setting("browser", "Automatic time", detail, "ClockSync")
        var toggle := U.button(ntp, "Turn off" if automatic else "Turn on",
            _send.bind({"action":"ntp", "value":not automatic}),
            U.FOG if automatic else U.PINE, U.DARK if automatic else U.WHITE, "", 44, 18, 16, 17)
        toggle.name = "ClockNtp"
        toggle.disabled = busy or not _state.can_ntp
    match _task.get("action", ""):
        "status": hint = "Reading clock settings…"
        "zones": hint = "Loading time zones…"
        "": pass
        _: hint = "Applying changes…"
    var footer := U.row(_body, 10)
    var status := U.trim(U.txt(footer, _problem if _problem else hint, 16, BRICK if _problem else U.SOFT, 770))
    status.name = "ClockError" if _problem else "ClockStatus"
    status.mouse_filter = Control.MOUSE_FILTER_PASS
    status.tooltip_text = status.text
    var refresh := U.button(footer, "Refresh", _send.bind({"action":"status"}), U.MINT, U.PINE, "reload", 39, 13, 14, 16)
    refresh.name = "RefreshClock"
    refresh.disabled = busy


func _setting(icon: String, title: String, detail: String, id: String) -> HBoxContainer:
    var panel := U.sheet(_body, U.WHITE, 26, 22, 14, 0)
    U.stretch(panel, true)
    var row := U.row(panel, 14)
    U.glyph(row, icon, 28, U.PINE)
    var text := U.col(row, -1, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    U.txt(text, title, 21, U.DARK, 930)
    var info := U.trim(U.txt(text, detail, 17, U.SOFT, 740))
    info.name = id
    info.tooltip_text = detail
    return row


func _panel(align := BoxContainer.ALIGNMENT_CENTER) -> VBoxContainer:
    var panel := U.sheet(_body, U.WHITE, 26, 22, 18, 0)
    U.stretch(panel, true)
    return U.col(panel, 15, align)


func _picker() -> void:
    var card := _panel(BoxContainer.ALIGNMENT_BEGIN)
    var header := U.row(card, 12)
    U.round_btn(header, "back", "Back to clock", cancel_prompt, 40).name = "CancelClock"
    U.txt(header, "Choose a time zone", 23, U.DARK, 930)
    var search := U.input(header, "Search by region or city")
    search.name = "ZoneSearch"
    search.grab_focus.call_deferred()
    var scroll := U.scroll(card)
    var list := U.col(scroll, 8)
    U.stretch(list)
    var bar := scroll.get_v_scroll_bar()
    bar.value_changed.connect(func(value):
        if value + bar.page >= bar.max_value - 150: _more(list))
    search.text_changed.connect(_filter.bind(list))
    _filter("", list)


func _filter(query: String, list: VBoxContainer) -> void:
    _matches.clear()
    U.clear(list)
    list.get_parent().scroll_vertical = 0
    query = query.strip_edges().replace(" ", "_")
    for zone: String in _zones:
        if query.is_empty() or zone.findn(query) >= 0: _matches.append(zone)
    if _matches.is_empty():
        U.txt(list, "No matching time zones", 18, U.SOFT, 790, HORIZONTAL_ALIGNMENT_CENTER)
    else:
        _more(list)


func _more(list: VBoxContainer) -> void:
    # Search every installed zone, but make buttons only as the list scrolls.
    var start := list.get_child_count()
    for index in range(start, mini(start + 24, _matches.size())):
        var zone := _matches[index]
        var current: bool = zone == _state.timezone
        var button := U.button(list, zone.replace("_", " "), _choose.bind(zone),
            U.MINT if current else U.FOG, U.PINE if current else U.DARK,
            "check" if current else "location", 46, 16, 15, 17)
        button.name = "TimeZone" + str(index)
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.tooltip_text = zone


func _choose(zone: String) -> void:
    if zone == _state.timezone: cancel_prompt()
    else: _send({"action":"timezone", "value":zone})


func _manual() -> void:
    var now := Time.get_datetime_string_from_system(false, true)
    _draft_date = now.get_slice(" ", 0)
    _draft_time = now.get_slice(" ", 1)
    _problem = ""
    _prompt = "manual"
    _render()


func _editor() -> void:
    var card := _panel()
    U.txt(card, "Set date and time", 26, U.DARK, 940, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(card, "Local time in " + _state.timezone.replace("_", " "), 18, U.SOFT, 760, HORIZONTAL_ALIGNMENT_CENTER)
    var fields := U.row(U.pad(card, 90, 8), 14)
    var date := U.col(fields, 6)
    var time := U.col(fields, 6)
    U.stretch(date)
    U.stretch(time)
    U.txt(date, "Date · YYYY-MM-DD", 16, U.PINE, 890)
    U.txt(time, "Time · HH:MM:SS", 16, U.PINE, 890)
    var day := U.input(date, "YYYY-MM-DD", _draft_date)
    day.name = "ClockDate"
    var hour := U.input(time, "HH:MM:SS", _draft_time)
    hour.name = "ClockTime"
    day.text_submitted.connect(func(_text): hour.grab_focus())
    day.grab_focus.call_deferred()
    hour.text_submitted.connect(func(_text): _apply(day, hour))
    if _problem:
        U.wrap(U.txt(card, _problem, 17, BRICK, 780, HORIZONTAL_ALIGNMENT_CENTER)).name = "ClockError"
    var actions := U.row(card, 10, BoxContainer.ALIGNMENT_CENTER)
    U.button(actions, "Cancel", cancel_prompt).name = "CancelClock"
    U.button(actions, "Set time", _apply.bind(day, hour), U.PINE, U.WHITE, "check").name = "ApplyClock"


func _apply(day: LineEdit, hour: LineEdit) -> void:
    _draft_date = day.text.strip_edges()
    _draft_time = hour.text.strip_edges()
    var value := _draft_date + " " + _draft_time
    if _draft_time.length() == 5: value += ":00"
    _send({"action":"time", "value":value})


func _approval() -> void:
    var card := _panel()
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "lock", 40, U.PINE)
    var title := ""
    match _retry.action:
        "timezone": title = "Set the time zone to %s?" % _retry.value.replace("_", " ")
        "time": title = "Set local time to %s?" % _retry.value
        "ntp": title = "Turn on automatic time?" if _retry.value else "Turn off automatic time?"
    U.wrap(U.txt(card, title, 25, U.DARK, 940, HORIZONTAL_ALIGNMENT_CENTER))
    U.wrap(U.txt(card, "The system couldn’t apply this change. Try again as an administrator in Terminal, then refresh the clock.",
        18, U.SOFT, 750, HORIZONTAL_ALIGNMENT_CENTER))
    var actions := U.row(card, 10, BoxContainer.ALIGNMENT_CENTER)
    U.button(actions, "Cancel", cancel_prompt).name = "CancelClock"
    U.button(actions, "Open Terminal", _confirm, U.PINE, U.WHITE, "terminal").name = "AuthorizeClock"


func _confirm() -> void:
    var args := _retry
    cancel_prompt()
    _authorize.call("clock", args)
