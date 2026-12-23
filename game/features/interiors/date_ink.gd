extends ArrayMesh
## The calendar uses the game's typeface. The shared atlas is rasterised once
## and each date is a single small set of textured quads with no Viewport.

const FONT = preload("res://assets/art/fonts/Nunito.ttf")
const DIGITS = "0123456789"
const SIZE = Vector2i(132, 0)
const SIDE = 1024
const COLUMNS = 6
const CELL = 170
const PAD = 5

var _letters := {}
var _atlas_size := Vector2.ONE
var _paper := StandardMaterial3D.new()
var _surface := SurfaceTool.new()


func _init(labels: Array = []):
    var ts := TextServerManager.get_primary_interface()
    var weight := 866
    var font := FontVariation.new()
    font.base_font = FONT
    font.variation_opentype = {ts.name_to_tag("wght"): weight}
    var latin: RID = font.get_rids()[0]
    var cjk: RID = L10n.cjk_font(weight).get_rids()[0]
    var symbols: String = DIGITS
    for label: String in labels:
        for character in label:
            if character != " " and not symbols.contains(character):
                symbols += character
    var glyphs := PackedInt32Array()
    var faces: Array[RID] = []
    for i in symbols.length():
        var codepoint := symbols.unicode_at(i)
        var face := latin
        var glyph := ts.font_get_glyph_index(latin, SIZE.x, codepoint, 0)
        if glyph == 0:
            face = cjk
            glyph = ts.font_get_glyph_index(cjk, SIZE.x, codepoint, 0)
        glyphs.append(glyph)
        faces.append(face)
        if glyph != 0:
            ts.font_render_glyph(face, SIZE, glyph)
    var cache := {}
    var rows := ceili(float(symbols.length()) / COLUMNS)
    var atlas := Image.create_empty(SIDE, maxi(SIDE, CELL * rows), false, Image.FORMAT_LA8)
    _atlas_size = Vector2(atlas.get_size())
    atlas.fill(Color(1.,1.,1.,0.))
    for i in symbols.length():
        var face := faces[i]
        var glyph := glyphs[i]
        if glyph == 0:
            continue
        var page := ts.font_get_glyph_texture_idx(face, SIZE, glyph)
        var cache_key := Vector2i(int(face == cjk), page)
        if not cache.has(cache_key):
            var bitmap := ts.font_get_texture_image(face, SIZE, page)
            if bitmap.get_format() != Image.FORMAT_LA8:
                bitmap = bitmap.duplicate()
                bitmap.convert(Image.FORMAT_LA8)
            cache[cache_key] = bitmap
        var rect := Rect2i(ts.font_get_glyph_uv_rect(face, SIZE, glyph))
        var slot := Vector2i(i % COLUMNS, floori(i / float(COLUMNS))) * CELL + Vector2i(PAD,PAD)
        atlas.blit_rect(cache[cache_key], rect, slot)
        _letters[symbols[i]] = {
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
        var letter: Dictionary = _letters.get(ch, {})
        if letter.is_empty():
            continue
        var box := Rect2(Vector2(advance,0.) + letter.offset, letter.size)
        span = span.merge(box) if row else box
        row.append([box, letter.uv])
        advance += letter.advance
    if row.is_empty():
        return
    var factor := minf(width / span.size.x, height / span.size.y)
    var color := Color(dye).srgb_to_linear()
    for letter in row:
        var box: Rect2 = letter[0]
        for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ONE, Vector2.DOWN, Vector2.ZERO]:
            var offset := box.size * corner
            var p := (box.position + offset - span.get_center()) * factor
            _surface.set_color(color)
            _surface.set_uv((letter[1] + offset) / _atlas_size)
            _surface.set_normal(Vector3.BACK)
            _surface.add_vertex(Vector3(p.x, y - p.y, .047))


func end_page() -> void:
    clear_surfaces()
    _surface.commit(self)
    surface_set_material(0, _paper)
