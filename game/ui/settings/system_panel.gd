extends RefCounted
## All machine controls go through native jobs. QA must supply its own transport.
const U := preload("res://ui/paint.gd")
const Platform := preload("res://desktop/platform.gd")
const Layout := preload("res://ui/menu_layout.gd")
const TABS := {
    "tray":["Tray", "grid", "taskbar"], "sound":["Sound", "volume", "sound"],
    "power":["Power", "power", "powersleep"], "clock":["Date & time", "clock", "dateandtime"],
    "accounts":["Accounts", "person", "otherusers"]
}
const ACTIONS := {
    "suspend":["Sleep", "moon", "Lock this computer and put it to sleep?"],
    "restart":["Restart", "reload", "Restart this computer? Open apps will close."],
    "shutdown":["Shut down", "power", "Shut down this computer? Open apps will close."]
}
var app
var transport: Callable
# Displays share the last successful device reading, including writes from Settings.
signal levels_changed
var levels := {}:
    set(reading):
        if levels == reading: return
        levels = reading
        levels_changed.emit()
var _next_summary := 0
var _sampling := false
var _controls_request := 0
var _last_reading := 0
var controls := preload("res://ui/settings/controls.gd").new()
var clock := preload("res://ui/settings/clock.gd").new()
var accounts := preload("res://ui/settings/accounts.gd").new()
var tray := preload("res://ui/settings/system_tray.gd").new()
var _windows := false
var _body: VBoxContainer
var _tabs: Container
var _preferences := false
var _tab := ""
var _prompt := ""
var _sending := false


func setup(controller) -> void:
    app = controller
    controls.setup(app, self)
    clock.setup(app, self)
    accounts.setup(app, self)
    tray.setup(app, self)
    if not Platform.computer_settings(): return
    if not app.service.qa:
        _windows = OS.get_name() == "Windows"
        if not _windows:
            transport = app.service.request
            # Register before apps can publish icons. No polling with the tray closed.
            request("tray", {"action":"status"}, Callable())


func request(job: String, args: Dictionary, callback: Callable) -> void:
    if transport.is_valid():
        if job == "controls":
            _controls_request += 1
            transport.call(job, args, _received_levels.bind(callback,_controls_request))
        else:
            transport.call(job, args, callback)
    elif callback.is_valid():
        callback.call_deferred({"error":L10n.text("System controls are unavailable in this session.")})


func sample_levels() -> void:
    if not transport.is_valid() or _sampling or Time.get_ticks_msec() < _next_summary: return
    _sampling = true
    _next_summary = Time.get_ticks_msec() + 8000
    request("controls", {"action":"summary"}, func(_result): _sampling = false)


func _received_levels(result: Dictionary, callback: Callable, sequence: int) -> void:
    # A late poll must not undo a slider change. Session actions such as
    # locking the screen also use this transport, but return no readings.
    if sequence > _last_reading and result.has("available") and not result.has("error"):
        _last_reading = sequence
        _next_summary = Time.get_ticks_msec() + 8000
        levels = result
    if callback.is_valid(): callback.call(result)


func draw(args: Dictionary) -> void:
    var book = app.modules.options._book(L10n.text("Computer settings"),"","settings")
    _preferences = book.uses_preferences_layout()
    var box: VBoxContainer = book.body
    if not _preferences:
        U.wrap(U.txt(box,L10n.text("Controls for this computer"),U.SMALL,U.SOFT,U.REGULAR)).name = "MenuSubtitle"
    if _preferences: _tabs = Layout.flow(box,U.SNUG)
    else: _tabs = U.row(box,U.SM)
    _body = U.col(box, U.MD)
    U.stretch(_body, true)
    _select(args.get("tab","tray"))


func _select(key: String) -> void:
    if not TABS.has(key): key = "tray"
    _clear()
    _tab = key
    app.args.tab = key
    if _tabs.get_child_count() == 0:
        for kind: String in TABS:
            var b := U.button(_tabs,L10n.text(TABS[kind][0]),_select.bind(kind),U.FACE,U.INK,TABS[kind][1],U.TOOL)
            U.stretch(b)
            b.name = "SystemTab" + kind.capitalize()
    var index := 0
    for kind: String in TABS:
        var selected := kind == key
        var b := _tabs.get_child(index) as Button
        index += 1
        if _preferences: U.set_choice(b,selected,false)
        else:
            var ink := U.WHITE if selected else U.PINE
            U.style_button(b,U.PINE if selected else U.WHITE,ink,U.R_CONTROL,U.MD)
            U.glyph_icon(b,TABS[kind][1],ink)
        b.disabled = _sending
    if _windows:
        _host_page()
        return
    match key:
        "sound","power": controls.draw(_body,key)
        "clock": clock.draw(_body)
        "accounts": accounts.draw(_body)
        "tray": tray.draw(_body, _select)


