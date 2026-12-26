extends Node
## Hermes owns its detached gateway. This node starts it and monitors the active profile.
signal setup_changed(needed: bool)
signal notice(message: String)
signal browser_ready(url: String, page: String)

const HELPER := "res://plugins/external/hermes/webapp.py"
const RETRY_SECONDS := 30.
const PAGE_SECONDS := 60.

var opening := false
var needs_setup := false
var _executable := ""
var _command := {}
var _probe := {}
var _poll := Timer.new()
var _next_probe := 0.
var _pages := {}
var _active := false


func _ready() -> void:
    _poll.wait_time = .2
    _poll.ignore_time_scale = true
    _poll.timeout.connect(_update)
    add_child(_poll)


func start() -> void:
    if _active: return
    _active = true
    _executable = _find_executable()
    if not _executable: return
    _poll.start()
    _start_command("start")


func stop() -> void:
    _active = false
    if _poll.is_inside_tree(): _poll.stop()
    # Closing the pipes abandons any outstanding request. Hermes keeps its
    # gateway so active chats and other Hermes clients can finish their work.
    _command.clear()
    _probe.clear()
    opening = false
    for page: String in _pages: DirAccess.remove_absolute(page)
    _pages.clear()
    _set_setup(false)


func open() -> void:
    if not _active or opening: return
    if not _executable:
        _executable = _find_executable()
        if not _executable:
            notice.emit(L10n.text("Install Hermes Agent on this computer to open its dashboard."))
            return
        _active = false
        start()
    opening = true
    if _command:
        notice.emit(L10n.text("Hermes is starting in the background. Its dashboard will open here when ready."))
        return
    _start_command("open")


func _start_command(action: String) -> void:
    _command = _run(action)
    if not _command: _unavailable()


func _run(action: String) -> Dictionary:
    var helper := FileAccess.get_file_as_string(HELPER)
    if helper.is_empty(): return {}
    var child := OS.execute_with_pipe("/usr/bin/python3", ["-I", "-B", "-c", helper, _executable, action], false)
    if child: child.action = action
    return child


func _update() -> void:
    var now := Time.get_ticks_msec() * .001
    for page: String in _pages.keys():
        if now >= _pages[page]:
            DirAccess.remove_absolute(page)
            _pages.erase(page)
    if _command and not OS.is_process_running(_command.pid):
        var action: String = _command.action
        var result := _read(_command)
        _next_probe = now
        if not result.get("running", false):
            _unavailable()
            return
        if action == "start" and opening:
            _start_command("open")
        elif action == "open":
            opening = false
            var page: String = result.get("page", "")
            var url: String = result.get("url", "")
            if page: _pages[page] = now + PAGE_SECONDS
            if url or page: browser_ready.emit(url, page)
            else: notice.emit(L10n.text("Hermes is running. Its dashboard could not sign in here."))
    if _probe and not OS.is_process_running(_probe.pid):
        var result := _read(_probe)
        var setup: String = result.get("setup", "unknown")
        if setup != "unknown": _set_setup(setup == "needed")
        if not _command and result.get("running", true) == false:
            _start_command("start")
        _next_probe = now + (10. if needs_setup else RETRY_SECONDS)
    if not _probe and not _command and now >= _next_probe:
        _probe = _run("probe")
        _next_probe = now + RETRY_SECONDS


func _unavailable() -> void:
    _next_probe = Time.get_ticks_msec() * .001 + RETRY_SECONDS
    if not opening: return
    opening = false
    notice.emit(L10n.text("Hermes couldn't start its dashboard. Try again in a moment."))


func _set_setup(needed: bool) -> void:
    if needs_setup == needed: return
    needs_setup = needed
    setup_changed.emit(needed)


static func _read(child: Dictionary) -> Dictionary:
    var line: PackedByteArray = child.stdio.get_buffer(8192)
    OS.get_process_exit_code(child.pid)
    child.clear()
    var result: Variant = JSON.parse_string(line.get_string_from_utf8()) if not line.is_empty() else null
    return result if result is Dictionary else {}


static func _find_executable() -> String:
    var override := OS.get_environment("NOOKEN_HERMES_EXECUTABLE")
    if override.is_absolute_path() and FileAccess.file_exists(override): return override
    var paths := OS.get_environment("PATH").split(":", false)
    paths.append(OS.get_environment("HOME").path_join(".local/bin"))
    for directory: String in paths:
        if not directory.is_absolute_path(): continue
        var candidate := directory.path_join("hermes")
        if FileAccess.file_exists(candidate): return candidate
    return ""
