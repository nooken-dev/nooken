extends Node
## Owns preview downloads and distributes status to currently visible world instances.

const Model := preload("res://plugins/host/live_model.gd")
const Assets := preload("res://plugins/host/assets.gd")
const STATUS_LIMIT := 16 * 1024
const MAX_RAW_EDGE := 1000.
const MAX_PREVIEWS := 4
const MAX_REQUESTS := 2
const MAX_INSTANCES := 32
const RETRY_MS := 700
const EXPIRY_MS := 3500

var _models: Dictionary[String, Dictionary] = {}
var _next_fetch: Dictionary[String, int] = {}
var _requests := 0


func fast(id: String) -> bool:
    var instances := _visible(id)
    for model: String in instances:
        var entry := _models.get(_key(id, model), {}) as Dictionary
        if entry.get("active", false): return true
    return false


func expire() -> void:
    var time := Time.get_ticks_msec()
    for key: String in _models.keys():
        if time - int(_models[key].received) > EXPIRY_MS:
            var entry := _models[key]
            for node: Node in get_tree().get_nodes_in_group(Model.GROUP):
                if node.plugin_id == entry.plugin and node.model_id == entry.model: node.reset()
            _forget(key)


func reset(id: String) -> void:
    for node: Node in get_tree().get_nodes_in_group(Model.GROUP):
        if node.plugin_id == id: node.reset()
    for key: String in _models.keys():
        if _models[key].plugin == id: _forget(key)
    for key: String in _next_fetch.keys():
        if key.begins_with(id + ":"): _next_fetch.erase(key)


func accept(id: String, manifest: Dictionary, body: Variant, approved: Callable) -> Variant:
    var payload: Variant
    if body is String:
        var buffer: PackedByteArray = body.to_utf8_buffer()
        if buffer.size() <= STATUS_LIMIT and Assets._limited_nesting(buffer): payload = JSON.parse_string(body)
    var field: Variant = payload.get("models") if payload is Dictionary else null
    if not field is Dictionary or field.size() > Model.MAX_MODELS:
        reset(id)
        return _without_models(payload)
    var visible := _visible(id)
    for item: Dictionary in manifest.models:
        if not item.has("live"): continue
        var key := _key(id, item.id)
        var data: Variant = field.get(item.id)
        if visible.has(item.id) and data is Dictionary and data.get("active") is bool:
            _apply(id, item, manifest.local_service.origin, visible[item.id], data, approved)
        else:
            for node: Node in visible.get(item.id, []): node.reset()
            _forget(key)
    return _without_models(payload)


func _visible(id: String) -> Dictionary:
    var selected := {}
    var count := 0
    for node: Node in get_tree().get_nodes_in_group(Model.GROUP):
        if node.plugin_id != id: continue
        if not node.visible_model() or count >= MAX_INSTANCES:
            node.reset()
            continue
        if not selected.has(node.model_id): selected[node.model_id] = []
        selected[node.model_id].append(node)
        count += 1
    return selected


func _apply(id: String, item: Dictionary, origin: String, nodes: Array, data: Dictionary, approved: Callable) -> void:
    var parts: Variant = data.get("parts", {})
    if not parts is Dictionary or parts.size() > Model.MAX_PARTS: parts = {}
    for node: Node in nodes: node.apply(parts, data.active)
    var key := _key(id, item.id)
    var preview := _preview(data.get("preview")) if item.live.has("preview") else {}
    var entry := _models.get(key, {}) as Dictionary
    if entry.get("key", "") != preview.get("key", ""):
        _forget(key)
        for node: Node in nodes: node.clear_preview()
        entry = {}
    if entry.is_empty():
        if _models.size() >= MAX_PREVIEWS: return
        entry = {"plugin": id, "model": item.id, "key": preview.get("key", ""), "cache": {},
            "request": null, "attempts": 0}
        _models[key] = entry
    entry.active = data.active
    entry.received = Time.get_ticks_msec()
    if preview.is_empty(): return
    if not entry.cache.is_empty():
        for node: Node in nodes: node.show_preview(entry.key, entry.cache, preview)
    elif not entry.request and _requests < MAX_REQUESTS and entry.attempts < 16 and _next_fetch.get(key, 0) <= entry.received:
        _download(key, origin + item.live.preview.path, approved)


