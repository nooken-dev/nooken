extends Logger
## Godot can log from worker threads. Entries are immutable once published.

const LIMIT := 20000
enum Level {INFO, WARNING, ERROR}
const LABELS := ["INFO", "WARN", "ERROR"]

static var _instance: Logger
var session := Crypto.new().generate_random_bytes(8).hex_encode()
var _lock := Mutex.new()
var _entries: Array[Dictionary] = []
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
    _append(Level.ERROR if error else Level.INFO, message, "engine")


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
        _editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
    var level := Level.WARNING if error_type == ERROR_TYPE_WARNING else Level.ERROR
    var message := "%s\n    %s:%d @ %s" % [rationale if rationale else code, file, line, function]
    for trace in backtraces:
        for i in mini(4, trace.get_frame_count()):
            message += "\n    %s:%d @ %s" % [trace.get_frame_file(i), trace.get_frame_line(i), trace.get_frame_function(i)]
        if trace.get_frame_count(): break
    _append(level, message, "engine")


func _append(level: Level, message: String, source: String) -> void:
    var clean := message.left(2048).strip_edges()
    if not clean: return
    _lock.lock()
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


static func format(entry: Dictionary) -> String:
    return "%s  %-5s  %s" % [entry.time, LABELS[entry.level], entry.message]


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
    _lock.lock()
    _entries.clear()
    _oldest = 0
    _errors = 0
    _version += 1
    _lock.unlock()
