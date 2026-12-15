extends RefCounted
## The guide uses the same button art as the pocket phone. These additional
## three illustrations identify topics that have no phone tile of their own.
const U = preload("res://ui/paint.gd")
const EXTRA := {
    "travel": ["ffec80", "f69f4d", "cd6744", """
        <path fill="#91513c" opacity=".4" d="M18 43L48 32L79 41L109 32V96L80 107L49 97L20 108Z"/>
        <path fill="#fff8d8" d="M17 36L47 25L79 35L110 25V90L80 101L48 91L18 102Z"/>
        <path fill="#89d9dc" d="M23 41L48 31L79 41L104 32V85L79 95L48 85L23 95Z"/>
        <path fill="#6fbd63" d="M23 52Q34 49 35 59Q41 64 49 56L68 69Q73 82 60 89L48 85L23 95ZM78 40L104 32V66Q77 72 78 40"/>
        <path fill="#307672" opacity=".19" d="M48 25L79 35L80 101L48 91Z"/>
        <path d="M32 81Q56 66 62 76Q73 81 84 64" fill="none" stroke="#faffde" stroke-width="6" stroke-linecap="round" stroke-dasharray="4 10"/>
        <path d="M80 69Q57 48 57 34A23 23 0 1 1 103 34Q102 48 80 69Z" fill="#ba4840"/>
        <path d="M80 62Q61 46 61 32A19 19 0 1 1 99 32Q98 45 80 62Z" fill="#ff7560"/>
        <circle cx="80" cy="32" r="9" fill="#fff9de"/>
    """],
    "transfers": ["a7ebd4", "58c5c0", "398c92", """
        <g transform="rotate(-7 56 73)">
            <rect x="18" y="39" width="65" height="67" rx="12" fill="#ba763b"/>
            <rect x="18" y="31" width="37" height="27" rx="9" fill="#f19b48"/>
            <rect x="18" y="39" width="70" height="60" rx="10" fill="#ffcd5d"/>
            <rect x="26" y="43" width="53" height="26" rx="7" fill="#fffae1"/>
            <rect x="17" y="54" width="71" height="47" rx="11" fill="#ffbd51"/>
            <path d="M25 56H64" stroke="#ffe3a1" stroke-width="5" stroke-linecap="round"/>
        </g>
        <rect x="57" y="18" width="51" height="62" rx="9" fill="#1f6776" opacity=".46"/>
        <path d="M62 65V24Q62 16 70 16H93L108 31V65Q108 73 100 73H70Q62 73 62 65Z" fill="#fffceb"/>
        <path d="M93 16V26Q93 31 100 31H108" fill="#f3d9a1"/>
        <path d="M73 40H96M73 50H88" stroke="#468e9c" stroke-width="5" stroke-linecap="round"/>
        <g fill="none" stroke-width="9" stroke-linecap="round" stroke-linejoin="round">
            <path d="M48 73H99L88 61M99 73L88 85" stroke="#27576f"/>
            <path d="M91 95H40L51 83M40 95L51 107" stroke="#fffdec"/>
        </g>
    """],
    "board": ["ffd49a", "ff9b76", "c05947", """
        <g transform="rotate(-7 64 65)">
            <rect x="14" y="24" width="100" height="84" rx="13" fill="#934f36"/>
            <rect x="14" y="19" width="100" height="84" rx="13" fill="#ffe2a8"/>
            <rect x="21" y="26" width="86" height="70" rx="8" fill="#c78446"/>
            <rect x="23" y="30" width="82" height="64" rx="7" fill="#d89e5e"/>
            <g transform="rotate(-6 47 55)">
                <rect x="27" y="39" width="39" height="45" rx="4" fill="#9e5e32"/>
                <rect x="27" y="35" width="39" height="45" rx="4" fill="#fffde6"/>
                <rect x="32" y="41" width="29" height="27" rx="2" fill="#78dbd7"/>
                <path d="M32 68L42 55L51 61L57 52L61 68Z" fill="#4c957d"/>
            </g>
            <g transform="rotate(15 84 68)">
                <rect x="65" y="54" width="35" height="38" rx="4" fill="#ad642f"/>
                <rect x="65" y="50" width="35" height="38" rx="4" fill="#ffe379"/>
                <path d="M72 66H93M72 75H88" stroke="#c5863f" stroke-width="4" stroke-linecap="round"/>
            </g>
            <path d="M45 37L87 52" stroke="#cc4e40" stroke-width="4"/>
            <circle cx="45" cy="37" r="8" fill="#ee5a45"/><circle cx="43" cy="35" r="3" fill="#ffba97"/>
            <circle cx="87" cy="52" r="8" fill="#28757c"/><circle cx="85" cy="50" r="3" fill="#89e1cf"/>
        </g>
    """],
}
static var cache := {}
static var previews := {}
static var prepared := false


static func preview(chapters: Array, kind: String) -> Texture2D:
    var prop := U.Art.icon(kind)
    if not prepared:
        prepared = true
        if prop is AtlasTexture and prop.atlas:
            # The imported catalog can lack mip levels. Read it just once,
            # cache only the illustrated props, and leave the shared atlas alone.
            var source: Image = prop.atlas.get_image()
            if source and not source.is_empty() and not source.has_mipmaps():
                if source.is_compressed():
                    source.decompress()
                for topic in chapters:
                    var tile := U.Art.icon(topic.icon) as AtlasTexture
                    if tile and tile.atlas == prop.atlas:
                        var cropped := source.get_region(Rect2i(tile.region))
                        cropped.generate_mipmaps()
                        previews[topic.icon] = ImageTexture.create_from_image(cropped)
    return previews.get(kind, prop)


static func badge(ui, key: String) -> Texture2D:
    if cache.has(key):
        return cache[key]
    var image: Image
    if EXTRA.has(key):
        var a: Array = EXTRA[key]
        var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
            <defs><linearGradient id="tile" x1=".35" y1="0" x2=".62" y2="1">
              <stop stop-color="#%s"/><stop offset="1" stop-color="#%s"/>
            </linearGradient></defs>
            <rect x="4" y="8" width="120" height="118" rx="33" fill="#%s"/>
            <rect x="4" y="3" width="120" height="117" rx="33" fill="url(#tile)"/>
            <path d="M15 24Q21 11 40 10H88" fill="none" stroke="#fff" stroke-opacity=".36" stroke-width="5" stroke-linecap="round"/>
            %s</svg>""" % a
        image = Image.new()
        image.load_svg_from_string(svg)
    else:
        var tile: Texture2D = preload("res://keypad/desk_keys.svg") if key == "keypad" else ui.badge(key)
        image = tile.get_image()
        if not image:
            return tile
    if not image.has_mipmaps():
        image.generate_mipmaps()
    cache[key] = ImageTexture.create_from_image(image)
    return cache[key]
