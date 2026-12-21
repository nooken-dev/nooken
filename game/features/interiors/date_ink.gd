extends ArrayMesh
## The calendar uses the game's typeface. The shared atlas is rasterised once
## and each date is a single small set of textured quads with no Viewport.

const FONT = preload("res://assets/art/fonts/Nunito.ttf")
const SYMBOLS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const SIZE = Vector2i(132, 0)
const SIDE = 1024
const COLUMNS = 6
const CELL = 170
const PAD = 5

var _letters := {}
var _paper := StandardMaterial3D.new()
var _surface := SurfaceTool.new()


func _init():
    var ts := TextServerManager.get_primary_interface()
    var font := FontVariation.new()
    font.base_font = FONT
    font.variation_opentype = {ts.name_to_tag("wght"): 866}
    var face: RID = font.get_rids()[0]
    ts.font_render_range(face, SIZE, 48, 90)
    var cache := {}
    var atlas := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_LA8)
    atlas.fill(Color(1.,1.,1.,0.))
    for i in SYMBOLS.length():
        var glyph := ts.font_get_glyph_index(face, SIZE.x, SYMBOLS.unicode_at(i), 0)
        var page := ts.font_get_glyph_texture_idx(face, SIZE, glyph)
        if not cache.has(page):
            var bitmap := ts.font_get_texture_image(face, SIZE, page)
            if bitmap.get_format() != Image.FORMAT_LA8:
                bitmap = bitmap.duplicate()
                bitmap.convert(Image.FORMAT_LA8)
            cache[page] = bitmap
        var rect := Rect2i(ts.font_get_glyph_uv_rect(face, SIZE, glyph))
        var slot := Vector2i(i % COLUMNS, floori(i / float(COLUMNS))) * CELL + Vector2i(PAD,PAD)
        atlas.blit_rect(cache[page], rect, slot)
        _letters[SYMBOLS[i]] = {
            "uv": Vector2(slot), "size": Vector2(rect.size),
            "offset": ts.font_get_glyph_offset(face, SIZE, glyph),
            "advance": ts.font_get_glyph_advance(face, SIZE.x, glyph).x
        }
    atlas.generate_mipmaps()
    _paper.vertex_color_use_as_albedo = true
    _paper.cull_mode = BaseMaterial3D.CULL_DISABLED
    _paper.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    _paper.albedo_texture = ImageTexture.create_from_image(atlas)
    _paper.roughness = .91


func begin_page() -> void:
    _surface.begin(Mesh.PRIMITIVE_TRIANGLES)


func line(text: String, y: float, width: float, height: float, dye: String) -> void:
    var row: Array = []
    var advance := .0
    var span := Rect2()
    for ch in text:
        if ch == " ":
            advance += 32.
            continue
        var letter: Dictionary = _letters[ch]
        var box := Rect2(Vector2(advance,0.) + letter.offset, letter.size)
        span = span.merge(box) if row else box
        row.append([box, letter.uv])
        advance += letter.advance
    var factor := minf(width / span.size.x, height / span.size.y)
    var color := Color(dye).srgb_to_linear()
    for letter in row:
        var box: Rect2 = letter[0]
        for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ONE, Vector2.DOWN, Vector2.ZERO]:
            var offset := box.size * corner
            var p := (box.position + offset - span.get_center()) * factor
            _surface.set_color(color)
            _surface.set_uv((letter[1] + offset) / float(SIDE))
            _surface.set_normal(Vector3.BACK)
            _surface.add_vertex(Vector3(p.x, y - p.y, .047))


func end_page() -> void:
    clear_surfaces()
    _surface.commit(self)
    surface_set_material(0, _paper)
