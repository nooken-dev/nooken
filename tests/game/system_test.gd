extends "res://qa/ui_test.gd"
## Drive the real panel against fixtures. Never operate the host or open an authorization terminal.
const ITEM := "0123456789abcdef0123456789abcdef"
const ENTRY := "fedcba9876543210fedcba9876543210"
var status := {
    "tray":{"watcher":true, "items":[
        {"id":ITEM, "title":"Harbor Sync", "icon":"", "status":"Active", "menu":true}
    ]},
    "controls":{"available":true, "volume":62, "muted":false, "mic_volume":48, "mic_muted":false,
        "output":"speakers", "outputs":[{"id":"speakers","name":"Built-in speakers"},{"id":"usb","name":"USB headset"}],
        "input":"mic", "inputs":[{"id":"mic","name":"Built-in microphone"}],
        "brightness":74, "battery":-1, "battery_status":"", "ac":true, "laptop":true,
        "profiles":["power-saver","balanced","performance"], "profile":"balanced",
        "lock_screen":{"provider":"system", "providers":["system","puffin-bay","swaylock"]},
        "can_lock":true, "can_suspend":true, "can_restart":true, "can_shutdown":true},
    "clock":{"timezone":"Asia/Shanghai", "can_ntp":true, "ntp":true, "synchronized":true},
    "accounts":{"available":true, "users":[
        {"uid":1000,"username":"alex","full_name":"Alex Lee","current":true,"admin":true},
        {"uid":1001,"username":"sam","full_name":"Sam Green","current":false,"admin":false}
    ]}
}
var pending := {}


func transport(job: String, args: Dictionary, reply: Callable) -> void:
    if args == {"action":"status"} or (job == "controls" and args == {"action":"summary"}):
        reply.call_deferred(status[job].duplicate(true))
        return
    check(pending.is_empty(), "One outstanding command at a time")
    pending = {"job":job, "args":args, "reply":reply}


func control(id: String) -> Control:
    return game.ui.screen.find_child(id, true, false)


func press(id: String) -> void:
    await RenderingServer.frame_post_draw
    var node := control(id)
    if node and node.is_visible_in_tree(): await click(node)
    else: check(false, "Missing " + id)
    await RenderingServer.frame_post_draw


func submit(id: String, job: String, args: Dictionary, result: Dictionary) -> void:
    await press(id)
    check(not pending.is_empty() and pending.job == job and pending.args == args,
        "%s sends %s %s" % [id, job, args])
    if pending.is_empty(): return
    var reply: Callable = pending.reply
    pending = {}
    reply.call(result)
    await RenderingServer.frame_post_draw


func exercise() -> void:
    if "--test-system-wsl" in OS.get_cmdline_user_args():
        OS.set_environment("PUFFIN_WSLG", "1")
    await boot()
    var system = game.modules.options.system
    check(not system.transport.is_valid(), "QA starts with the native transport disabled")
    if OS.get_name() == "Linux" and (OS.get_environment("PUFFIN_WSLG") == "1"
            or OS.has_environment("WSL_DISTRO_NAME") or OS.has_environment("WSL_INTEROP")):
        await wsl()
        await done()
        return
    if "--live-tray" in OS.get_cmdline_user_args():
        await live_tray()
        await done()
        return
    system.transport = transport
    # Native Windows islands offer the tray as an optional HUD shortcut.
    # Exercise the same real button without saving a different player layout.
    if not game.feeds.nested and not game.ui.shortcuts.button_for("system_panel"):
        game.ui.shortcuts.pins.bottom.push_front("system_panel")
        game.ui.shortcuts.rebuild()
    await keyboard(KEY_ESCAPE)
    await press("SettingsSystem")
    await press("OpenSystem")
    check(game.mode == "system_panel" and control("TrayItem0") != null, "Settings opens the desktop tray")
    await capture("system-tray")
    await submit("TrayMenu0", "tray", {"action":"context","id":ITEM},
        {"ok":true,"menu":[{"id":ENTRY,"title":"Pause sync","enabled":true}]})
    await submit("TrayEntry0", "tray", {"action":"menu","id":ITEM,"entry":ENTRY}, {"ok":true})
    await submit("TrayItem0", "tray", {"action":"activate","id":ITEM}, {"ok":true})
    check(game.mode == "system_panel", "A tray action without a window leaves the panel open")
    game.close_all()
    await press("HudSystemTray")
    check(game.mode == "system_panel", "Open System from the HUD")
    await sound()
    await press("SystemTabTray")
    check(control("TrayItem0") != null, "Return to the tray from sound")
    await clock()
    await accounts()
    await power()
    check(pending.is_empty(), "No commands left pending")
    await done()


