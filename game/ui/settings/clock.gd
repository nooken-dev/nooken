extends RefCounted
## The live display follows the same local clock as the HUD. The bridge
## owns system changes and reports the settings the machine actually uses.
const U := preload("res://ui/paint.gd")
const BRICK := &"settings.warning_text"

var _request: Callable
var _authorize: Callable
var _local_datetime: Callable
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


func setup(controller, host) -> void:
    _request = host.request
    _authorize = host.authorize
    _local_datetime = controller.ui.local_datetime


func draw(parent: VBoxContainer) -> void:
    _body = U.col(parent, U.MD)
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
    var now: Dictionary = _local_datetime.call()
    _time.text = "%02d:%02d:%02d" % [now.hour, now.minute, now.second]
    _date.text = L10n.date_label(now)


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
    var header := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(header, true)
    var line := U.row(header, U.LG)
    var icon := U.sheet(line, U.MINT, U.R_DIALOG, U.LG, U.LG)
    icon.size_flags_vertical = U.MID
    U.glyph(icon, "history", U.ICON_FEATURE, U.PINE)
    var clock := U.col(line, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(clock)
    _time = U.txt(clock, "", U.CLOCK, U.DARK, U.HEAVY)
    _time.name = "LocalTime"
    _date = U.txt(clock, "", U.BODY, U.SOFT)
    _date.name = "LocalDate"
    _last_second = -1
    tick(0.)
    var hint := L10n.text("Changes apply to all apps on this computer.")
    if not _state.is_empty():
        var manual := U.button(line, L10n.text("Set manually"), _manual, U.MINT, U.PINE, "edit", U.TOOL)
        manual.name = "SetClock"
        manual.disabled = busy or automatic
        if automatic:
            hint = L10n.text("Turn off automatic time to set the clock manually.")
            manual.tooltip_text = hint
        var zone := _setting("location", L10n.text("Time zone"), _state.timezone.replace("_", " "), "ClockZone")
        var choose := U.button(zone, L10n.text("Change zone"), _send.bind({"action":"zones"}),
            U.MINT, U.PINE, "find", U.TOOL)
        choose.name = "ChooseZone"
        choose.disabled = busy
        var detail := L10n.text("Off · The clock is set manually.")
        if not _state.can_ntp: detail = L10n.text("No network time service is available.")
        elif automatic:
            detail = L10n.text("On · Synchronized with network time.") if _state.synchronized else L10n.text("On · Waiting to synchronize.")
        var ntp := _setting("browser", L10n.text("Automatic time"), detail, "ClockSync")
        var toggle := U.button(ntp, L10n.text("Turn off") if automatic else L10n.text("Turn on"),
            _send.bind({"action":"ntp", "value":not automatic}),
            U.FOG if automatic else U.PINE, U.DARK if automatic else U.WHITE, "", U.TOOL)
        toggle.name = "ClockNtp"
        toggle.disabled = busy or not _state.can_ntp
    match _task.get("action", ""):
        "status": hint = L10n.text("Reading clock settings…")
        "zones": hint = L10n.text("Loading time zones…")
        "": pass
        _: hint = L10n.text("Applying changes…")
    var footer := U.row(_body, U.GAP)
    var status := U.trim(U.txt(footer, _problem if _problem else hint, U.SMALL, BRICK if _problem else U.SOFT))
    status.name = "ClockError" if _problem else "ClockStatus"
    status.mouse_filter = Control.MOUSE_FILTER_PASS
    status.tooltip_text = status.text
    var refresh := U.button(footer, L10n.text("Refresh"), _send.bind({"action":"status"}), U.MINT, U.PINE, "reload", U.TOOL)
    refresh.name = "RefreshClock"
    refresh.disabled = busy


func _setting(icon: String, title: String, detail: String, id: String) -> HBoxContainer:
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.MD)
    U.stretch(panel, true)
    var row := U.row(panel)
    U.glyph(row, icon, U.ICON_LG, U.PINE)
    var text := U.col(row, U.TIGHT, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    U.txt(text, title, U.LEAD, U.DARK, U.HEAVY)
    var info := U.trim(U.txt(text, detail, U.SMALL, U.SOFT, U.REGULAR))
    info.name = id
    info.tooltip_text = detail
    return row


func _panel(align := BoxContainer.ALIGNMENT_CENTER) -> VBoxContainer:
    var panel := U.sheet(_body, U.WHITE, U.R_GROUP, U.XL, U.LG)
    U.stretch(panel, true)
    return U.col(panel, U.LG, align)


func _picker() -> void:
    var card := _panel(BoxContainer.ALIGNMENT_BEGIN)
    var header := U.row(card)
    U.round_btn(header, "back", L10n.text("Back to clock"), cancel_prompt, U.TOOL).name = "CancelClock"
    U.txt(header, L10n.text("Choose a time zone"), U.HEADING, U.DARK, U.HEAVY)
    var search := U.input(header, L10n.text("Search by region or city"))
    search.name = "ZoneSearch"
    search.grab_focus.call_deferred()
    var scroll := U.scroll(card)
    var list := U.col(scroll, U.SM)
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
        U.txt(list, L10n.text("No matching time zones"), U.BODY, U.SOFT, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)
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
            "check" if current else "location", U.TOOL)
        button.name = "TimeZone" + str(index)
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.tooltip_text = zone


