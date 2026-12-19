extends Logger
## Godot can log from worker threads. Only the console reads the captured text.

const LIMIT := 300
enum Level {INFO, WARNING, ERROR}
const LABELS := ["INFO", "WARN", "ERROR"]

static var _instance: Logger
var _lock := Mutex.new()
var _entries: Array = []
var _version := 0


static func start() -> Logger:
    if not _instance:
        _instance = new()
        OS.add_logger(_instance)
    return _instance


func event(message: String) -> void:
    _append(Level.INFO, message)


func _log_message(message: String, error: bool) -> void:
    _append(Level.ERROR if error else Level.INFO, message)


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
        _editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
    var level := Level.WARNING if error_type == ERROR_TYPE_WARNING else Level.ERROR
    var message := "%s\n    %s:%d @ %s" % [rationale if rationale else code, file, line, function]
    for trace in backtraces:
        for i in mini(4, trace.get_frame_count()):
            message += "\n    %s:%d @ %s" % [trace.get_frame_file(i), trace.get_frame_line(i), trace.get_frame_function(i)]
        if trace.get_frame_count(): break
    _append(level, message)


func _append(level: Level, message: String) -> void:
    var clean := message.left(2048).strip_edges()
    if not clean: return
    var text := "%s  %-5s  %s" % [Time.get_time_string_from_system(), LABELS[level], clean]
    _lock.lock()
    _entries.append([level, text])
    if _entries.size() > LIMIT: _entries.pop_front()
    _version += 1
    _lock.unlock()


func snapshot(since: int) -> Dictionary:
    _lock.lock()
    var version := _version
    var entries := _entries.duplicate() if version != since else []
    _lock.unlock()
    if version == since: return {}
    return {"version": version, "entries": entries}


func clear() -> void:
    _lock.lock()
    _entries.clear()
    _version += 1
    _lock.unlock()