func wsl() -> void:
    game.open("settings", {"category":"system"})
    await process_frame
    check(game.mode == "settings" and control("OpenSystem") == null, "WSL System omits Computer settings")
    check(game.ui.shortcuts.button_for("system_panel") == null and not game.ui.shortcuts.actions.has("system_panel"),
        "WSL HUD omits the tray shortcut")
    game.open("system_panel", {"tab":"clock"})
    check(game.mode == "settings" and not game.pages.has("system_panel"), "WSL ignores direct Computer settings routes")
    if not game.feeds.nested: return
    var dock: Control = game.monitors.workspace.dock
    check(dock.find_child("DockSystemTray", true, false) == null, "WSL dock omits the System shortcut")
    game.open("dock_settings")
    await process_frame
    check(game.mode == "dock_settings" and control("DockItem_system") == null, "WSL dock customization omits System")


func live_tray() -> void:
    var result := {}
    game.modules.options.system.transport = game.service.request
    game.service.request("tray", {"action":"status"}, func(reply): result.merge(reply))
    for i in 100:
        if not result.is_empty(): break
        await create_timer(.05).timeout
    check(result.get("items") is Array, "Native tray returns a snapshot: " + str(result))
    if not result.get("items") is Array: return
    game.open("settings", {"category":"system"})
    await press("OpenSystem")
    for i in 100:
        var tray = game.modules.options.system.tray
        if not tray._fetching: break
        await create_timer(.05).timeout
    check(game.mode == "system_panel" and control("SystemTabTray") != null
        and game.modules.options.system.tray._problem.is_empty(), "Tray opens from Settings without a native error")
    await capture("system-tray-live")


func sound() -> void:
    await press("SystemTabSound")
    await capture("system-sound")
    check(control("SystemVolumeValue").text == "62%" and control("SystemMicVolumeValue").text == "48%",
        "Show independent speaker and microphone levels")
    await submit("SystemMicMute", "controls", {"action":"mic_mute","value":true}, {"mic_muted":true})
    check(control("SystemMicMute").text == "Unmute" and control("SystemMute").text == "Mute",
        "Muting the microphone leaves the speakers alone")
    await press("SystemOutput")
    await submit("SystemOutput1", "controls", {"action":"output","value":"usb"}, {"output":"usb"})
    check(control("SystemOutputName").text == "USB headset", "Show the selected output")


func clock() -> void:
    await press("SystemTabClock")
    await capture("system-clock")
    check(control("SetClock").disabled and control("LocalTime").text.length() == 8, "Automatic time locks manual edits")
    await submit("ChooseZone", "clock", {"action":"zones"}, {"zones":["America/New_York","Asia/Shanghai"]})
    status.clock.timezone = "America/New_York"
    await submit("TimeZone0", "clock", {"action":"timezone","value":"America/New_York"}, status.clock.duplicate())
    check(control("ClockZone").text == "America/New York", "Display the selected zone")
    status.clock.ntp = false
    await submit("ClockNtp", "clock", {"action":"ntp","value":false}, status.clock.duplicate())
    await press("SetClock")
    control("ClockDate").text = "2028-02-29"
    control("ClockTime").text = "09:15"
    await submit("ApplyClock", "clock", {"action":"time","value":"2028-02-29 09:15:00"}, {"needs_auth":true})
    check(control("AuthorizeClock") != null, "A blocked change offers an explicit retry")
    await press("CancelClock")
    check(not control("AuthorizeClock") and pending.is_empty(), "Cancel the retry without authorization")


func _has_form_inputs(parent: Node) -> bool:
    # The category picker contains Godot's internal PopupMenu search box.
    # Check every game-owned field, including hidden and multiline inputs.
    for child in parent.get_children():
        if child is LineEdit or child is TextEdit or _has_form_inputs(child): return true
    return false


