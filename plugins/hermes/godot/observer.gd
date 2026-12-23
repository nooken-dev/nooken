extends Node
## Read only the bounded, local event feed published by the Hermes observer plugin.
signal changed(activity: String)
signal children_changed
signal notice(message: String)

const MAX_EVENTS := 96
const MAX_BYTES := 2048
const EXPIRES_SECONDS := 900
const CHILD_VISIBLE_SECONDS := 3.
const PHASES := {"started": "thinking", "thinking": "thinking", "tool_started": "working", "tool": "working"}

var activity := "idle"
var children: Dictionary[String, Dictionary] = {}
var _directory := ""
var _seen := {}
var _sessions := {}
var _prompts := {}
var _questions := {}
var _child_sessions := {}
var _children_dirty := false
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


func acknowledge_replies() -> void:
    _questions.clear()
    _refresh(Time.get_unix_time_from_system())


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
        if event is Dictionary and event.get("version") == 1:
            _apply(event, now, notify)
            # Keep real short tool calls visible when their start, finish and
            # next model request all land in the same poll.
            if notify: _refresh(now)
    _seen = latest
    _refresh(now)


func _refresh(now: float) -> void:
    for id: String in _sessions.keys():
        if now - _sessions[id].time > EXPIRES_SECONDS: _sessions.erase(id)
    for times: Dictionary in [_questions, _child_sessions]:
        for id: String in times.keys():
            if now - times[id] > EXPIRES_SECONDS: times.erase(id)
    for session: String in _prompts.keys():
        var waiting: Dictionary = _prompts[session]
        for id: String in waiting.keys():
            if now - waiting[id] > EXPIRES_SECONDS: waiting.erase(id)
        if waiting.is_empty(): _prompts.erase(session)
    for child: String in children.keys():
        var state: Dictionary = children[child]
        if now - state.time > EXPIRES_SECONDS or (state.done and now >= state.until):
            children.erase(child)
            _children_dirty = true
    var next := "idle"
    if _prompts or _questions: next = "attention"
    elif _sessions:
        next = "thinking"
        for session: Dictionary in _sessions.values():
            if session.phase == "working":
                next = "working"
                break
    elif now < _speaking_until: next = "speaking"
    elif children: next = "working"
    if next != activity:
        activity = next
        changed.emit(activity)
    if _children_dirty:
        _children_dirty = false
        children_changed.emit()


func _apply(event: Dictionary, now: float, notify: bool) -> void:
    var session: Variant = event.get("session")
    var time: Variant = event.get("time")
    if not _identifier(session): return
    if not (time is float or time is int) or time > now + 5. or now - time > EXPIRES_SECONDS: return
    var kind := str(event.get("kind", ""))
    if kind in ["child_started", "child_finished"]:
        _child(event, now, notify)
        return
    if _child_sessions.has(session):
        _child_sessions[session] = time
        if children.has(session):
            var child := children[session]
            child.time = time
            if not child.done and PHASES.has(kind) and child.phase != PHASES[kind]:
                child.phase = PHASES[kind]
                _children_dirty = true
        if kind not in ["waiting", "resumed"]: return
    var message := ""
    match kind:
        "started":
            _questions.erase(session)
            _sessions[session] = {"time": time, "phase": "thinking"}
            var waiting: Dictionary = _prompts.get(session, {})
            waiting.erase("")
            if waiting.is_empty(): _prompts.erase(session)
        "thinking", "tool_started", "tool":
            if kind != "tool" or _sessions.has(session):
                _sessions[session] = {"time": time, "phase": PHASES[kind]}
        "waiting":
            var id: Variant = event.get("request", "")
            if id != "" and not _identifier(id): return
            var waiting: Dictionary = _prompts.get_or_add(session, {})
            if waiting.is_empty(): message = L10n.text("Hermes needs your attention in her dashboard.")
            waiting[id] = time
        "resumed":
            var id: Variant = event.get("request", "")
            var waiting: Dictionary = _prompts.get(session, {})
            if waiting.erase(id) and not _child_sessions.has(session):
                _sessions[session] = {"time": time, "phase": "working"}
            if waiting.is_empty(): _prompts.erase(session)
        "reply":
            _sessions.erase(session)
            _speaking_until = time + 3.6
            if notify and event.get("question") == true: _questions[session] = time
            message = _output(event, L10n.text("Hermes has a reply in her dashboard."))
        "ended": _sessions.erase(session)
        "failed", "interrupted":
            _sessions.erase(session)
            _prompts.erase(session)
            _questions.erase(session)
            message = L10n.text("Hermes stopped.") if event.kind == "interrupted" else L10n.text("Hermes couldn't finish. See her dashboard.")
    if notify and message: notice.emit(message)


func _child(event: Dictionary, now: float, notify: bool) -> void:
    var id: Variant = event.get("child")
    if not _identifier(id): return
    _child_sessions[id] = event.time
    _sessions.erase(id)
    if event.kind == "child_started":
        children[id] = {"time": event.time, "done": false, "phase": "idle", "until": now + CHILD_VISIBLE_SECONDS if notify else 0.}
        _children_dirty = true
    elif children.has(id):
        _prompts.erase(id)
        if notify:
            children[id].time = event.time
            children[id].done = true
            children[id].until = maxf(children[id].until, now + .65)
        else: children.erase(id)
        _children_dirty = true


static func _identifier(value: Variant) -> bool:
    return value is String and not value.is_empty() and value.length() <= 96


static func _output(event: Dictionary, fallback: String) -> String:
    var words: Variant = event.get("preview")
    return "Hermes · " + words.left(148) if words is String and not words.is_empty() else fallback
