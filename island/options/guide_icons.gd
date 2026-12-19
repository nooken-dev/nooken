extends RefCounted
## Keep the guide’s prop previews mipmapped without changing the catalog atlas.
const U = preload("res://ui/paint.gd")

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
