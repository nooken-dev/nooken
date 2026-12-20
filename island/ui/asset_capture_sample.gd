extends RefCounted
## Prepare fixed inputs for the existing import report and photo crop controls.

const PHOTO := "res://art/samples/Pier.bin"
const SKIPPED := [
    {"name":"Boardwalk.mov", "error":"The file is too large."},
    {"name":"Kitt.png", "error":"The file couldn’t be opened."},
]


static func skipped(game: Node) -> void:
    game.service.skipped_files.assign(SKIPPED.duplicate(true))


static func crop(game: Node) -> bool:
    var image := Image.new()
    if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(PHOTO)) != OK:
        return false
    var editor = game.modules.web_photo
    if not editor.from_local(image): return false
    editor.filename.text = "South pier"
    return true
