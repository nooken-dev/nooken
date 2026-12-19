extends Node

const U = preload("res://ui/paint.gd")
const Trace = preload("res://debug_console/trace.gd")
const Logs = preload("res://debug_console/logs.gd")
const Monitor = preload("res://debug_console/monitor.gd")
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
    _timer.wait_time = .25
    _timer.timeout.connect(_sample)
    add_child(_timer)
    if app.db.settings.get("debug_console_on", false): _activate(true)


func _activate(enabled: bool) -> void:
    _enabled = enabled
    if not enabled:
        _timer.stop()
        _trace.free()
        _monitor.hide()
        return
    if not _monitor:
        _monitor = Monitor.new()
        app.ui.screen.add_child(_monitor)
        app.ui.screen.move_child(_monitor, app.ui.overlay.get_index())
        _monitor.setup(_logs)
    _trace = Trace.new()
    add_child(_trace)
    _trace.setup(app, _logs)
    _sample()
    _timer.start()


func _navigate(previous: String, page: String) -> void:
    if not _enabled: return
    if previous != page: _logs.event("View  ·  " + (page.capitalize() if page else "Island"))
    _visibility()


func _visibility() -> void:
    _monitor.visible = app.mode in ["", "build"] and not app.work_focus.active
    _monitor.position = Vector2(118, 108) if app.mode == "build" else Vector2(34, 188)


func _sample() -> void:
    if not _enabled: return
    _trace.sample()
    _visibility()
    if _monitor.visible: _monitor.refresh()


func present(params: Dictionary) -> void:
    if app.db.objects.get(params.get("id", ""), {}).get("kind") != "debug_console":
        app.back.call_deferred()
        return
    var profile := "Test save" if app.session_profile else "Main save"
    var frame: VBoxContainer = app.ui.window("Debug Console", 600, 418 if app.session_profile else 352,
        "%s   ·   %s   ·   Revision %d" % [profile, app.db.title(app.db.area), app.db.revision])
    var row := U.row(U.sheet(frame, U.DARK, 24, 15, 12), 12)
    U.texture(row, U.Art.icon("debug_console"), 78)
    var title := U.col(row, 0)
    U.txt(title, "Live diagnostics", 23, U.WHITE, 940)
    U.txt(title, "Island and Builder HUD", 16, U.MINT)
    U.gap(row)
    for enabled in [false, true]:
        var active: bool = enabled == _enabled
        var button := U.button(row, "ON" if enabled else "OFF", _toggle.bind(enabled),
            U.SUN if active else U.GHOST, U.INK if active else U.WHITE, "", 46, 17)
        button.name = "DebugOn" if enabled else "DebugOff"
        button.accessibility_name = button.text + (" selected" if active else "")
    U.gap(frame)
    var actions := U.row(frame, 9)
    U.stretch(U.button(actions, "Reset game", _request.bind("reset"), U.FOG, U.INK, "history", 50)).name = "DebugReset"
    U.stretch(U.button(actions, "Clear area", app.open.bind("debug_clear"), Color("ffe1cd"), U.INK, "trash", 50)).name = "DebugClearArea"
    U.stretch(U.button(actions, "Start fresh", _request.bind("fresh"), U.MINT, U.PINE, "home", 50)).name = "DebugFresh"
    if app.session_profile:
        U.button(frame, "Return to main save", _request.bind("main"), U.PINE, U.WHITE, "back", 50).name = "DebugMain"
    U.txt(frame, "Start fresh opens a separate test save.", 16, U.SOFT)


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
    var summary := U.col(U.sheet(frame, U.FOG, 18, 18, 14), 6)
    U.txt(summary, "Remove %d pieces here" % patch.remove.size() if patch.remove else "Nothing to remove here", 23).name = "ClearSummary"
    U.wrap(U.txt(summary, "Keeps rooms, tiles, files, consoles, occupied and protected furniture, and their supports.", 17, U.SOFT))
    U.txt(frame, "Use Ctrl + Z on the island to undo.", 17)
    var row := U.row(frame)
    U.stretch(U.button(row, "Cancel", app.back)).name = "CancelClear"
    var confirm := U.button(row, "Clear area", _clear.bind(db.area, db.revision, patch), Color("a5422e"), U.WHITE, "trash")
    confirm.name = "ApproveClear"
    confirm.disabled = patch.remove.is_empty()
    U.stretch(confirm)


func _clear(area: String, revision: int, patch: Dictionary) -> void:
    var db = app.db
    if app.mode != "debug_clear" or not patch.remove: return
    if area != db.area or revision != db.revision or patch != World.console_removal(app):
        app.redraw()
        app.toast("The area changed. Review the new count.", "help")
        return
    var issue: String = db.change(patch, true, false, false, {"direct": true, "despawn": true})
    if issue:
        app.toast(issue, "help")
        return
    app.close_all()
    app.toast("Cleared %d pieces   ·   Ctrl + Z to undo" % patch.remove.size())


func _request(action: String) -> void:
    if app.mode != "debug_console" or app.checking_quit: return
    app.checking_quit = true
    await app.modules.editor.prepare_quit()
    app.checking_quit = false
    if app.mode == "debug_console":
        app.open("confirm_quit", {"session_action": action})
