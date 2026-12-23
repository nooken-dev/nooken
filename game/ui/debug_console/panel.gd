extends Node

const U = preload("res://ui/paint.gd")
const Trace = preload("res://ui/debug_console/trace.gd")
const Logs = preload("res://ui/debug_console/logs.gd")
const Monitor = preload("res://ui/debug_console/monitor.gd")
const World = preload("res://desktop/agent_world.gd")

var app
var _logs: Logs
var _monitor: Monitor
var _timer := Timer.new()
var _enabled := false
var _trace: Trace


func setup(controller) -> void:
    app = controller
    _logs = Logs.start() as Logs
    app.pages.debug_console = present
    app.pages.debug_clear = _confirm_clear
    app.screen_change.connect(_navigate)
    _trace = Trace.new()
    add_child(_trace)
    _trace.setup(app, _logs)
    _timer.wait_time = .25
    _timer.timeout.connect(_sample)
    add_child(_timer)
    if app.db.settings.get("debug_console_on", false): _activate(true)
    _timer.start()


func _activate(enabled: bool) -> void:
    _enabled = enabled
    if not enabled:
        _monitor.hide()
        return
    if not _monitor:
        _monitor = Monitor.new()
        app.ui.screen.add_child(_monitor)
        app.ui.screen.move_child(_monitor, app.ui.overlay.get_index())
        _monitor.setup(app, _logs)
    _sample()


func _navigate(previous: String, page: String) -> void:
    if previous != page: _logs.event("View  ·  " + (page.capitalize() if page else "Island"))
    if _enabled: _visibility()


func _visibility() -> void:
    _monitor.visible = app.mode in ["", "build"] and not app.work_focus.active
    _monitor.set_builder(app.mode == "build")


func _sample() -> void:
    _logs.collect_terminal()
    _trace.sample()
    if not _enabled: return
    _visibility()
    if _monitor.visible: _monitor.refresh()


func has_text_focus() -> bool:
    return _monitor != null and _monitor.has_text_focus()


func route_key(event: InputEventKey) -> bool:
    if _monitor == null or not _monitor.is_visible_in_tree(): return false
    var editing := _monitor.has_text_focus()
    if event.is_action_pressed("ui_cancel") and (_monitor.dismiss_expanded() or editing):
        var focus := app.get_viewport().gui_get_focus_owner() as Control
        if focus and _monitor.is_ancestor_of(focus): focus.release_focus()
        app.consume()
        return true
    return editing


func present(params: Dictionary) -> void:
    if app.db.objects.get(params.get("id", ""), {}).get("kind") != "debug_console":
        app.back.call_deferred()
        return
    var profile := "Test save" if app.session_profile else "Main save"
    var frame: VBoxContainer = app.ui.window("Debug Console", 600, 418 if app.session_profile else 352,
        "%s   ·   %s   ·   Revision %d" % [profile, app.db.title(app.db.area), app.db.revision])
    var row := U.row(U.sheet(frame, U.DARK, U.R_GROUP, U.LG, U.MD))
    U.texture(row, U.Art.icon("debug_console"), 78)
    var title := U.col(row, 0)
    U.txt(title, L10n.text("Live diagnostics"), U.HEADING, U.WHITE, U.HEAVY)
    U.txt(title, L10n.text("Island and Builder HUD"), U.SMALL, U.MINT)
    U.gap(row)
    for enabled in [false, true]:
        var active: bool = enabled == _enabled
        var button := U.button(row, L10n.text("ON") if enabled else L10n.text("OFF"), _toggle.bind(enabled),
            U.SUN if active else U.GHOST, U.INK if active else U.WHITE, "")
        button.name = "DebugOn" if enabled else "DebugOff"
        button.accessibility_name = button.text + (L10n.text(" selected") if active else "")
    U.gap(frame)
    var actions := U.row(frame, U.SM)
    U.stretch(U.button(actions, L10n.text("Reset game"), _request.bind("reset"), U.FOG, U.INK, "history", U.LARGE)).name = "DebugReset"
    U.stretch(U.button(actions, L10n.text("Clear area"), app.open.bind("debug_clear"), &"debug_console.clear_button", U.INK, "trash", U.LARGE)).name = "DebugClearArea"
    U.stretch(U.button(actions, L10n.text("Start fresh"), _request.bind("fresh"), U.MINT, U.PINE, "home", U.LARGE)).name = "DebugFresh"
    if app.session_profile:
        U.button(frame, L10n.text("Return to main save"), _request.bind("main"), U.PINE, U.WHITE, "back", U.LARGE).name = "DebugMain"
    U.txt(frame, L10n.text("Start fresh opens a separate test save."), U.SMALL, U.SOFT)


func _toggle(enabled: bool) -> void:
    if _enabled == enabled: return
    var db = app.db
    db.settings.debug_console_on = enabled
    if not db.persist("settings", db.settings):
        db.settings.debug_console_on = _enabled
        app.toast(db.warning, "help")
        return
    _activate(enabled)
    app.redraw()


func _confirm_clear(_params: Dictionary) -> void:
    var db = app.db
    var patch := World.console_removal(app)
    var frame: VBoxContainer = app.ui.window("Clear area?", 555, 350, db.title(db.area))
    var summary := U.col(U.sheet(frame, U.FOG, U.R_CONTROL, U.LG, U.MD), U.SNUG)
    U.txt(summary, L10n.text("Remove %d pieces here") % patch.remove.size() if patch.remove else L10n.text("Nothing to remove here"), U.HEADING).name = "ClearSummary"
    U.wrap(U.txt(summary, L10n.text("Keeps rooms, tiles, files, consoles, occupied and protected furniture, and their supports."), U.SMALL, U.SOFT))
    U.txt(frame, L10n.text("Use Ctrl + Z on the island to undo."), U.SMALL)
    var row := U.row(frame)
    U.stretch(U.button(row, L10n.text("Cancel"), app.back)).name = "CancelClear"
    var confirm := U.button(row, L10n.text("Clear area"), _clear.bind(db.area, db.revision, patch), &"debug_console.clear_confirm", U.WHITE, "trash")
    confirm.name = "ApproveClear"
    confirm.disabled = patch.remove.is_empty()
    U.stretch(confirm)


func _clear(area: String, revision: int, patch: Dictionary) -> void:
    var db = app.db
    if app.mode != "debug_clear" or not patch.remove: return
    if area != db.area or revision != db.revision or patch != World.console_removal(app):
        app.redraw()
        app.toast(L10n.text("The area changed. Review the new count."), "help")
        return
    var issue: String = db.change(patch, true, false, false, {"direct": true, "despawn": true})
    if issue:
        app.toast(issue, "help")
        return
    app.close_all()
    app.toast(L10n.text("Cleared %d pieces   ·   Ctrl + Z to undo") % patch.remove.size())


func _request(action: String) -> void:
    if app.mode != "debug_console" or app.checking_quit: return
    app.checking_quit = true
    app.checking_quit = false
    if app.mode == "debug_console":
        app.open("confirm_quit", {"session_action": action})
