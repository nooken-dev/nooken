extends Node
## Read approved HTTP paths on the local IPv4 loopback interface.
signal response(id: String, body: Variant)

const MAX_BODY := 2048
const MAX_REQUESTS := 4
var _requests: Dictionary[String, HTTPRequest] = {}
var _pending: Dictionary[String, Dictionary] = {}
var _available: Dictionary[String, bool] = {}
var _draining := false
var _stopped := false


func available(id: String) -> bool:
    return _available.get(id, false)


func poll_service(id: String, service: Dictionary, approved := Callable(), maximum := MAX_BODY) -> void:
    if _stopped or not is_inside_tree() or service.status_path.is_empty(): return
    if _requests.has(id) or _pending.has(id): return
    # The active plugin set bounds this queue. A fixed cutoff would starve later IDs every interval.
    _pending[id] = {"url": service.origin + service.status_path, "approved": approved, "maximum": maximum}
    _drain()


func _drain() -> void:
    if _draining or _pending.is_empty() or _requests.size() >= MAX_REQUESTS: return
    _draining = true
    var budget := MAX_REQUESTS
    while not _pending.is_empty() and _requests.size() < MAX_REQUESTS and not is_queued_for_deletion():
        # Synchronous failures or reentrant cancellation can free a slot during _start.
        if not budget:
            await get_tree().process_frame
            budget = MAX_REQUESTS
            continue
        budget -= 1
        var id := _first_pending()
        var job := _pending[id]
        _pending.erase(id)
        _start(id, job.url, job.approved, job.maximum)
    _draining = false


func _first_pending() -> String:
    # Take the oldest ID without copying the entire key set or erasing during iteration.
    for id: String in _pending: return id
    return ""


func _start(id: String, url: String, approved: Callable, maximum: int) -> void:
    if not approved.is_null() and (not approved.is_valid() or not approved.call()): return
    var request := HTTPRequest.new()
    request.timeout = 1.5
    request.body_size_limit = maximum
    request.max_redirects = 0
    # Nonblocking loopback reads let revocation cancel even a peer withholding its response.
    request.use_threads = false
    request.accept_gzip = false
    _requests[id] = request
    add_child(request)
    if _requests.get(id) != request: return
    request.request_completed.connect(_complete.bind(id, request, approved, maximum), CONNECT_ONE_SHOT)
    if request.request(url, PackedStringArray(["Accept: application/json"])) != OK:
        forget(id)
        response.emit(id, null)


func shutdown() -> void:
    _stopped = true
    _pending.clear()
    _available.clear()
    for id: String in _requests.keys(): forget(id)


func _exit_tree() -> void:
    shutdown()


func forget(id: String) -> void:
    _pending.erase(id)
    _available.erase(id)
    var request: HTTPRequest = _requests.get(id)
    if not request: return
    _requests.erase(id)
    request.cancel_request()
    request.queue_free()
    _drain()


func _complete(result: int, status: int, headers: PackedStringArray, bytes: PackedByteArray,
        id: String, request: HTTPRequest, approved: Callable, maximum: int) -> void:
    if _requests.get(id) != request: return
    _requests.erase(id)
    request.queue_free()
    var body: Variant = null
    var allowed: bool = approved.is_null() or (approved.is_valid() and approved.call())
    if allowed and result == HTTPRequest.RESULT_SUCCESS and status == 200 and bytes.size() <= maximum:
        for header: String in headers:
            if header.to_lower().get_slice(";", 0).strip_edges() == "content-type: application/json":
                var decoded := bytes.get_string_from_utf8()
                if decoded.to_utf8_buffer() == bytes: body = decoded
                break
    _available[id] = body != null
    response.emit(id, body)
    _drain()
