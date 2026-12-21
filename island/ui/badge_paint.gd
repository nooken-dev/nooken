extends RefCounted
## Keep the texture object shared by existing controls while its SVG paint changes.
const Palette := preload("res://ui/palette.gd")
const SVG_BADGE := &"paint_svg_badge"

class Badge extends RefCounted:
    var source: String
    var scale := 1.
    var texture: ImageTexture
    var rendered: String

static var _badges: Dictionary[String, Badge] = {}
static var _swatches: RegEx


static func texture(path: String) -> Texture2D:
    if _badges.has(path): return _badges[path].texture
    var source_path := path if FileAccess.file_exists(path) else path+".source"
    if FileAccess.file_exists(source_path):
        var image := from_svg(path,FileAccess.get_file_as_string(source_path))
        if image:
            image.set_meta(SVG_BADGE,true)
            return image
    return load(path) if ResourceLoader.exists(path) else null


static func from_svg(id: String, source: String, scale := 1.) -> ImageTexture:
    if not _swatches:
        # Native badges store their palette role beside the standalone SVG color.
        _swatches = RegEx.create_from_string("""#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{4}|[0-9a-fA-F]{3})(?:" data-(?:fill|stroke|stop)-role="([a-z_]+))?(?=["' ;])""")
    var badge: Badge = _badges.get(id)
    if not badge: badge = Badge.new()
    if not badge.texture or badge.source != source or badge.scale != scale:
        badge.rendered = ""
        badge.source = source
        badge.scale = scale
    _paint(badge)
    if badge.texture: _badges[id] = badge
    return badge.texture


static func refresh() -> void:
    for badge in _badges.values(): _paint(badge)


static func svg_color(value: Color) -> String:
    return "rgba(%d,%d,%d,%.5f)" % [value.r8, value.g8, value.b8, value.a]


static func _paint(badge: Badge) -> void:
    var svg := ""
    var offset := 0
    for match_ in _swatches.search_all(badge.source):
        var named_role := match_.get_string(2)
        var role := "native_icons." + named_role if named_role else "badges.color_" + match_.get_string(1).to_lower()
        svg += badge.source.substr(offset, match_.get_start() - offset)
        svg += svg_color(Palette.resolve(role))
        offset = match_.get_end()
    svg += badge.source.substr(offset)
    if badge.rendered == svg: return
    var image := Image.new()
    if image.load_svg_from_string(svg,badge.scale) != OK: return
    image.generate_mipmaps()
    if badge.texture and Vector2i(badge.texture.get_size()) == image.get_size(): badge.texture.update(image)
    elif badge.texture: badge.texture.set_image(image)
    else: badge.texture = ImageTexture.create_from_image(image)
    badge.rendered = svg
