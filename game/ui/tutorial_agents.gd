extends RefCounted
## Provider credentials stay with their normal CLI. The tutorial reads a
## readiness status and opens a terminal for the player to sign in or chat.
const Config := preload("res://config/game_config.gd")
const PROVIDERS := {
    "codex": ["Codex","Codex"],
    "claude": ["Claude Code","Claude"],
    "opencode": ["OpenCode","OpenCode"],
    "gemini": ["Gemini CLI","Gemini"],
    "copilot": ["GitHub Copilot","Copilot"],
    "cursor": ["Cursor Agent","Cursor"],
}
const REQUEST := "Please build my starter village in Puffin Bay. Use the starter village tool to place the furnished cottage and its entrance path. Preview the placement, then build it. Keep everything I’ve already placed."

var provider := ""
var status := ""
var message := ""
var _app
var _helper := OS.get_environment("PUFFIN_AGENT_TUTORIAL")
var _probe := {}
var _output := ""
var _installing := false
var _signin_open := false


func _init(app) -> void:
    _app = app


func available() -> bool:
    return (OS.get_name() == "Linux" and _app.feeds.nested and FileAccess.file_exists(_helper)
        and Config.flag("game.session","agent_tools_enabled",true))


func select(key: String) -> void:
    if not PROVIDERS.has(key) or _installing: return
    if provider == key and not _probe.is_empty(): return
    stop()
    provider = key
    message = ""
    check()


func check() -> void:
    if not provider or not _probe.is_empty(): return
    _start("status")


func install() -> void:
    if not provider or not _probe.is_empty() or status not in ["missing","install_failed"]: return
    _start("install")


func _start(action: String) -> void:
    _output = ""
    message = ""
    _probe = OS.execute_with_pipe("/usr/bin/python3",["-I","-B",_helper,action,provider],false)
    _installing = action == "install" and _probe.has("pid")
    if _installing: status = "downloading"
    elif _probe.has("pid"): status = "checking"
    else: status = "install_failed" if action == "install" else "unavailable"


func poll() -> bool:
    if _signin_open and not _app.monitors.is_focused():
        _signin_open = false
        check()
        return true
    if _probe.is_empty(): return false
    var changed := _read_updates()
    if OS.is_process_running(_probe.pid): return changed
    _read_updates()
    OS.get_process_exit_code(_probe.pid)
    _probe.clear()
    if status in ["checking","downloading","installing"]:
        status = "install_failed" if _installing else "unavailable"
    _installing = false
    return true


func _read_updates() -> bool:
    _output += _probe.stdio.get_buffer(1024).get_string_from_utf8()
    var changed := false
    var end := _output.find("\n")
    while end >= 0:
        var result: Variant = JSON.parse_string(_output.left(end))
        _output = _output.substr(end+1)
        if result is Dictionary and result.get("state") in ["ready","signin","missing","unavailable",
                "downloading","installing","install_failed"]:
            status = result.state
            message = result.get("message","")
            changed = true
        end = _output.find("\n")
    return changed


func stop() -> void:
    # The helper times out and reaps its provider. Let it finish if the player
    # changes choices while a check is running.
    _probe.clear()
    _installing = false
    _signin_open = false


func open_terminal(signin: bool, copy_prompt := true) -> bool:
    var space = _app.monitors.workspace
    var action := "signin" if signin else "chat"
    if not signin and copy_prompt:
        DisplayServer.clipboard_set(REQUEST)
    if space.launch("terminal",space.launch_owner(),true,-1,{"agent_lesson":[action,provider]}):
        _signin_open = signin
        if signin: message = "Finish in Terminal, then return here to check sign-in."
        elif copy_prompt: message = "Prompt copied. Paste it into your agent and send it."
        return true
    message = "Couldn’t open Terminal. Try again."
    return false
