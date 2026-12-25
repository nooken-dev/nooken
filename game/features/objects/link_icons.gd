extends RefCounted
## One artwork lookup per site. The cache is independent of island edits and undo.
signal loaded(origin: String, texture: Texture2D)

const Links := preload("res://features/board/cards.gd")
const PARALLEL := 2
const SIDE := 64
const PNG_LIMIT := 18000

var directory := ""
var _request: Callable
var _textures: Dictionary[String, Texture2D] = {}
var _waiting: Array[String] = []
var _active := 0


static func origin(url: String) -> String:
    if not Links.bookmark_url_ok(url):
        return ""
    return url.get_slice("://", 0) + "://" + Links.host(url).to_lower()


func start(request: Callable) -> void:
    _request = request
    _pump()


func texture(site: String) -> Texture2D:
    if not site:
        return null
    if _textures.has(site):
        return _textures[site]
    var path := _path(site)
    var saved := _decode(FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else null
    _textures[site] = saved
    if not saved:
        _waiting.append(site)
        _pump()
    return saved


func bind_art(control: Control, site: String, property := &"texture") -> void:
    var favicon := texture(site)
    if favicon:
        control.set(property, favicon)
    elif site:
        var receive := func(resolved: String, art: Texture2D):
            if resolved == site:
                control.set(property, art)
        loaded.connect(receive)
        control.tree_exiting.connect(loaded.disconnect.bind(receive), CONNECT_ONE_SHOT)


func _pump() -> void:
    if not _request.is_valid():
        return
    while _active < PARALLEL and not _waiting.is_empty():
        var site: String = _waiting.pop_front()
        _active += 1
        _request.call("favicon", {"origin": site}, _finished.bind(site))


func _finished(result: Dictionary, site: String) -> void:
    _active -= 1
    var encoded: String = result.get("png", "")
    if encoded and encoded.length() <= 4 * ceili(PNG_LIMIT / 3.0):
        var bytes := Marshalls.base64_to_raw(encoded)
        var art := _decode(bytes)
        if art:
            _textures[site] = art
            if DirAccess.make_dir_recursive_absolute(directory) == OK:
                var path := _path(site)
                var output := FileAccess.open(path + ".part", FileAccess.WRITE)
                if output:
                    output.store_buffer(bytes)
                    var error := output.get_error()
                    output.close()
                    if error == OK:
                        DirAccess.rename_absolute(path + ".part", path)
            loaded.emit(site, art)
    _pump()


func _path(site: String) -> String:
    return directory.path_join(site.sha256_text() + ".png")


func _decode(bytes: PackedByteArray) -> Texture2D:
    if bytes.is_empty() or bytes.size() > PNG_LIMIT:
        return null
    var image := Image.new()
    if image.load_png_from_buffer(bytes) != OK or image.get_size() != Vector2i(SIDE, SIDE):
        return null
    image.generate_mipmaps()
    return ImageTexture.create_from_image(image)
