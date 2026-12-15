extends RefCounted
## Small, independent textile document. The saved object and each swatch in
## the library carry their own copy, never a reference to a mutable asset.
const Motifs = preload("res://patterns/motifs.gd")
const N = 24
const COUNT = N * N
const HISTORY = 96
const MAX_NAME = 40
const EXPORT_SIZE = 768

enum Tool { BRUSH, FILL, ERASE, SAMPLE }

var title := ""
var palette := PackedColorArray()
var pixels := PackedByteArray()
var color := 3
var tool := Tool.BRUSH
var mirror_x := false
var mirror_y := false
var past: Array[Dictionary] = []
var future: Array[Dictionary] = []
var _before := {}


static func _is_hex(value: Variant, length: int) -> bool:
    if not value is String or value.length() != length:
        return false
    for c in value.to_utf8_buffer():
        if not (c >= 48 and c <= 57 or c >= 97 and c <= 102):
            return false
    return true


static func valid(value: Variant) -> bool:
    if not value is Dictionary or value.size() != 3:
        return false
    var label = value.get("name")
    if not label is String or label.length() > MAX_NAME or label.strip_edges().is_empty():
        return false
    for i in label.length():
        if label.unicode_at(i) < 32 or label.unicode_at(i) == 127:
            return false
    return _is_hex(value.get("palette"), 96) and _is_hex(value.get("pixels"), COUNT)


static func clean_title(value: String) -> String:
    var text := ""
    for i in value.length():
        var code := value.unicode_at(i)
        if code >= 32 and code != 127:
            text += value[i]
    text = text.strip_edges().left(MAX_NAME).strip_edges()
    return text if text else "Untitled"


static func decode_palette(value: String) -> PackedColorArray:
    var colors := PackedColorArray()
    for i in 16:
        colors.append(Color(value.substr(i * 6, 6)))
    return colors


static func decode_pixels(value: String) -> PackedByteArray:
    var cells := PackedByteArray()
    cells.resize(COUNT)
    var packed := value.hex_decode()
    for i in packed.size():
        cells[i * 2] = packed[i] >> 4
        cells[i * 2 + 1] = packed[i] & 15
    return cells


static func encode(title_text: String, colors: PackedColorArray, cells: PackedByteArray) -> Dictionary:
    var threads := ""
    for dye in colors:
        threads += dye.to_html(false)
    var pairs := PackedByteArray()
    pairs.resize(COUNT / 2)
    for i in pairs.size():
        pairs[i] = (cells[i * 2] << 4) | cells[i * 2 + 1]
    return {"name": clean_title(title_text), "palette": threads, "pixels": pairs.hex_encode()}


static func image_for(colors: PackedColorArray, cells: PackedByteArray) -> Image:
    var result := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
    for y in N:
        for x in N:
            result.set_pixel(x, y, colors[cells[y * N + x]])
    return result


static func picture(value: Dictionary) -> Image:
    return image_for(decode_palette(value.palette), decode_pixels(value.pixels))


func _init(value: Dictionary = Motifs.DESIGNS[0]) -> void:
    restore(value)


func restore(value: Dictionary) -> void:
    title = value.name
    palette = decode_palette(value.palette)
    pixels = decode_pixels(value.pixels)


func data() -> Dictionary:
    return encode(title, palette, pixels)


func image() -> Image:
    return image_for(palette, pixels)


func begin() -> void:
    if not _before:
        _before = data()


func finish() -> bool:
    if not _before:
        return false
    var changed := data() != _before
    if changed:
        past.append(_before)
        if past.size() > HISTORY:
            past.pop_front()
        future.clear()
    _before = {}
    return changed


func undo(forward: bool = false) -> bool:
    finish()
    var source := future if forward else past
    var destination := past if forward else future
    if not source:
        return false
    destination.append(data())
    restore(source.pop_back())
    return true


func replace(value: Dictionary) -> bool:
    finish()
    begin()
    restore(value)
    return finish()


func rotate() -> void:
    begin()
    var old := pixels.duplicate()
    for y in N:
        for x in N:
            pixels[y * N + x] = old[(N - 1 - x) * N + y]
    finish()


func sample(cell: Vector2i) -> void:
    color = pixels[cell.y * N + cell.x]
    tool = Tool.BRUSH


func stamps(cell: Vector2i) -> Array[Vector2i]:
    var copies: Array[Vector2i] = [cell]
    if mirror_x:
        copies.append(Vector2i(N - 1 - cell.x, cell.y))
    if mirror_y:
        copies.append(Vector2i(cell.x, N - 1 - cell.y))
        if mirror_x:
            copies.append(Vector2i(N - 1 - cell.x, N - 1 - cell.y))
    return copies


func line(start: Vector2i, end: Vector2i) -> bool:
    var n := maxi(absi(end.x - start.x), absi(end.y - start.y))
    var index := 0 if tool == Tool.ERASE else color
    var changed := false
    for i in n + 1:
        var point := Vector2i(Vector2(start).lerp(end, float(i) / maxi(1, n)).round())
        for cell in stamps(point):
            var slot := cell.y * N + cell.x
            if pixels[slot] != index:
                changed = true
                pixels[slot] = index
    return changed


func flood(seed_cell: Vector2i) -> bool:
    var source := pixels[seed_cell.y * N + seed_cell.x]
    if source == color:
        return false
    # Limit mirrored fills to the same thread. An asymmetric design should
    # never leak into a different region just because symmetry is on.
    var stack := stamps(seed_cell)
    while stack:
        var p: Vector2i = stack.pop_back()
        var slot := p.y * N + p.x
        if pixels[slot] != source:
            continue
        pixels[slot] = color
        for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
            var q := p + step
            if q.x >= 0 and q.y >= 0 and q.x < N and q.y < N and pixels[q.y * N + q.x] == source:
                stack.append(q)
    return true
