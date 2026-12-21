extends RefCounted
## The mail run. Pre-painted 192 × 120 frames fit the computer's glass
## exactly. Load ten textures per paint in use and share them between desks.

const PRINTS := ["harbour", "apricot", "ink", "wisteria", "tide", "sunflower"]
var _films: Dictionary[int, SpriteFrames] = {}


func picture(state: String, style: int = 0, frame: int = 0) -> Texture2D:
    if state != "busy" and state != "new" and state != "stopped":
        return null
    var key := posmod(style, PRINTS.size())
    if not _films.has(key):
        var film := load("res://features/activity/%s.res" % PRINTS[key]) as SpriteFrames
        if not film:
            return null
        _films[key] = film
    return _films[key].get_frame_texture(state, posmod(frame, 8) if state == "busy" else 0)


func clear() -> void:
    _films.clear()

