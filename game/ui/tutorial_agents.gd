extends RefCounted
## Provider credentials stay with their normal CLI. The tutorial reads a
## readiness status and opens a terminal for the player to sign in or chat.
const Config := preload("res://config/game_config.gd")
const PROVIDERS := {
    "codex": ["Codex","https://developers.openai.com/codex/cli/"],
    "claude": ["Claude Code","https://code.claude.com/docs/en/setup"],
    "opencode": ["OpenCode","https://opencode.ai/docs/"],
}
const REQUEST := "Please build my starter village in Puffin Bay. Use the starter village tool to place the furnished cottage and its entrance path. Preview the placement, then build it. Keep everything I’ve already placed."

var provider := ""
var status := ""
var message := ""
var _app
var _helper := OS.get_environment("PUFFIN_AGENT_TUTORIAL")
var _probe := {}
var _output := ""
var _signin_open := false


func _init(app) -> void:
    _app = app


func available() -> bool:
    return (OS.get_name() == "Linux" and _app.feeds.nested and FileAccess.file_exists(_helper)
        and Config.flag("game.session","agent_tools_enabled",true))


func select(key: String) -> void:
    if not PROVIDERS.has(key): return
    if provider == key and not _probe.is_empty(): return
    stop()
    provider = key
    message = ""
    check()


func check() -> void:
    if not provider or not _probe.is_empty(): return
    _output = ""
    _probe = OS.execute_with_pipe("/usr/bin/python3",["-I","-B",_helper,"status",provider],false)
    status = "checking" if _probe.has("pid") else "unavailable"


func poll() -> bool:
    if _signin_open and not _app.monitors.is_focused():
        _signin_open = false
        check()
        return true
    if _probe.is_empty(): return false
    _output += _probe.stdio.get_buffer(256).get_string_from_utf8()
    if OS.is_process_running(_probe.pid): return false
    _output += _probe.stdio.get_buffer(256).get_string_from_utf8()
    OS.get_process_exit_code(_probe.pid)
    _probe.clear()
    var result := _output.strip_edges()
    status = result if result in ["ready","signin","missing"] else "unavailable"
    return true


func stop() -> void:
    # The helper times out and reaps its provider. Let it finish if the player
    # changes choices while a check is running.
    _probe.clear()
    _signin_open = false


func open_terminal(signin: bool, copy_prompt := true) -> bool:
    var space = _app.monitors.workspace
    var action := "signin" if signin else "chat"
    if not signin and copy_prompt:
        DisplayServer.clipboard_set(REQUEST)
    if space.launch("terminal",space.launch_owner(),true,-1,{"agent_lesson":[action,provider]}):
        _signin_open = signin
        if signin: message = "Finish in Terminal, then return here to check sign-in."
        else: message = "Prompt copied. Paste it into your agent and send it."
        return true
    message = "Couldn’t open Terminal. Try again."
    return false


func install_guide() -> void:
    if PROVIDERS.has(provider): OS.shell_open(PROVIDERS[provider][1])