func _host_page() -> void:
    if _preferences:
        var list := U.preferences_list(_body)
        var row := U.preference_row(list,L10n.text("Managed by Windows"),L10n.text("These controls are available in Windows Settings."))
        if OS.get_name() == "Windows" and not app.feeds.nested:
            var name := L10n.text("Taskbar") if _tab == "tray" else L10n.text(TABS[_tab][0])
            var action := U.button(row,L10n.text("Open %s") % name,_open_windows,U.FACE,U.INK,"launch",U.TOOL)
            U.activate_preference_row(row,action)
        return
    var box := U.col(U.sheet(_body, U.WHITE, U.R_GROUP, U.XXL, U.XXL), U.LG, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(box.get_parent(), true)
    U.glyph(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), TABS[_tab][1], U.ICON_HERO, U.PINE)
    U.txt(box, L10n.text("Managed by Windows"), U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(box, L10n.text("These controls are available in Windows Settings."), U.SMALL, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER)
    if OS.get_name() == "Windows" and not app.feeds.nested:
        var name := L10n.text("Taskbar") if _tab == "tray" else L10n.text(TABS[_tab][0])
        U.button(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), L10n.text("Open %s") % name,
            _open_windows, U.MINT, U.PINE, "launch")


func _open_windows() -> void:
    var uri: String = "ms-settings:" + TABS[_tab][2]
    if OS.shell_open(uri) == OK: return
    app.toast(L10n.text("Open Windows Settings on the host computer."), "help")


func _clear() -> void:
    match _tab:
        "sound","power": controls.leave()
        "clock": clock.leave()
        "accounts": accounts.leave()
        "tray": tray.leave()
    _prompt = ""
    if is_instance_valid(_body): U.clear(_body)


func leave() -> void:
    _clear()
    _tab = ""
    _body = null
    _tabs = null


func tick(dt: float) -> void:
    if _windows or _prompt or _sending: return
    match _tab:
        "sound","power": controls.tick(dt)
        "clock": clock.tick(dt)
        "tray": tray.tick(dt)


func cancel_prompt() -> bool:
    if _sending: return true
    if _prompt:
        _select(_tab)
        return true
    if not _windows:
        match _tab:
            "sound","power": return controls.cancel_prompt()
            "accounts": return accounts.cancel_prompt()
            "clock": return clock.cancel_prompt()
            "tray": return tray.cancel_prompt()
    return false


func session(action: String) -> void:
    if _sending: return
    if action == "lock":
        _submit("lock")
        return
    if action == "sleep": action = "suspend"
    if not ACTIONS.has(action): return
    _clear()
    _prompt = action
    var detail: Array = ACTIONS[action]
    var box := U.col(U.sheet(_body, U.WHITE, U.R_GROUP, U.SECTION, U.XXL), U.LG, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(box.get_parent(), true)
    U.glyph(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), detail[1], U.ICON_HERO, U.PINE)
    U.wrap(U.txt(box, L10n.text(detail[2]), U.HEADING, U.DARK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER))
    if action != "suspend":
        var text := L10n.text("Save your work first. Unsaved changes in other apps may be lost.")
        if app.modules.options.has_pending_work():
            text = L10n.text("There’s unfinished work. Save it before continuing or you may lose changes.")
        U.wrap(U.txt(box, text, U.BODY, U.SOFT, U.REGULAR, HORIZONTAL_ALIGNMENT_CENTER))
    var buttons := U.row(box, U.MD, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, L10n.text("Cancel"), cancel_prompt).name = "CancelSession"
    U.button(buttons, L10n.text(detail[0]), _submit.bind(action), U.PINE if action == "suspend" else &"settings.destructive_fill",
        U.WHITE, detail[1]).name = "ConfirmSession"


func _submit(action: String) -> void:
    if _sending or (action != "lock" and _prompt != action): return
    _sending = true
    var args := {"action":action}
    if action != "lock":
        args.confirmed = true
        app.save()
    for button in _tabs.get_children(): button.disabled = true
    for button in _body.find_children("*", "Button", true, false): button.disabled = true
    request("controls",args,_session_result)


func _session_result(result: Dictionary) -> void:
    _sending = false
    if result.has("error") or not result.get("success", false):
        if is_instance_valid(_body): _select(_tab)
        app.toast(result.get("error", L10n.text("The system could not complete that action.")), "help")
    elif app.mode == "system_panel":
        app.close_all()


func authorize(section: String, args: Dictionary) -> void:
    if app.service.qa or _windows or not app.feeds.nested: return
    var space = app.monitors.workspace
    var options := {"authorization":{"section":section, "args":args}}
    var owner: String = space.computer
    app.close_all()
    space.launch("terminal", owner, true, -1, options)