func _download(key: String, url: String, approved: Callable) -> void:
    if not approved.is_valid() or not approved.call(): return
    var entry := _models[key]
    var request := HTTPRequest.new()
    request.max_redirects = 0
    request.accept_gzip = false
    # Decode remains on the game thread, but reading a multi-megabyte model
    # should not consume one transfer chunk per rendered frame.
    request.use_threads = true
    request.download_chunk_size = 256 * 1024
    request.timeout = 5.0
    request.body_size_limit = Assets.MAX_GLB
    entry.request = request
    entry.attempts += 1
    _next_fetch[key] = Time.get_ticks_msec() + RETRY_MS
    _requests += 1
    add_child(request)
    request.request_completed.connect(_loaded.bind(key, request, approved), CONNECT_ONE_SHOT)
    if request.request(url, ["Accept: model/gltf-binary"]) != OK: _release(entry)


func _loaded(result: int, status: int, headers: PackedStringArray, bytes: PackedByteArray,
        key: String, request: HTTPRequest, approved: Callable) -> void:
    var entry := _models.get(key, {}) as Dictionary
    if entry.get("request") != request: return
    _release(entry)
    if result != HTTPRequest.RESULT_SUCCESS or status != 200 or not approved.is_valid() or not approved.call(): return
    var response_key := ""
    var media_type := ""
    for header: String in headers:
        var value := header.substr(header.find(":") + 1).strip_edges()
        match header.get_slice(":", 0).to_lower():
            "x-nooken-preview-key": response_key = value
            "content-type": media_type = value.to_lower().get_slice(";", 0).strip_edges()
    if response_key != entry.key or media_type != "model/gltf-binary": return
    var model := _pack_preview(bytes)
    if not model.is_empty(): entry.cache = model


func _release(entry: Dictionary) -> void:
    var request: HTTPRequest = entry.request
    if not is_instance_valid(request): return
    entry.request = null
    _requests -= 1
    request.cancel_request()
    request.queue_free()


func _forget(key: String) -> void:
    if not _models.has(key): return
    _release(_models[key])
    _models.erase(key)


static func _preview(data: Variant) -> Dictionary:
    if not data is Dictionary: return {}
    var key: Variant = data.get("key")
    if not key is String or key.is_empty() or key.length() > 64: return {}
    for character in key:
        if character not in "abcdefghijklmnopqrstuvwxyz0123456789_-": return {}
    var offset: Variant = Model.vector(data.get("offset"))
    var size: Variant = Model.vector(data.get("size"))
    var progress: Variant = data.get("progress")
    if offset == null or size == null or minf(size.x, minf(size.y, size.z)) <= 0. \
            or not (progress is int or progress is float) or not is_finite(progress) or progress < 0. or progress > 1.: return {}
    return {"key": key, "offset": offset, "size": size, "progress": float(progress)}


static func _pack_preview(bytes: PackedByteArray) -> Dictionary:
    var decoded := Assets.model(bytes)
    if decoded.has("error"): return {}
    var bounds: AABB = decoded.bounds
    var size := bounds.size
    if size.y <= .0001 or maxf(size.x, maxf(size.y, size.z)) > MAX_RAW_EDGE:
        decoded.scene.free()
        return {}
    var packed := Assets.pack_static(decoded)
    return {} if packed.has("error") else packed


static func _key(plugin: String, model: String) -> String:
    return plugin + ":" + model


static func _without_models(payload: Variant) -> Variant:
    if not payload is Dictionary: return null
    payload.erase("models")
    var body := JSON.stringify(payload)
    return body if body.to_utf8_buffer().size() <= 2048 else null
