extends Logger
## Godot can log from worker threads. Entries are immutable once published.

const LIMIT := 20000
const TerminalOutput = preload("res://ui/debug_console/terminal_output.gd")
const ECHO_LIMIT := 1024
const ECHO_AGE_MS := 5000
enum Level {INFO, WARNING, ERROR}
const LABELS := ["INFO", "WARN", "ERROR"]

static var _instance: Logger
var session := Crypto.new().generate_random_bytes(8).hex_encode()
var _lock := Mutex.new()
var _entries: Array[Dictionary] = []
var _terminal := TerminalOutput.new()
var _echoes := {}
var _oldest := 0
var _errors := 0
var _version := 0


static func start() -> Logger:
    if not _instance:
        _instance = new()
        OS.add_logger(_instance)
    return _instance


func event(message: String) -> void:
    _append(Level.INFO, message, "game")


func _log_message(message: String, error: bool) -> void:
    _append(Level.ERROR if error else Level.INFO, message, "engine", message)


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
        _editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
    var level := Level.WARNING if error_type == ERROR_TYPE_WARNING else Level.ERROR
    var detail := rationale if rationale else code
    var message := "%s\n    %s:%d @ %s" % [detail, file, line, function]
    for trace in backtraces:
        for i in mini(4, trace.get_frame_count()):
            message += "\n    %s:%d @ %s" % [trace.get_frame_file(i), trace.get_frame_line(i), trace.get_frame_function(i)]
        if trace.get_frame_count(): break
    var echo := detail
    if _terminal.path:
        echo += "\n   at: %s (%s:%d)" % [function, file, line]
        for trace in backtraces:
            if trace.get_frame_count(): echo += "\n" + trace.format(3)
    _append(level, message, "engine", echo)


func _append(level: Level, message: String, source: String, echo := "") -> void:
    var clean := message.left(2048).strip_edges()
    if not clean: return
    _lock.lock()
    if _terminal.path and echo: _remember_echoes(echo)
    if source == "terminal" and _consume_echo(clean):
        _lock.unlock()
        return
    _version += 1
    var entry := {"sequence": _version, "time": Time.get_time_string_from_system(),
        "level": level, "message": clean, "source": source}
    if _entries.size() < LIMIT:
        _entries.append(entry)
    else:
        if _entries[_oldest].level == Level.ERROR: _errors -= 1
        _entries[_oldest] = entry
        _oldest = (_oldest + 1) % LIMIT
    if level == Level.ERROR: _errors += 1
    _lock.unlock()


func _remember_echoes(text: String) -> void:
    var now := Time.get_ticks_msec()
    for line in text.left(16384).split("\n", false):
        var key := _terminal.echo_key(_terminal.plain(line))
        if not key: continue
        if not _echoes.has(key) and _echoes.size() >= ECHO_LIMIT:
            _echoes.erase(_echoes.keys()[0])
        var echo: Array = _echoes.get(key, [0, 0])
        _echoes[key] = [echo[0] + 1 if now - echo[1] < ECHO_AGE_MS else 1, now]


func _consume_echo(line: String) -> bool:
    var key := _terminal.echo_key(line)
    if not _echoes.has(key): return false
    var echo: Array = _echoes[key]
    if Time.get_ticks_msec() - echo[1] >= ECHO_AGE_MS:
        _echoes.erase(key)
        return false
    if echo[0] == 1: _echoes.erase(key)
    else: echo[0] -= 1
    return true


func collect_terminal() -> void:
    for line in _terminal.lines():
        if not line: continue
        var tag := _terminal.tag(line)
        var level := Level.WARNING if tag in ["warn", "warning"] else (Level.ERROR if tag else Level.INFO)
        _append(level, line, "terminal")


static func format(entry: Dictionary) -> String:
    var marker := "[terminal] " if entry.source == "terminal" else ""
    return "%s  %-5s  %s%s" % [entry.time, LABELS[entry.level], marker, entry.message]


func snapshot(since: int, include_entries := true) -> Dictionary:
    _lock.lock()
    var version := _version
    var errors := _errors
    var oldest := _oldest
    var entries := _entries.duplicate() if version != since and include_entries else []
    _lock.unlock()
    if version == since: return {}
    if oldest and include_entries:
        entries = entries.slice(oldest) + entries.slice(0, oldest)
    return {"version": version, "entries": entries, "errors": errors}


func clear() -> void:
    _terminal.skip_to_end()
    _lock.lock()
    _entries.clear()
    _oldest = 0
    _errors = 0
    _version += 1
    _lock.unlock()
