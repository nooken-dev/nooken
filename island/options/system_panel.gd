extends RefCounted
## All machine controls go through native jobs. QA must supply its own transport.
const U := preload("res://ui/paint.gd")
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
var controls := preload("res://options/controls.gd").new()
var clock := preload("res://options/clock.gd").new()
var accounts := preload("res://options/accounts.gd").new()
var tray := preload("res://options/system_tray.gd").new()
var _windows := false
var _body: VBoxContainer
var _tabs: HBoxContainer
var _tab := ""
var _prompt := ""
var _sending := false


func supported() -> bool:
    return OS.get_name() in ["Linux", "Windows"]


func setup(controller) -> void:
    app = controller
    controls.setup(app, self)
    clock.setup(app, self)
    accounts.setup(app, self)
    tray.setup(app, self)
    if not supported(): return
    if not app.service.qa:
        _windows = OS.get_name() == "Windows" or OS.get_environment("PUFFIN_WSLG") == "1"
        if not _windows:
            transport = app.service.request
            # Register before apps can publish icons. No polling with the tray closed.
            if OS.get_environment("XDG_CURRENT_DESKTOP") == "PuffinBay" or OS.get_environment("PUFFIN_SYSTEM_TRAY") == "1":
                request("tray", {"action":"status"}, Callable())
    var launcher := app.ui.play.find_child("HudLauncher", true, false) as Button
    if launcher:
        var bar := launcher.get_parent()
        var button := U.round_btn(bar, "sliders", "System tray and controls",
            app.open.bind("system_panel"), 53, U.PINE, U.WHITE)
        button.name = "HudSystemTray"
        bar.move_child(button, 0)


func request(job: String, args: Dictionary, callback: Callable) -> void:
    if transport.is_valid():
        transport.call(job, args, callback)
    elif callback.is_valid():
        callback.call_deferred({"error":"System controls are unavailable in this session."})


func draw(args: Dictionary) -> void:
    var box: VBoxContainer = app.modules.options._page("System", "Controls for this computer", "settings", 910, 662)
    _tabs = U.row(box, 8)
    _body = U.col(box, 12)
    U.stretch(_body, true)
    _select(args.get("tab","tray"))


func _select(key: String) -> void:
    if not TABS.has(key): key = "tray"
    _clear()
    _tab = key
    app.args.tab = key
    U.clear(_tabs)
    for kind: String in TABS:
        var selected := kind == key
        var b := U.button(_tabs, TABS[kind][0], _select.bind(kind), U.PINE if selected else U.WHITE,
            U.WHITE if selected else U.PINE, TABS[kind][1], 46, 12, 16, 17)
        U.stretch(b)
        b.name = "SystemTab" + kind.capitalize()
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
    var box := U.col(U.sheet(_body, U.WHITE, 24, 24, 24, 0), 16, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(box.get_parent(), true)
    U.glyph(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), TABS[_tab][1], 50, U.PINE)
    U.txt(box, "Managed by Windows", 24, U.DARK, 930, HORIZONTAL_ALIGNMENT_CENTER)
    U.txt(box, "These controls are available in Windows Settings.", 17, U.SOFT, 710, HORIZONTAL_ALIGNMENT_CENTER)
    var name: String = "Taskbar" if _tab == "tray" else TABS[_tab][0]
    U.button(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), "Open " + name, _open_windows, U.MINT, U.PINE, "launch")


func _open_windows() -> void:
    var uri: String = "ms-settings:" + TABS[_tab][2]
    if OS.get_name() == "Windows":
        if OS.shell_open(uri) == OK: return
    elif FileAccess.file_exists("/mnt/c/Windows/explorer.exe") and OS.create_process("/mnt/c/Windows/explorer.exe", [uri]) > 0:
        return
    app.toast("Open Windows Settings on the host computer.", "help")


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
    var box := U.col(U.sheet(_body, U.WHITE, 24, 30, 24, 0), 16, BoxContainer.ALIGNMENT_CENTER)
    U.stretch(box.get_parent(), true)
    U.glyph(U.row(box, 0, BoxContainer.ALIGNMENT_CENTER), detail[1], 48, U.PINE)
    U.wrap(U.txt(box, detail[2], 24, U.DARK, 940, HORIZONTAL_ALIGNMENT_CENTER))
    if action != "suspend":
        var text := "Save your work first. Unsaved changes in other apps may be lost."
        if app.modules.options.has_pending_work():
            text = "There’s unfinished work. Save it before continuing or you may lose changes."
        U.wrap(U.txt(box, text, 18, U.SOFT, 760, HORIZONTAL_ALIGNMENT_CENTER))
    var buttons := U.row(box, 12, BoxContainer.ALIGNMENT_CENTER)
    U.button(buttons, "Cancel", cancel_prompt).name = "CancelSession"
    U.button(buttons, detail[0], _submit.bind(action), U.PINE if action == "suspend" else Color("aa432e"),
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
        app.toast(result.get("error", "The system could not complete that action."), "help")
    elif app.mode == "system_panel":
        app.back()


func authorize(section: String, args: Dictionary) -> void:
    if app.service.qa or _windows or not app.feeds.nested: return
    var space = app.monitors.workspace
    var options := {"authorization":{"section":section, "args":args}}
    var owner: String = space.computer
    app.close_all()
    space.launch("terminal", owner, true, -1, options)
