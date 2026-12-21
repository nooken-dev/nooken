extends Node
## Read only the bounded, local event feed published by the Hermes observer plugin.
signal changed(activity: String)
signal notice(message: String)

const MAX_EVENTS := 64
const MAX_BYTES := 2048
const EXPIRES_SECONDS := 900

var activity := "idle"
var _directory := ""
var _seen := {}
var _sessions := {}
var _speaking_until := 0.
var _poll := Timer.new()


func start(directory: String) -> void:
    _directory = directory
    process_mode = Node.PROCESS_MODE_ALWAYS
    add_child(_poll)
    if directory.is_empty(): return
    _scan(false)
    _poll.ignore_time_scale = true
    _poll.wait_time = .4
    _poll.timeout.connect(_scan)
    _poll.start()


func stop() -> void:
    if _poll.is_inside_tree(): _poll.stop()


func _scan(notify := true) -> void:
    var folder := DirAccess.open(_directory)
    var names := folder.get_files() if folder else PackedStringArray()
    names.sort()
    var latest := {}
    var now := Time.get_unix_time_from_system()
    for name: String in names.slice(-MAX_EVENTS):
        if not name.ends_with(".json") or name.length() != 58: continue
        latest[name] = true
        if _seen.has(name): continue
        var file := FileAccess.open(_directory.path_join(name), FileAccess.READ)
        if not file or file.get_length() > MAX_BYTES: continue
        var event: Variant = JSON.parse_string(file.get_as_text())
        if event is Dictionary and event.get("version") == 1: _apply(event, now, notify)
    _seen = latest
    for session: String in _sessions.keys():
        if now - _sessions[session].time > EXPIRES_SECONDS: _sessions.erase(session)
    var next := "speaking" if now < _speaking_until else ("working" if _sessions else "idle")
    for session: Dictionary in _sessions.values():
        if session.waiting:
            next = "attention"
            break
    if next != activity:
        activity = next
        changed.emit(activity)


func _apply(event: Dictionary, now: float, notify: bool) -> void:
    var session: Variant = event.get("session")
    var time: Variant = event.get("time")
    if not session is String or session.is_empty() or session.length() > 96: return
    if not (time is float or time is int) or time > now + 5. or now - time > EXPIRES_SECONDS: return
    var message := ""
    match event.get("kind"):
        "started", "resumed": _sessions[session] = {"time": time, "waiting": false}
        "tool":
            if _sessions.has(session): _sessions[session].time = time
        "waiting":
            var already: bool = _sessions.get(session, {}).get("waiting", false)
            _sessions[session] = {"time": time, "waiting": true}
            if not already: message = "Hermes needs your attention in its dashboard."
        "reply":
            _sessions.erase(session)
            _speaking_until = time + 3.6
            message = _output(event, "Hermes has a reply in its dashboard.")
        "ended": _sessions.erase(session)
        "failed", "interrupted":
            _sessions.erase(session)
            message = "Hermes stopped." if event.kind == "interrupted" else "Hermes couldn't finish. See its dashboard."
    if notify and message: notice.emit(message)


static func _output(event: Dictionary, fallback: String) -> String:
    var words: Variant = event.get("preview")
    return "Hermes · " + words.left(148) if words is String and not words.is_empty() else fallback
