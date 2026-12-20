extends ImageTexture
## The Web renderer has no Texture2DRD or host-window patch transport.

var sequence := 0
var patch_count := 0


static func supported() -> bool:
    return false


func upload(_packet: Array) -> bool:
    return false


func update_full(_packet: Array) -> bool:
    return false


func queue_upload(_packet: Array) -> void:
    pass


func take_upload() -> Dictionary:
    return {}


func confirm_upload(_packet: Array) -> void:
    pass
