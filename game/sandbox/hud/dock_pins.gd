extends RefCounted
## Numbered Sandbox dock slots, saved in the Sandbox profile.
const Apps := preload("res://desktop/linux_apps.gd")
const DEFAULT_ACTIONS := ["apps", "windows", "next", "tile", "hide", "left", "right", "center"]
const LAUNCH_PREFIX := "launch:"
const SECTION := "dock"
const KEY := "slots"

signal changed

var slots: Array[String]:
    get: return _slots.duplicate()

var _slots: Array[String] = []
var _desktop
var _path := ""
var _apps: Array = []
var _revision := -1


func setup(desktop, path: String) -> void:
    if is_instance_valid(_desktop) and _desktop.changed.is_connected(_refresh):
        _desktop.changed.disconnect(_refresh)
    _desktop = desktop
    _path = path
    _slots.assign(DEFAULT_ACTIONS)
    _load()
    _revision = -1
    _desktop.changed.connect(_refresh)
    _refresh()


func slot_action(index: int) -> String:
    return _slots[index] if index >= 0 and index < _slots.size() else ""


func assign_slot(index: int, action: String) -> bool:
    if index < 0 or index >= _slots.size() or action == _slots[index]: return false
    var source := _slots.find(action) if action else -1
    if action and source < 0 and action not in DEFAULT_ACTIONS:
        if not _launch_action(action) or not app_available(action.trim_prefix(LAUNCH_PREFIX)):
            return false
    var next := _slots.duplicate()
    if source >= 0: next[source] = ""
    next[index] = action
    return _commit(next)


## Return the new slot index, or -1 if the profile could not be written.
func add_slot() -> int:
    var index := _slots.size()
    var next := _slots.duplicate()
    next.append("")
    return index if _commit(next) else -1


func apps() -> Array:
    return _apps.duplicate(true)


func app_available(kind: String) -> bool:
    return _apps.any(func(app: Dictionary): return app.kind == kind)


func app_title(kind: String) -> String:
    for app: Dictionary in _apps:
        if app.kind == kind: return app.title
    return L10n.text(Apps.display_name(kind))


func app_icon(kind: String) -> Texture2D:
    return Apps.native_icon(kind)


func _refresh() -> void:
    var choices: Array = _desktop.host.choices
    if _revision == Apps.revision and choices == _apps: return
    _revision = Apps.revision
    _apps = choices.duplicate(true)
    changed.emit()


func _load() -> void:
    var config := ConfigFile.new()
    if config.load(_path) != OK: return
    var saved: Variant = config.get_value(SECTION, KEY, false)
    if saved is Array or saved is PackedStringArray:
        _slots.clear()
        var seen := {}
        for entry: Variant in saved:
            if entry is String and not seen.has(entry) and (entry in DEFAULT_ACTIONS or _launch_action(entry)):
                _slots.append(entry)
                seen[entry] = true
            else:
                _slots.append("")
        _slots.resize(maxi(_slots.size(), DEFAULT_ACTIONS.size()))
        return

    var pins: Variant = config.get_value(SECTION, "apps", false)
    if not (pins is Array or pins is PackedStringArray): return
    for kind: Variant in pins:
        if kind is String and _catalog_id(kind):
            var action: String = LAUNCH_PREFIX + kind
            if action not in _slots: _slots.append(action)
    _write(_slots)


static func _launch_action(action: String) -> bool:
    return action.begins_with(LAUNCH_PREFIX) and _catalog_id(action.trim_prefix(LAUNCH_PREFIX))


static func _catalog_id(kind: String) -> bool:
    return Apps.TERMS.has(kind) or Apps.desktop_id(kind)


func _commit(next: Array[String]) -> bool:
    if not _write(next): return false
    _slots = next
    changed.emit()
    return true


func _write(next: Array[String]) -> bool:
    if _path.is_empty(): return false
    var config := ConfigFile.new()
    config.set_value(SECTION, KEY, PackedStringArray(next))
    var result := DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
    if result == OK:
        var temporary := "%s.%d.tmp" % [_path, OS.get_process_id()]
        result = config.save(temporary)
        if result == OK: result = DirAccess.rename_absolute(temporary, _path)
        if result != OK and FileAccess.file_exists(temporary):
            DirAccess.remove_absolute(temporary)
    if result != OK:
        _desktop.notice.emit(L10n.text("Could not save the dock setting."))
        return false
    return true
