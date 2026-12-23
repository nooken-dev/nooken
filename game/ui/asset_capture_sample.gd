extends RefCounted
## Prepare fixed inputs for the import, photo crop and storage sample screens.

const PHOTO := "res://assets/art/samples/Pier.bin"
const SKIPPED := [
    {"name":"Boardwalk.mov", "error":"The file is too large."},
    {"name":"Kitt.png", "error":"The file couldn’t be opened."},
]


static func named_table_shelf(objects: Dictionary) -> Dictionary:
    var shelf: Dictionary = objects.get("bookcase", {})
    if shelf.is_empty() or not String(shelf.name).is_empty():
        return {}
    if objects.get("gift_table", {}).get("holder") != shelf.id:
        return {}
    return shelf.merged({"name": "Garden planning shelf"}, true)


static func skipped(game: Node) -> void:
    game.service.skipped_files.assign(SKIPPED.duplicate(true))


static func crop(game: Node) -> bool:
    var image := Image.new()
    if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(PHOTO)) != OK:
        return false
    var editor = game.plugins.plugin("puffin.phone").web_photo
    if not editor.from_local(image): return false
    editor.filename.text = L10n.text("South pier")
    return true
