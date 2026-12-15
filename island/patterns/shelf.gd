extends RefCounted
## Library saves are immutable. Recent sketches rotate separately, so clearing
## a draft or removing a saved copy cannot alter furniture in the world.
const Design := preload("res://patterns/design.gd")
const Kit := preload("res://patterns/kit.gd")
const CAPACITY = 64
const WORKING = 12
var library := []
var drafts := []
var _db
var pending := false
var unreadable := false


func _init(database) -> void:
    _db = database
    var state: Dictionary = _db.prefs("patterns")
    if state.is_empty() and _db.warning.contains("read patterns"):
        unreadable = true
        return
    if not state.get("library", []) is Array or not state.get("drafts", []) is Array:
        unreadable = true
        return
    for value in state.get("library", []):
        if Design.valid(value) and value not in library:
            library.append(value)
    for record in state.get("drafts", []):
        if not record is Dictionary or not record.get("source") is String:
            continue
        if record.get("kind") not in Kit.IDS or not Design.valid(record.get("value")):
            continue
        if not record.get("style") is float and not record.get("style") is int:
            continue
        record.style = posmod(int(record.style), 6)
        drafts.append(record)


func resume(source: String) -> Dictionary:
    for record in drafts:
        if record.source == source:
            return record
    return {}


func remember(source: String, kind: String, style: int, value: Dictionary) -> void:
    var old := resume(source)
    var record := {"source": source, "kind": kind, "style": style, "value": value}
    if old == record:
        return
    if old:
        drafts.erase(old)
    drafts.push_front(record)
    if drafts.size() > WORKING:
        drafts.pop_back()
    pending = true


func archive(value: Dictionary) -> bool:
    if value not in library:
        if library.size() >= CAPACITY:
            return false
        library.push_front(value)
        pending = true
    return flush()


func remove(value: Dictionary) -> bool:
    var i := library.find(value)
    if i < 0:
        return false
    library.remove_at(i)
    pending = true
    if not flush():
        library.insert(i,value)
        return false
    return true


func flush() -> bool:
    if not pending:
        return true
    if unreadable or not _db.persist("patterns", {"library":library, "drafts":drafts}):
        return false
    pending = false
    return true
