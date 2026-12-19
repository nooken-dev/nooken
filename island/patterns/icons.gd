extends RefCounted
## Studio tools share the stroke weight of the main UI.
const U := preload("res://ui/paint.gd")
const STROKES = {
    "brush":"M3 17L15 5Q17 3 19 5Q21 7 19 9L7 21H3ZM13 7L17 11M5 15L9 19",
    "fill":"M3 13L12 4L20 12H17L10 20H8L3 15ZM5 12H18M5 3L12 10M20 15Q16 20 20 21Q24 20 20 15",
    "erase":"M3 13L13 3Q14 2 15 3L21 9Q22 10 21 11L12 20H8L3 15ZM7 9L16 18M12 20H21",
    "sample":"M4 17L14 7M17 10L7 20H3L4 17M12 6L18 12M14 7L18 3Q20 1 22 5L17 10",
    "mirror_x":"M3 18L8 6V18ZM21 18L16 6V18ZM12 3V6M12 10V14M12 18V21",
    "mirror_y":"M6 3L18 8H6ZM6 21L18 16H6ZM3 12H6M10 12H14M18 12H21",
    "rug":"M3 5H21V19H3ZM7 2V5M12 2V5M17 2V5M7 19V22M12 19V22M17 19V22M8 12L12 9L16 12L12 15Z",
    "flag":"M5 21V3M5 5C11 -1 14 9 21 4V14C15 19 13 9 5 15",
    "sign":"M3 5H21V16H3ZM12 2V5M7 16L5 21M17 16L19 21M8 11L11 8L15 12L17 10",
    "library":"M4 3H9V21H4ZM4 8H9M4 17H9M13 4L18 3L22 20L17 21ZM14 9L19 8M16 17L21 16",
    "threads":"M3 4H21M3 20H21M6 4V20M18 4V20M7 9L16 6M7 13L17 10M7 17L17 14",
    "blank":"M3 5Q3 3 5 3H19Q21 3 21 5V19Q21 21 19 21H5Q3 21 3 19ZM7 12H17M12 7V17",
    "turn":"M2 8Q12 2 22 8Q22 14 8 14M12 10L8 14L12 18",
}
static var cache := {}


static func line(id: String, paint: Variant) -> Texture2D:
    var color := U.foreground(paint)
    var key := id + color.to_html()
    if cache.has(key):
        return cache[key]
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="80" height="80" viewBox="0 0 24 24"><path fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="%s"/></svg>'
    var image := Image.new()
    image.load_svg_from_string(svg % [U.Badges.svg_color(color), STROKES[id]])
    image.generate_mipmaps()
    cache[key] = ImageTexture.create_from_image(image)
    return cache[key]


static func apply(target: Control, id: String, paint: Variant) -> void:
    var property := ^"texture" if target is TextureRect else ^"icon"
    U.bind_appearance(target, property, line.bind(id, paint))


static func bobbin() -> Texture2D:
    var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="236" height="236" viewBox="0 0 88 88">
        <ellipse cx="42" cy="75" rx="35" ry="6" fill="#dddbc6"/>
        <path d="M40 67Q48 82 73 65Q83 56 84 66" stroke="#e7674f" stroke-width="4" fill="none" stroke-linecap="round"/>
        <g transform="rotate(-18 40 42)">
        <rect x="13" y="58" width="55" height="14" rx="6" fill="#b6613c"/>
        <rect x="13" y="56" width="55" height="12" rx="6" fill="#ffc46d"/>
        <rect x="20" y="20" width="41" height="41" rx="3" fill="#d64246"/>
        <rect x="22" y="20" width="34" height="41" rx="4" fill="#fe7756"/>
        <path d="M23 40L57 29M23 47L57 36M23 54L57 43M23 36L56 54" stroke="#ffbc87" stroke-width="3" fill="none" stroke-linecap="round"/>
        <rect x="13" y="15" width="55" height="14" rx="6" fill="#ad6238"/>
        <rect x="13" y="11" width="55" height="13" rx="6" fill="#ffd277"/>
        <ellipse cx="41" cy="15" rx="9" ry="3" fill="#b76239"/>
        </g>
        <path d="M48 46L74 12" stroke="#1a7774" stroke-width="4" stroke-linecap="round"/>
        <circle cx="74" cy="12" r="7" fill="#189488"/><circle cx="72" cy="10" r="2.5" fill="#a3e9d8"/>
    </svg>"""
    return U.Badges.from_svg("pattern_bobbin", svg)
