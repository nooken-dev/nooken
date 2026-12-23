extends RefCounted
## Short-lived upload handles point at immutable, content-addressed island PNGs.
## A caller never supplies a local path. Large payloads cross the ordinary
## bounded inbox in sequential chunks, then the native jobs queue decodes once.
const MAX_DATA := 5592408
const MAX_SVG := 524288
const INVALID := {"error":"Send one SVG or a base64 PNG, JPEG or WebP image."}
var assets := {}
var _uploads := {}
var _results := {}

static func path(root: String, digest: String) -> String:
    if digest.length() != 64 or not digest.is_valid_hex_number(false): return ""
    return root.path_join("MeetingArt").path_join(digest + ".png")

func _ticket() -> String:
    return Crypto.new().generate_random_bytes(12).hex_encode()

func upload(game, args: Dictionary) -> Dictionary:
    if args.has("request"):
        if args.size()!=1 or not args.request is String: return INVALID
        return _results.get(args.request, {"error":"Unknown upload."})
    var payload := args
    if args.has("chunk"):
        var part := _chunk(args)
        if not part.has("payload"): return part
        payload = part.payload
    if payload.size()!=1: return INVALID
    if payload.has("svg"):
        if not payload.svg is String or payload.svg.to_utf8_buffer().size()>MAX_SVG: return INVALID
    elif not payload.get("data") is String or payload.data.length()>MAX_DATA:
        return INVALID
    if assets.size() >= 128: return {"error":L10n.text("Artwork upload limit reached for this session.")}
    var ticket := _ticket()
    while _results.size() >= 128: _results.erase(_results.keys().front())
    var pending := {"request":ticket,"pending":true}
    _results[ticket] = pending
    game.service.request("meeting_art",payload,_ready.bind(ticket))
    return pending

func _chunk(args: Dictionary) -> Dictionary:
    for key in args:
        if key not in ["upload","chunk","last","svg_text"]: return INVALID
    if not args.get("last") is bool or not args.get("svg_text") is bool or not args.chunk is String \
            or not args.chunk or args.chunk.length()>114688: return INVALID
    var now := Time.get_ticks_msec()
    for key in _uploads.keys():
        if now - _uploads[key].time > 15000: _uploads.erase(key)
    var id = args.get("upload")
    if not args.has("upload"):
        if _uploads.size() >= 3: return {"error":L10n.text("Finish another artwork upload first.")}
        id = _ticket()
        _uploads[id] = {"parts":PackedStringArray(),"bytes":0,"time":now,"svg_text":args.svg_text}
    if not id is String or not _uploads.has(id): return INVALID
    var state: Dictionary = _uploads[id]
    state.time = now
    state.bytes += args.chunk.length()
    if state.bytes > MAX_DATA or state.parts.size() >= 64 or args.svg_text != state.svg_text:
        _uploads.erase(id)
        return INVALID
    state.parts.append(args.chunk)
    if not args.last: return {"upload":id}
    _uploads.erase(id)
    var full := "".join(state.parts)
    return {"payload":{"svg":Marshalls.base64_to_utf8(full)} if state.svg_text else {"data":full}}

func _ready(response: Dictionary, ticket: String) -> void:
    if response.has("error"):
        _results[ticket] = {"error":response.error}
        return
    assets[ticket] = response.asset
    _results[ticket] = {"image":ticket,"width":response.width,"height":response.height}
