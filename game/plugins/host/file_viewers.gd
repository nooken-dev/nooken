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


func register(plugin: String, id: String, label: String, extensions: Array, page := PAGE, icon: Variant = "eye",
        host_preview := Callable(), host_asset := "") -> void:
    var key := plugin + ":" + id
    if _entries.has(key): return
    var entry := {"key": key, "plugin": plugin, "id": id, "label": label, "icon": icon,
        "extensions": extensions, "page": page}
    if host_preview.is_valid() and not host_asset.is_empty():
        entry.merge({"host_preview": host_preview, "host_asset": host_asset})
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
    if _entries.has(preferred) and extension in _entries[preferred].extensions and _matches_asset(_entries[preferred], item):
        return _entries[preferred]
    for viewer: Dictionary in _extensions[extension]:
        if _matches_asset(viewer, item): return viewer
    return {}


func _matches_asset(viewer: Dictionary, item: Dictionary) -> bool:
    return not viewer.has("host_asset") or item.get("asset") == viewer.host_asset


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
    if viewer.is_empty() or viewer.page != PAGE or not item.get("asset") or extension not in viewer.extensions \
            or not _matches_asset(viewer, item):
        _app.back.call_deferred()
        return
    var group: String = "plugins." + viewer.plugin + "."
    var frame: VBoxContainer = _app.ui.window(viewer.label, 730, 575, item.filename, false, group)
    var status := U.wrap(U.txt(frame, L10n.text("Preparing preview…"), U.SMALL, group + "soft"))
    var scroll := U.scroll(frame, 160)
    U.stretch(scroll, true)
    var content := U.sheet(scroll, group + "white", U.R_CONTROL, U.LG, U.MD)
    U.stretch(content)
    var result := U.wrap(U.txt(content, "", U.BODY, group + "ink", U.REGULAR))
    var receive := func(response: Dictionary):
        if not is_instance_valid(status): return
        if response.has("error"):
            var message: Variant = response.error
            status.text = message.strip_escapes().left(200) if message is String else L10n.text("The file could not be previewed.")
            return
        var title: Variant = response.get("title")
        status.text = title.strip_escapes().left(120) if title is String else ""
        var preview: Variant = response.get("text")
        result.text = _preview_text(preview) if preview is String else L10n.text("This plugin returned no preview.")
    if viewer.has("host_preview"):
        viewer.host_preview.call(item, receive)
        return
    _app.service.request("plugin_file_preview", {"asset": item.asset},
        _file_read.bind(viewer, extension, item.filename, _request, receive))


func _preview_text(text: String) -> String:
    var lines := text.left(8000).replace("\r\n", "\n").replace("\r", "\n").split("\n")
    for index in lines.size(): lines[index] = lines[index].strip_escapes()
    return "\n".join(lines)


func _file_read(data: Dictionary, viewer: Dictionary, extension: String, filename: String, ticket: int, receive: Callable) -> void:
    if ticket != _request or _app.mode != PAGE or _app.args.get("viewer") != viewer.key or not _entries.has(viewer.key):
        return
    if data.has("error"):
        receive.call(data)
        return
    data["viewer"] = viewer.id
    data["extension"] = extension
    data["filename"] = filename.strip_escapes().left(160)
    # The service response passes through Godot's JSON parser, which reads numbers as floats.
    data["size"] = int(data["size"])
    if not _manager.request_file_preview(viewer.plugin, data, receive):
        receive.call({"error": L10n.text("The preview worker is busy. Open this file again in a moment.")})
