extends Node
## Read approved HTTP paths on the local IPv4 loopback interface.
signal response(id: String, body: Variant)

const MAX_BODY := 2048
const MAX_REQUESTS := 4
var _requests: Dictionary[String, HTTPRequest] = {}
var _available: Dictionary[String, bool] = {}


func available(id: String) -> bool:
    return _available.get(id, false)


func poll_service(id: String, service: Dictionary) -> void:
    if OS.has_feature("web") or service.status_path.is_empty() or _requests.has(id) or _requests.size() >= MAX_REQUESTS:
        return
    var request := HTTPRequest.new()
    request.timeout = 1.5
    request.body_size_limit = MAX_BODY
    request.max_redirects = 0
    request.use_threads = true
    request.accept_gzip = false
    add_child(request)
    _requests[id] = request
    request.request_completed.connect(_complete.bind(id, request), CONNECT_ONE_SHOT)
    if request.request(service.origin + service.status_path, PackedStringArray(["Accept: application/json"])) != OK:
        forget(id)
        response.emit(id, null)


func forget(id: String) -> void:
    _available.erase(id)
    var request: HTTPRequest = _requests.get(id)
    if not request: return
    _requests.erase(id)
    request.cancel_request()
    request.queue_free()


func _complete(result: int, status: int, headers: PackedStringArray, bytes: PackedByteArray, id: String, request: HTTPRequest) -> void:
    if _requests.get(id) != request: return
    _requests.erase(id)
    request.queue_free()
    var body: Variant = null
    if result == HTTPRequest.RESULT_SUCCESS and status == 200 and bytes.size() <= MAX_BODY:
        for header: String in headers:
            if header.to_lower().get_slice(";", 0).strip_edges() == "content-type: application/json":
                var decoded := bytes.get_string_from_utf8()
                if decoded.to_utf8_buffer() == bytes: body = decoded
                break
    _available[id] = body != null
    response.emit(id, body)
