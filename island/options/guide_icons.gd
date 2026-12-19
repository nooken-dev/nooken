extends RefCounted
## The guide uses the same button art as the pocket phone. These additional
## three illustrations identify topics that have no phone tile of their own.
const U = preload("res://ui/paint.gd")
const EXTRA := {
    "travel": {
        "colors": [
            &"guide.icons.travel_tile_top", &"guide.icons.travel_tile_bottom",
            &"guide.icons.travel_tile_edge", &"guide.icons.travel_tile_glint",
            &"guide.icons.travel_map_shadow", &"guide.icons.travel_map_paper",
            &"guide.icons.travel_map_water", &"guide.icons.travel_map_land",
            &"guide.icons.travel_map_fold", &"guide.icons.travel_route",
            &"guide.icons.travel_pin_edge", &"guide.icons.travel_pin",
            &"guide.icons.travel_pin_center",
        ],
        "drawing": """
        <path fill="%s" d="M18 43L48 32L79 41L109 32V96L80 107L49 97L20 108Z"/>
        <path fill="%s" d="M17 36L47 25L79 35L110 25V90L80 101L48 91L18 102Z"/>
        <path fill="%s" d="M23 41L48 31L79 41L104 32V85L79 95L48 85L23 95Z"/>
        <path fill="%s" d="M23 52Q34 49 35 59Q41 64 49 56L68 69Q73 82 60 89L48 85L23 95ZM78 40L104 32V66Q77 72 78 40"/>
        <path fill="%s" d="M48 25L79 35L80 101L48 91Z"/>
        <path d="M32 81Q56 66 62 76Q73 81 84 64" fill="none" stroke="%s" stroke-width="6" stroke-linecap="round" stroke-dasharray="4 10"/>
        <path d="M80 69Q57 48 57 34A23 23 0 1 1 103 34Q102 48 80 69Z" fill="%s"/>
        <path d="M80 62Q61 46 61 32A19 19 0 1 1 99 32Q98 45 80 62Z" fill="%s"/>
        <circle cx="80" cy="32" r="9" fill="%s"/>
    """,
    },
    "transfers": {
        "colors": [
            &"guide.icons.transfers_tile_top", &"guide.icons.transfers_tile_bottom",
            &"guide.icons.transfers_tile_edge", &"guide.icons.transfers_tile_glint",
            &"guide.icons.transfers_folder_shadow", &"guide.icons.transfers_folder_tab",
            &"guide.icons.transfers_folder_back", &"guide.icons.transfers_folder_insert",
            &"guide.icons.transfers_folder_front", &"guide.icons.transfers_folder_highlight",
            &"guide.icons.transfers_document_shadow", &"guide.icons.transfers_document_paper",
            &"guide.icons.transfers_document_fold", &"guide.icons.transfers_document_lines",
            &"guide.icons.transfers_send_arrow", &"guide.icons.transfers_receive_arrow",
        ],
        "drawing": """
        <g transform="rotate(-7 56 73)">
            <rect x="18" y="39" width="65" height="67" rx="12" fill="%s"/>
            <rect x="18" y="31" width="37" height="27" rx="9" fill="%s"/>
            <rect x="18" y="39" width="70" height="60" rx="10" fill="%s"/>
            <rect x="26" y="43" width="53" height="26" rx="7" fill="%s"/>
            <rect x="17" y="54" width="71" height="47" rx="11" fill="%s"/>
            <path d="M25 56H64" stroke="%s" stroke-width="5" stroke-linecap="round"/>
        </g>
        <rect x="57" y="18" width="51" height="62" rx="9" fill="%s"/>
        <path d="M62 65V24Q62 16 70 16H93L108 31V65Q108 73 100 73H70Q62 73 62 65Z" fill="%s"/>
        <path d="M93 16V26Q93 31 100 31H108" fill="%s"/>
        <path d="M73 40H96M73 50H88" stroke="%s" stroke-width="5" stroke-linecap="round"/>
        <g fill="none" stroke-width="9" stroke-linecap="round" stroke-linejoin="round">
            <path d="M48 73H99L88 61M99 73L88 85" stroke="%s"/>
            <path d="M91 95H40L51 83M40 95L51 107" stroke="%s"/>
        </g>
    """,
    },
    "board": {
        "colors": [
            &"guide.icons.board_tile_top", &"guide.icons.board_tile_bottom",
            &"guide.icons.board_tile_edge", &"guide.icons.board_tile_glint",
            &"guide.icons.board_frame_shadow", &"guide.icons.board_frame",
            &"guide.icons.board_outer_cork", &"guide.icons.board_inner_cork",
            &"guide.icons.board_picture_shadow", &"guide.icons.board_picture_frame",
            &"guide.icons.board_picture_sky", &"guide.icons.board_picture_hills",
            &"guide.icons.board_note_shadow", &"guide.icons.board_note_paper",
            &"guide.icons.board_note_lines", &"guide.icons.board_pin_thread",
            &"guide.icons.board_left_pin", &"guide.icons.board_left_pin_highlight",
            &"guide.icons.board_right_pin", &"guide.icons.board_right_pin_highlight",
        ],
        "drawing": """
        <g transform="rotate(-7 64 65)">
            <rect x="14" y="24" width="100" height="84" rx="13" fill="%s"/>
            <rect x="14" y="19" width="100" height="84" rx="13" fill="%s"/>
            <rect x="21" y="26" width="86" height="70" rx="8" fill="%s"/>
            <rect x="23" y="30" width="82" height="64" rx="7" fill="%s"/>
            <g transform="rotate(-6 47 55)">
                <rect x="27" y="39" width="39" height="45" rx="4" fill="%s"/>
                <rect x="27" y="35" width="39" height="45" rx="4" fill="%s"/>
                <rect x="32" y="41" width="29" height="27" rx="2" fill="%s"/>
                <path d="M32 68L42 55L51 61L57 52L61 68Z" fill="%s"/>
            </g>
            <g transform="rotate(15 84 68)">
                <rect x="65" y="54" width="35" height="38" rx="4" fill="%s"/>
                <rect x="65" y="50" width="35" height="38" rx="4" fill="%s"/>
                <path d="M72 66H93M72 75H88" stroke="%s" stroke-width="4" stroke-linecap="round"/>
            </g>
            <path d="M45 37L87 52" stroke="%s" stroke-width="4"/>
            <circle cx="45" cy="37" r="8" fill="%s"/><circle cx="43" cy="35" r="3" fill="%s"/>
            <circle cx="87" cy="52" r="8" fill="%s"/><circle cx="85" cy="50" r="3" fill="%s"/>
        </g>
    """,
    },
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
    if EXTRA.has(key):
        var recipe: Dictionary = EXTRA[key]
        var colors := []
        for paint: StringName in recipe.colors:
            colors.append(U.svg_color(paint))
        var previous: Array = cache.get(key,[])
        if not previous.is_empty() and previous[0] == colors: return previous[1]
        var drawing: String = recipe.drawing % colors.slice(4)
        var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
            <defs><linearGradient id="tile" x1=".35" y1="0" x2=".62" y2="1">
              <stop stop-color="%s"/><stop offset="1" stop-color="%s"/>
            </linearGradient></defs>
            <rect x="4" y="8" width="120" height="118" rx="33" fill="%s"/>
            <rect x="4" y="3" width="120" height="117" rx="33" fill="url(#tile)"/>
            <path d="M15 24Q21 11 40 10H88" fill="none" stroke="%s" stroke-width="5" stroke-linecap="round"/>
            %s</svg>""" % [colors[0],colors[1],colors[2],colors[3],drawing]
        var image := Image.new()
        if image.load_svg_from_string(svg) != OK: return ui.badge(key)
        image.generate_mipmaps()
        var texture := ImageTexture.create_from_image(image)
        cache[key] = [colors,texture]
        return texture

    # A stock badge's own resource is updated in place by Paint.
    if key != "keypad": return ui.badge(key)
    if cache.has(key): return cache[key]
    var tile: Texture2D = preload("res://keypad/desk_keys.svg")
    var image := tile.get_image()
    if not image: return tile
    if not image.has_mipmaps(): image.generate_mipmaps()
    cache[key] = ImageTexture.create_from_image(image)
    return cache[key]
