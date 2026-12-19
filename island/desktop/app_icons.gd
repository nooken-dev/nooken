extends RefCounted
## User artwork stays in the data directory across player updates.
const EXTENSIONS := ["png", "webp", "svg"]
const MAX_FILE_BYTES := 4 * 1024 * 1024
const TEXTURE_SIDE := 256

static var _files := {}
static var _digests := {}
static var _textures: Dictionary[String, Texture2D] = {}


static func folder() -> String:
    return OS.get_data_dir().path_join("puffin-bay/icons")


static func refresh() -> bool:
    var base := folder()
    var directory := DirAccess.open(base)
    var files := {}
    var digests := {}
    if directory:
        for filename in directory.get_files():
            if filename.get_extension().to_lower() not in EXTENSIONS: continue
            var path := base.path_join(filename)
            var size := FileAccess.get_size(path)
            if size <= 0 or size > MAX_FILE_BYTES: continue
            var digest := FileAccess.get_sha256(path)
            if digest.is_empty(): continue
            digests[filename] = digest
            var stem := filename.get_basename().to_lower()
            files.get_or_add(stem, []).append(filename)
    if digests == _digests: return false
    for filename in _textures.keys():
        if digests.get(filename) != _digests.get(filename): _textures.erase(filename)
    _files = files
    _digests = digests
    return true


static func texture(names: Array[String]) -> Texture2D:
    for name in names:
        var stem := name.validate_filename().to_lower()
        for filename: String in _files.get(stem, []):
            if not _textures.has(filename): _textures[filename] = _load(filename)
            var icon := _textures[filename]
            if icon: return icon
    return null


static func _load(filename: String) -> Texture2D:
    var file := FileAccess.open(folder().path_join(filename), FileAccess.READ)
    if not file or file.get_length() > MAX_FILE_BYTES: return null
    var data := file.get_buffer(file.get_length())
    var image := Image.new()
    var result: Error
    match filename.get_extension().to_lower():
        "png": result = image.load_png_from_buffer(data)
        "webp": result = image.load_webp_from_buffer(data)
        "svg": result = image.load_svg_from_buffer(data)
    return centered(image) if result == OK else null


static func centered(image: Image) -> Texture2D:
    var content := image.get_used_rect()
    if not content.has_area(): return null
    if image.detect_alpha() == Image.ALPHA_BLEND:
        # The mask rounds away near-transparent specks without altering the artwork.
        var mask := image.duplicate() as Image
        mask.convert(Image.FORMAT_RGBA4444)
        var visible := mask.get_used_rect()
        if visible.has_area(): content = visible
    if content.size != image.get_size(): image = image.get_region(content)
    var longest := maxi(content.size.x, content.size.y)
    if longest > TEXTURE_SIDE:
        var extent := Vector2(content.size) * (float(TEXTURE_SIDE) / longest)
        image.resize(maxi(1, roundi(extent.x)), maxi(1, roundi(extent.y)), Image.INTERPOLATE_LANCZOS)
    image.generate_mipmaps()
    return ImageTexture.create_from_image(image)
