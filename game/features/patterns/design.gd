extends RefCounted
## Read the original textile format used by rugs, flags and signs.
const Motifs = preload("res://features/patterns/motifs.gd")
const N = 24
const COUNT = N * N
const MAX_NAME = 40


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


static func image_for(colors: PackedColorArray, cells: PackedByteArray) -> Image:
    var result := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
    for y in N:
        for x in N:
            result.set_pixel(x, y, colors[cells[y * N + x]])
    return result


static func picture(value: Dictionary) -> Image:
    return image_for(decode_palette(value.palette), decode_pixels(value.pixels))
