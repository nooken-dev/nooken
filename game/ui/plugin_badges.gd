extends RefCounted
## Illustrated badges for first-party plugins.

const ATLAS := preload("res://assets/art/plugin_badges.webp")
const COLUMNS := 4
const NAMES := [
    "christmas", "hermes", "home_assistant", "meetings",
    "moon", "office", "phone", "watch",
    "snapmaker", "star_chime", "tailscale", "visor",
    "work_corners",
]

static var _textures: Dictionary[int, AtlasTexture] = {}


static func texture(id: String) -> Texture2D:
    var slot := NAMES.find(id.trim_prefix("puffin."))
    if slot < 0: return null
    if not _textures.has(slot):
        var size := ATLAS.get_size() / COLUMNS
        var cell := Vector2(slot % COLUMNS, floori(float(slot) / COLUMNS))
        var badge := AtlasTexture.new()
        badge.atlas = ATLAS
        badge.region = Rect2(cell * size, size)
        badge.filter_clip = true
        _textures[slot] = badge
    return _textures[slot]
