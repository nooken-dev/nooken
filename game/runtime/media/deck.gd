extends RefCounted
## A queue holds reservations, never copies. Nothing moves until the deck
## takes an item. Reorganizing a reserved prop cancels that reservation.

const Config = preload("res://config/game_config.gd")
const LIMIT := 256
const RECENT := 40
var db
var device := ""
var queue: Array[String] = []
var previous: Array[String] = []
var marks := {}
var replacing := false


func _init(database):
    db = database


func restore(id: String) -> void:
    device = id
    queue.clear()
    previous.clear()
    marks.clear()
    var saved: Dictionary = db.journal.get("decks", {}).get(id, {})
    for entry in saved.get("next", []):
        if entry is Dictionary and entry.has("id") and entry.has("at") and queue.size() < LIMIT:
            var key: String = entry.id
            if available(key) and stamp(key) == entry.at and not marks.has(key):
                queue.append(key)
                marks[key] = entry.at
    for key in saved.get("back", []):
        if key is String and available(key) and key not in previous and previous.size() < RECENT:
            previous.append(key)


func store() -> void:
    if not db.journal.has("decks"):
        db.journal.decks = {}
    var planned := []
    for id in queue:
        planned.append({"id":id, "at":marks[id]})
    db.journal.decks[device] = {"next":planned, "back":previous.duplicate()}
    db.persist("journal", db.journal)


func available(id: String) -> bool:
    if not db.objects.has(id) or not db.objects.has(device):
        return false
    var o: Dictionary = db.objects[id]
    if o.kind not in ["tape", "disc"] or o.group or not o.get("asset", "") or not db.accepts(device, o):
        return false
    # Don't pull an item out of someone else's TV, even when it's idle.
    return db.objects.get(o.holder, {}).get("kind", "") not in db.PLAYERS


func stamp(id: String) -> String:
    var o: Dictionary = db.objects[id]
    return JSON.stringify([o.asset, o.holder, int(o.slot), o.on, o.area,
        roundi(o.x * 100), roundi(o.y * 100), roundi(o.z * 100)])


func prune() -> bool:
    var changed := false
    for i in range(queue.size() - 1, -1, -1):
        var id := queue[i]
        if not available(id) or marks.get(id) != stamp(id):
            marks.erase(id)
            queue.remove_at(i)
            changed = true
    for i in range(previous.size() - 1, -1, -1):
        if not available(previous[i]):
            previous.remove_at(i)
            changed = true
    if changed:
        store()
    return changed


func reserve(id: String, first := false) -> String:
    if not available(id):
        return L10n.text("This item has moved or is already in a player.")
    var capacity := Config.integer("media.library", "queue_capacity", LIMIT, 1, LIMIT)
    if queue.size() >= capacity and id not in queue:
        return L10n.text("The queue is full. Remove an item first.")
    queue.erase(id)
    if first:
        queue.push_front(id)
    else:
        queue.append(id)
    marks[id] = stamp(id)
    store()
    return ""


func remove(id: String) -> void:
    queue.erase(id)
    marks.erase(id)
    store()


func clear() -> void:
    queue.clear()
    marks.clear()
    store()


func replace(old: String, id: String, going_back: bool) -> String:
    if not available(id) or (marks.has(id) and marks[id] != stamp(id)):
        return L10n.text("This item moved. Pick it from its new location.")
    if not db.objects.has(old) or db.objects[old].holder != device:
        return L10n.text("The current recording is no longer in this player.")
    # Both objects change hands in the same validated island transaction.
    replacing = true
    var problem: String = db.transfer(id, device, true)
    replacing = false
    if problem:
        return problem
    queue.erase(id)
    marks.erase(id)
    previous.erase(id)
    previous.erase(old)
    if going_back:
        # Next after Previous returns to the interrupted recording.
        if queue.size() < LIMIT:
            queue.push_front(old)
            marks[old] = stamp(old)
    else:
        previous.push_front(old)
        if previous.size() > RECENT:
            previous.pop_back()
    store()
    db.remember()
    return ""
