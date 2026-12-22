extends RefCounted


static func has_mouse() -> bool:
    if OS.get_name() != "Linux": return false
    var input := "/sys/class/input"
    for name in DirAccess.get_directories_at(input):
        if not name.begins_with("event"): continue
        var device := FileAccess.get_file_as_string(input.path_join(name).path_join("dev")).strip_edges()
        if device.is_empty(): continue
        var properties := FileAccess.get_file_as_string("/run/udev/data/c" + device).split("\n")
        if "E:ID_INPUT_MOUSE=1" in properties and not (
                "E:ID_INPUT_TOUCHPAD=1" in properties or "E:ID_INPUT_POINTINGSTICK=1" in properties
                or "E:ID_INPUT_TOUCHSCREEN=1" in properties):
            return true
    return false


static func zoom_direction(event: InputEvent) -> int:
    if not event is InputEventKey or not event.pressed or event.echo or event.ctrl_pressed \
            or event.alt_pressed or event.meta_pressed:
        return 0
    var key: int = event.keycode if event.keycode else event.physical_keycode
    if key in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD]: return -1
    if key in [KEY_MINUS, KEY_KP_SUBTRACT]: return 1
    return 0