func accounts() -> void:
    await press("SystemTabAccounts")
    await capture("system-accounts")
    check(control("Account1000") and control("Account1001") and control("ResetPassword") != null,
        "An administrator can manage both accounts")
    await press("AddAccount")
    check(control("AccountUsername") and control("AccountFullName") != null, "New users need only account details")
    await press("CancelAccount")
    await press("ChangePassword")
    check(control("ConfirmAccount") and not _has_form_inputs(game.ui.overlay),
        "The panel never collects passwords")
    await press("CancelAccount")
    status.accounts.users[0].admin = false
    await press("RefreshAccounts")
    check(control("ChangePassword") and not control("ResetPassword") and not control("AddAccount")
        and not control("EditAccountName") and pending.is_empty(), "Standard users can only change their own password")


func power() -> void:
    await press("SystemTabPower")
    var locker: OptionButton = control("LockScreenProvider")
    check(locker.item_count == 3 and locker.get_item_text(locker.selected) == "System default",
        "Power shows the active lock screen and available providers")
    locker.grab_focus()
    await keyboard(KEY_ENTER)
    await keyboard(KEY_DOWN)
    await keyboard(KEY_ENTER)
    check(pending.get("args") == {"action":"lock_provider","value":"puffin-bay"},
        "Keyboard selection requests a Linux lock provider without locking the screen")
    if not pending.is_empty():
        var reply: Callable = pending.reply
        pending = {}
        status.controls.lock_screen.provider = "puffin-bay"
        reply.call({"lock_screen":status.controls.lock_screen.duplicate()})
    check(locker.get_item_text(locker.selected) == "Puffin Bay", "Power displays the saved lock provider")
    check(control("SystemPowerSource").text == "AC power" and control("SystemBattery").text.is_empty(),
        "A laptop without a battery shows AC power and no percentage")
    await capture("system-ac")
    status.controls.merge({"battery":72, "battery_status":"Charging"}, true)
    await press("RefreshControls")
    check(control("SystemBattery").text == "72%" and control("SystemPowerSource").text == "Charging",
        "Refresh detects a newly inserted battery")
    await capture("system-power")
    status.controls.merge({"battery":43, "battery_status":"Discharging", "ac":false}, true)
    game.modules.options.system.controls.tick(9.)
    await RenderingServer.frame_post_draw
    check(control("SystemBattery").text == "43%" and control("SystemPowerSource").text == "On battery",
        "Automatic refresh switches to battery power after unplugging")
    await press("SystemTabTray")
    check(control("TrayPower").text == "Battery  43%", "The tray shows the same battery percentage")
    status.controls.merge({"battery":-1, "battery_status":"", "ac":true}, true)
    game.modules.options.system.tray.tick(6.)
    await RenderingServer.frame_post_draw
    check(control("TrayPower").text == "AC power", "The tray drops the percentage when the battery is removed")
    await press("SystemTabPower")
    check(control("SystemBattery").text.is_empty() and control("SystemPowerSource").text == "AC power",
        "The power page also drops the old battery level")
    status.controls.available = false
    await press("RefreshControls")
    check(not control("SessionLock") and control("RefreshControls") != null, "Unavailable controls offer a retry")
    status.controls.available = true
    await press("RefreshControls")
    await submit("PowerSaver", "controls", {"action":"profile","value":"power-saver"}, {"profile":"power-saver"})
    await press("SessionShutdown")
    await keyboard(KEY_ESCAPE)
    check(game.mode == "system_panel" and not control("ConfirmSession") and pending.is_empty(),
        "Escape cancels shutdown without a request")
    await press("SessionRestart")
    await press("CancelSession")
    check(not control("ConfirmSession") and pending.is_empty(), "Cancel dismisses restart without a request")
    for action: String in ["suspend","restart","shutdown","lock"]:
        if game.mode.is_empty():
            await press("HudSystemTray")
            await press("SystemTabPower")
        var button := "SessionLock"
        var args := {"action":action}
        if action != "lock":
            await press("SessionSleep" if action == "suspend" else "Session" + action.capitalize())
            check(control("ConfirmSession") and pending.is_empty(), "Ask before " + action)
            button = "ConfirmSession"
            args.confirmed = true
        await submit(button, "controls", args, {"success":true,"action":action})
        check(game.mode.is_empty(), "Close the panel after " + action)
