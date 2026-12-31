extends Node
## Thumbnails are independent of catalog and ZIP requests. The row keeps its badge if art is unavailable.
const Assets := preload("res://plugins/host/assets.gd")
const Links := preload("res://features/board/cards.gd")

const MAX_ACTIVE := 3
const MAX_BYTES := 256 * 1024
const MAX_EDGE := 512
const THUMBNAIL_EDGE := 96
const HOSTS := ["dashboard.nooken.dev", "raw.githubusercontent.com"]

var sample: Callable
var _pending: Array[Array] = []
var _active := 0


func show_thumbnail(target: TextureRect, source: Variant) -> void:
    if not source is String or not source.begins_with("https://") \
            or not Links.bookmark_url_ok(source) or not Links.host(source) in HOSTS:
        return
    if sample.is_valid():
        _show(target, sample.call(source))
        return
    _pending.append([target, source])
    _request_next()


func _request_next() -> void:
    while _active < MAX_ACTIVE and not _pending.is_empty():
        var job: Array = _pending.pop_front()
        var client := HTTPRequest.new()
        client.timeout = 6.0
        client.max_redirects = 0
        client.body_size_limit = MAX_BYTES
        add_child(client)
        client.request_completed.connect(_received.bind(client, job[0]), CONNECT_ONE_SHOT)
        if client.request(job[1], ["Accept: image/png, image/webp"]) == OK:
            _active += 1
        else:
            client.queue_free()


func _received(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray,
        client: HTTPRequest, target: TextureRect) -> void:
    client.queue_free()
    _active -= 1
    if result == HTTPRequest.RESULT_SUCCESS and code == 200:
        _show(target, bytes)
    _request_next()


func _show(target: TextureRect, bytes: Variant) -> void:
    if not is_instance_valid(target) or not bytes is PackedByteArray or bytes.size() > MAX_BYTES:
        return
    var image := Assets.read_png(bytes, MAX_EDGE)
    if not image:
        var size := _webp_size(bytes)
        if size.x < 1 or size.y < 1 or maxi(size.x, size.y) > MAX_EDGE:
            return
        image = Image.new()
        if image.load_webp_from_buffer(bytes) != OK or image.get_size() != size:
            return
    var edge := maxi(image.get_width(), image.get_height())
    if edge > THUMBNAIL_EDGE:
        var fit := Vector2(image.get_size()) * (float(THUMBNAIL_EDGE) / edge)
        image.resize(maxi(1, roundi(fit.x)), maxi(1, roundi(fit.y)), Image.INTERPOLATE_LANCZOS)
    target.texture = ImageTexture.create_from_image(image)


# Validate dimensions before decoding. The first chunk identifies the WebP bitstream format.
static func _webp_size(bytes: PackedByteArray) -> Vector2i:
    if bytes.size() < 30 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" \
            or bytes.decode_u32(4) + 8 != bytes.size() or bytes.slice(8, 12).get_string_from_ascii() != "WEBP":
        return Vector2i.ZERO
    match bytes.slice(12, 16).get_string_from_ascii():
        "VP8X":
            # An extended header reports the canvas size. Animated thumbnails aren't needed.
            if bytes.decode_u32(16) == 10 and not (bytes[20] & 2):
                return Vector2i((bytes.decode_u32(24) & 0xffffff) + 1,
                    (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16)) + 1)
        "VP8L":
            if bytes[20] == 0x2f:
                var dimensions := bytes.decode_u32(21)
                return Vector2i((dimensions & 0x3fff) + 1, ((dimensions >> 14) & 0x3fff) + 1)
        "VP8 ":
            if bytes[23] == 0x9d and bytes[24] == 1 and bytes[25] == 0x2a:
                return Vector2i(bytes.decode_u16(26) & 0x3fff, bytes.decode_u16(28) & 0x3fff)
    return Vector2i.ZERO
