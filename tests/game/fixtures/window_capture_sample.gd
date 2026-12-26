extends RefCounted
## One read-only display for the Web capture of the last-window shortcut.
## The real player uses its own terminal and never installs this transport.

const TOKEN := "capture-terminal"
var _fallback: Object
var _window := {}
var _active := -1
var _painted := false
var events: Array[String] = []


func _init(native: Object) -> void:
    _fallback = native


func desktop_command(host: int, action: String, slot: int, argument: String) -> String:
    if action == "launch":
        var request: Variant = JSON.parse_string(argument)
        if request is Dictionary and request.get("kind") == "terminal" and _window.is_empty():
            _window = {"id":-1, "kind":"terminal", "token":TOKEN, "title":"Terminal", "state":"starting",
                "computer":request.computer, "instance":request.instance, "width":640, "height":440, "frames":0}
            events.append("launch")
            return JSON.stringify({"started":true, "token":TOKEN})
    if not _window.is_empty():
        var live: bool = _window.state != "closed"
        match action:
            "list": return JSON.stringify({"windows":[_window] if live else []})
            "bind":
                if argument == TOKEN:
                    _window.id = slot
                    return JSON.stringify(_window)
            "focus":
                if slot == _window.id: _active = slot
                return JSON.stringify({"active":_active})
            "blur":
                _active = -1
                return "{}"
            "info": return JSON.stringify({"monitors":[_window], "active":_active})
            "pump": return JSON.stringify({"count":int(live), "refresh":not live})
            "resize", "take_move": return "{}"
            "close":
                if slot == _active and live:
                    events.append("close")
                    _window.state = "closed"
                    _active = -1
                    return "{}"
            "release":
                _window.clear()
                _painted = false
                return "{}"
    return _fallback.desktop_command(host, action, slot, argument)


func desktop_frame(slot: int) -> Array:
    if _window.is_empty() or slot != _window.id or _painted or _window.state == "closed": return []
    var frame := GradientTexture2D.new()
    frame.gradient = Gradient.new()
    frame.width = _window.width
    frame.height = _window.height
    _painted = true
    _window.frames = 1
    _window.state = "live"
    events.append("frame")
    return [Vector2i(frame.width,frame.height), frame, 1, 0, 0]


func desktop_pointer(_slot: int, _code: int, _pixel: Vector2i, _buttons: int) -> bool:
    return false


func desktop_key(_slot: int, _code: int, _text: int, _down: bool, _mods: int, _repeat: bool) -> bool:
    return false
