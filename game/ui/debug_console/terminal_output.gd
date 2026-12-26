extends RefCounted
## The Linux launcher mirrors the process streams to a session transcript.
## Keep byte fragments until a complete line arrives, including UTF-8 text.

const READ_LIMIT := 65536
const LINE_LIMIT := 8192

var path := OS.get_environment("NOOKEN_TERMINAL_LOG")
var _offset := 0
var _pending := PackedByteArray()
var _skip_line := false
var _ansi := RegEx.create_from_string("\u001b\\[[0-?]*[ -/]*[@-~]")
var _severity := RegEx.create_from_string(
    "(?i)^(?:[0-9:.]+ +)?(?:\\[(error|fatal|critical|warn|warning)\\]|" +
    "(?:(?:script|shader|user) +)?(error|fatal|critical|warn|warning):)")


func lines() -> PackedStringArray:
    var result := PackedStringArray()
    if not path.is_absolute_path(): return result
    var file := FileAccess.open(path, FileAccess.READ)
    if not file: return result
    var length := file.get_length()
    if length < _offset:
        _offset = 0
        _pending.clear()
        _skip_line = false
    if length == _offset: return result
    file.seek(_offset)
    var bytes := file.get_buffer(mini(READ_LIMIT, length - _offset))
    _offset += bytes.size()
    var start := 0
    for i in bytes.size():
        if bytes[i] != 10: continue
        if not _skip_line:
            _append(bytes, start, i)
            result.append(plain(_pending.get_string_from_utf8()))
        _pending.clear()
        _skip_line = false
        start = i + 1
    if not _skip_line: _append(bytes, start, bytes.size())
    return result


func _append(bytes: PackedByteArray, start: int, end: int) -> void:
    var count := mini(end - start, LINE_LIMIT - _pending.size())
    if count > 0: _pending.append_array(bytes.slice(start, start + count))


func skip_to_end() -> void:
    if not path.is_absolute_path(): return
    var file := FileAccess.open(path, FileAccess.READ)
    if not file: return
    _pending.clear()
    _offset = file.get_length()
    _skip_line = false
    if _offset:
        file.seek(_offset - 1)
        _skip_line = file.get_8() != 10


func plain(line: String) -> String:
    return _ansi.sub(line, "", true).strip_escapes().strip_edges()


func tag(line: String) -> String:
    var match_ := _severity.search(line)
    if not match_: return ""
    var bracketed := match_.get_string(1)
    return (bracketed if bracketed else match_.get_string(2)).to_lower()


func echo_key(line: String) -> String:
    for prefix in ["WARNING: ", "ERROR: ", "SCRIPT ERROR: ", "SHADER ERROR: ", "USER ERROR: "]:
        if line.begins_with(prefix): return line.trim_prefix(prefix).left(2048)
    return line.left(2048)
