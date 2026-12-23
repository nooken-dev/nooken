extends RefCounted
## Provider credentials stay with their own app. The tutorial opens its
## usual sign-in and waits until the provider can connect.
const Config := preload("res://config/game_config.gd")
const PROVIDERS := {
    "codex": ["Codex","Codex","codex.png"],
    "claude": ["Claude Code","Claude","claude.png"],
    "opencode": ["OpenCode","OpenCode","opencode.png"],
    "gemini": ["Gemini CLI","Gemini","gemini.svg"],
    "copilot": ["GitHub Copilot","Copilot","copilot.svg"],
    "cursor": ["Cursor Agent","Cursor","cursor.png"],
    "t3": ["T3 Code","T3 Code","t3.png"],
}
const REQUEST := "Please build my starter village in Puffin Bay. Use the starter village tool to place the furnished cottage and its entrance path. Preview the placement, then build it. Keep everything I’ve already placed."
const T3_REQUEST := "Please build my starter village in Puffin Bay. Run ~/.local/bin/puffin-bay-mcp --tutorial-build preview, then run the same command with place to build it. Keep everything I’ve already placed."
const T3_SIGNIN := "Open T3 Code, sign in to a provider, then paste the copied connection message into a chat."

var provider := ""
var status := ""
var message := ""
var _app
var _helper := OS.get_environment("PUFFIN_AGENT_TUTORIAL")
var _probe := {}
var _output := ""
var _installing := false
var _signin_open := false
var _connection_code := ""
var _pending_prompt := ""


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
    _publish_prompt()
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
    _connection_code = ""
    _pending_prompt = ""


func request() -> String:
    return T3_REQUEST if provider == "t3" else REQUEST


func copy_prompt(text: String) -> void:
    DisplayServer.clipboard_set(text)
    _pending_prompt = text
    _publish_prompt()


func _publish_prompt() -> void:
    if _pending_prompt.is_empty() or not _app.monitors.app_has_keyboard(): return
    var slot: int = _app.monitors.selected
    var kind := "t3" if provider == "t3" else "terminal"
    if _app.feeds.info(slot).get("kind") == kind and _app.feeds.copy_text(slot,_pending_prompt):
        _pending_prompt = ""


func confirm_t3(code: String) -> bool:
    if provider != "t3" or status != "signin" or _connection_code.is_empty() or code != _connection_code:
        return false
    _connection_code = ""
    status = "ready"
    message = L10n.text("Your T3 Code agent is connected to Puffin Bay.")
    return true


func open_agent(signin: bool, copy_prompt := true) -> bool:
    var space = _app.monitors.workspace
    if provider == "t3":
        if not space.launch("t3",space.launch_owner()):
            message = L10n.text("Couldn’t open T3 Code. Try again.")
            return false
        if signin:
            if _connection_code.is_empty():
                _connection_code = Crypto.new().generate_random_bytes(12).hex_encode()
            copy_prompt(L10n.text("Connect to my Puffin Bay island. Run ~/.local/bin/puffin-bay-mcp --tutorial-connect ")
                + _connection_code + L10n.text(" on this machine."))
            message = L10n.text("Connection message copied. Send it to a signed-in agent in T3 Code.")
        elif copy_prompt:
            copy_prompt(request())
            message = L10n.text("Prompt copied. Paste it into your agent and send it.")
        return true
    var action := "signin" if signin else "chat"
    if not signin and copy_prompt:
        copy_prompt(REQUEST)
    if space.launch("terminal",space.launch_owner(),true,-1,{"agent_lesson":[action,provider]}):
        _signin_open = signin
        if signin: message = L10n.text("Finish in Terminal, then return here to check sign-in.")
        elif copy_prompt: message = L10n.text("Prompt copied. Paste it into your agent and send it.")
        return true
    message = L10n.text("Couldn’t open Terminal. Try again.")
    return false


func open_saved() -> bool:
    var saved: String = _app.db.settings.get("tutorial_agent", "")
    if not available() or not PROVIDERS.has(saved): return false
    provider = saved
    _app.close_all()
    if not open_agent(false, false): _app.toast(message, "help")
    return true
