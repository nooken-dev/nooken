extends RefCounted
## Prepare fixed inputs for the import and storage sample screens.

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
