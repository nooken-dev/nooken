extends RefCounted
## An ordered set of native launch IDs, saved in the sandbox profile.
const Apps := preload("res://desktop/linux_apps.gd")
const SECTION := "dock"
const KEY := "apps"

signal changed

var ids: Array[String]:
    get: return _ids.duplicate()

var _ids: Array[String] = []
var _desktop
var _path := ""
var _apps: Array = []
var _revision := -1


func setup(desktop, path: String) -> void:
    _desktop = desktop
    _path = path
    var config := ConfigFile.new()
    if config.load(path) == OK:
        var saved: Variant = config.get_value(SECTION, KEY, PackedStringArray())
        if saved is PackedStringArray or saved is Array:
            for kind: Variant in saved:
                if kind is String and (Apps.TERMS.has(kind) or Apps.desktop_id(kind)) and kind not in _ids:
                    _ids.append(kind)
    _refresh()
    desktop.changed.connect(_refresh)


func apps() -> Array:
    return _apps.duplicate()


func app_title(kind: String) -> String:
    for app: Dictionary in _apps:
        if app.kind == kind: return app.title
    return L10n.text(Apps.display_name(kind))


func app_icon(kind: String) -> Texture2D:
    return Apps.native_icon(kind)


func set_pinned(kind: String, value: bool) -> bool:
    if value == (kind in _ids): return false
    if value and not _apps.any(func(app: Dictionary): return app.kind == kind): return false
    var next := _ids.duplicate()
    if value: next.append(kind)
    else: next.erase(kind)
    return _save(next)


func move(kind: String, direction: int) -> bool:
    var index := _ids.find(kind)
    if index < 0 or direction == 0: return false
    var target := index + signi(direction)
    if target < 0 or target >= _ids.size(): return false
    var next := _ids.duplicate()
    next[index] = next[target]
    next[target] = kind
    return _save(next)


func _refresh() -> void:
    var choices: Array = _desktop.host.choices
    if _revision == Apps.revision and choices == _apps: return
    _revision = Apps.revision
    _apps = choices.duplicate(true)
    changed.emit()


func _save(next: Array[String]) -> bool:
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
    _ids = next
    changed.emit()
    return true
