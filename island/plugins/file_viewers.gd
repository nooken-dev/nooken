extends Node
## File handlers are visible only while their owning plugin is active.
const U := preload("res://ui/paint.gd")
const PAGE := "plugin_file_viewer"

var _app
var _manager
var _entries: Dictionary[String, Dictionary] = {}
var _extensions: Dictionary[String, Array] = {}
var _request := 0


func setup(app, manager) -> void:
    _app = app
    _manager = manager
    _app.pages[PAGE] = _draw


func register(plugin: String, id: String, label: String, extensions: Array, page := PAGE, icon: Variant = "eye") -> void:
    var key := plugin + ":" + id
    if _entries.has(key): return
    var entry := {"key": key, "plugin": plugin, "id": id, "label": label, "icon": icon,
        "extensions": extensions, "page": page}
    _entries[key] = entry
    for extension: String in extensions:
        var handlers: Array = _extensions.get_or_add(extension, [])
        handlers.append(entry)
        handlers.sort_custom(_precedes)


func forget(plugin: String, closing: bool) -> void:
    var prefix := plugin + ":"
    for key: String in _entries.keys():
        if not key.begins_with(prefix): continue
        var entry := _entries[key]
        for extension: String in entry.extensions:
            _extensions[extension].erase(entry)
            if _extensions[extension].is_empty(): _extensions.erase(extension)
        _entries.erase(key)
    for index in range(_app.trail.size() - 1, -1, -1):
        var step: Array = _app.trail[index]
        if step[0] == PAGE and String(step[1].get("viewer", "")).begins_with(prefix):
            _app.trail.remove_at(index)
    if not closing and _app.mode == PAGE and String(_app.args.get("viewer", "")).begins_with(prefix):
        _app.back()


func match_file(item: Dictionary) -> Dictionary:
    if not item.get("asset"): return {}
    var extension: String = item.get("filename", "").get_extension().to_lower()
    if not _extensions.has(extension): return {}
    var preferred := U.Config.text("plugins.file_viewers", extension, "")
    if _entries.has(preferred) and extension in _entries[preferred].extensions: return _entries[preferred]
    return _extensions[extension][0]


func _precedes(a: Dictionary, b: Dictionary) -> bool:
    if (a.page == PAGE) != (b.page == PAGE): return a.page != PAGE
    return a.key < b.key


func open_file(id: String) -> bool:
    var viewer := match_file(_app.db.objects.get(id, {}))
    if viewer.is_empty(): return false
    _app.open(viewer.page, {"id": id, "viewer": viewer.key})
    return true


func _draw(args: Dictionary) -> void:
    _request += 1
    var item: Dictionary = _app.db.objects.get(args.get("id", ""), {})
    var viewer: Dictionary = _entries.get(args.get("viewer", ""), {})
    var extension: String = item.get("filename", "").get_extension().to_lower()
    if viewer.is_empty() or viewer.page != PAGE or not item.get("asset") or extension not in viewer.extensions:
        _app.back.call_deferred()
        return
    var group: String = "plugins." + viewer.plugin + "."
    var frame: VBoxContainer = _app.ui.window(viewer.label, 730, 575, item.filename, false, group)
    var status := U.wrap(U.txt(frame, "Preparing preview…", U.SMALL, group + "soft"))
    var scroll := U.scroll(frame, 160)
    U.stretch(scroll, true)
    var content := U.sheet(scroll, group + "white", U.R_CONTROL, U.LG, U.MD)
    U.stretch(content)
    var result := U.wrap(U.txt(content, "", U.BODY, group + "ink", U.REGULAR))
    var receive := func(response: Dictionary):
        if not is_instance_valid(status): return
        if response.has("error"):
            var message: Variant = response.error
            status.text = message.strip_escapes().left(200) if message is String else "The file could not be previewed."
            return
        var title: Variant = response.get("title")
        status.text = title.strip_escapes().left(120) if title is String else ""
        var preview: Variant = response.get("text")
        result.text = preview.strip_escapes().left(8000) if preview is String else "This plugin returned no preview."
    _app.service.request("plugin_file_preview", {"asset": item.asset},
        _file_read.bind(viewer, extension, item.filename, _request, receive))


func _file_read(data: Dictionary, viewer: Dictionary, extension: String, filename: String, ticket: int, receive: Callable) -> void:
    if ticket != _request or _app.mode != PAGE or _app.args.get("viewer") != viewer.key or not _entries.has(viewer.key):
        return
    if data.has("error"):
        receive.call(data)
        return
    data["viewer"] = viewer.id
    data["extension"] = extension
    data["filename"] = filename.strip_escapes().left(160)
    if not _manager.request_file_preview(viewer.plugin, data, receive):
        receive.call({"error": "The preview worker is busy. Open this file again in a moment."})