func _choose(zone: String) -> void:
    if zone == _state.timezone: cancel_prompt()
    else: _send({"action":"timezone", "value":zone})


func _manual() -> void:
    var now := Time.get_datetime_string_from_unix_time(Time.get_unix_time_from_datetime_dict(_local_datetime.call()), true)
    _draft_date = now.get_slice(" ", 0)
    _draft_time = now.get_slice(" ", 1)
    _problem = ""
    _prompt = "manual"
    _render()


func _editor() -> void:
    var card := _panel()
    U.txt(card, L10n.text("Set date and time"), U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(card, L10n.text("Local time in ") + _state.timezone.replace("_", " "), U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    var fields := U.row(U.pad(card, U.GUTTER, U.SM))
    var date := U.col(fields, U.SNUG)
    var time := U.col(fields, U.SNUG)
    U.stretch(date)
    U.stretch(time)
    U.txt(date, L10n.text("Date · YYYY-MM-DD"), U.SMALL, U.PINE, U.HEAVY)
    U.txt(time, L10n.text("Time · HH:MM:SS"), U.SMALL, U.PINE, U.HEAVY)
    var day := U.input(date, L10n.text("YYYY-MM-DD"), _draft_date)
    day.name = "ClockDate"
    var hour := U.input(time, L10n.text("HH:MM:SS"), _draft_time)
    hour.name = "ClockTime"
    day.text_submitted.connect(func(_text): hour.grab_focus())
    day.grab_focus.call_deferred()
    hour.text_submitted.connect(func(_text): _apply(day, hour))
    if _problem:
        U.wrap(U.txt(card, _problem, U.SMALL, BRICK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER)).name = "ClockError"
    var actions := U.row(card, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.button(actions, L10n.text("Cancel"), cancel_prompt).name = "CancelClock"
    U.button(actions, L10n.text("Set time"), _apply.bind(day, hour), U.PINE, U.WHITE, "check").name = "ApplyClock"


func _apply(day: LineEdit, hour: LineEdit) -> void:
    _draft_date = day.text.strip_edges()
    _draft_time = hour.text.strip_edges()
    var value := _draft_date + " " + _draft_time
    if _draft_time.length() == 5: value += ":00"
    _send({"action":"time", "value":value})


func _approval() -> void:
    var card := _panel()
    U.glyph(U.row(card, 0, BoxContainer.ALIGNMENT_CENTER), "lock", U.ICON_FEATURE, U.PINE)
    var title := ""
    match _retry.action:
        "timezone": title = L10n.text("Set the time zone to %s?") % _retry.value.replace("_", " ")
        "time": title = L10n.text("Set local time to %s?") % _retry.value
        "ntp": title = L10n.text("Turn on automatic time?") if _retry.value else L10n.text("Turn off automatic time?")
    U.wrap(U.txt(card, title, U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    U.wrap(U.txt(card, L10n.text("The system couldn’t apply this change. Try again as an administrator in Terminal, then refresh the clock."),
        U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    var actions := U.row(card, U.GAP, BoxContainer.ALIGNMENT_CENTER)
    U.button(actions, L10n.text("Cancel"), cancel_prompt).name = "CancelClock"
    U.button(actions, L10n.text("Open Terminal"), _confirm, U.PINE, U.WHITE, "terminal").name = "AuthorizeClock"


func _confirm() -> void:
    var args := _retry
    cancel_prompt()
    _authorize.call("clock", args)
