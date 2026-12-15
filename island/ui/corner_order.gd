extends RefCounted
## Corner identity, list order and keyboard position are separate. A vacancy
## never shifts a different shortcut. The original project records stay intact.
const COUNT := 6
var all: Array = []
var slots: Array = []
var away: Dictionary = {}

func read(db):
    all = []
    var known = db.settings.get("project_order", ["studio", "paper"])
    if not known is Array: known = []
    for key in known:
        if db.projects.has(key) and key not in all: all.append(key)
    var added := []
    for key in db.projects:
        if key not in all:
            all.append(key)
            added.append(key)

    away = {}
    var stored = db.settings.get("corners_away", {})
    if stored is Dictionary:
        for key in stored:
            if key == db.active or not db.projects.has(key): continue
            var slot = stored[key]
            away[key] = clampi(int(slot), -1, COUNT - 1) if slot is float or slot is int else -1

    var saved = db.settings.get("corner_slots")
    slots = []
    slots.resize(COUNT)
    slots.fill("")
    if saved is Array:
        for i in mini(saved.size(), COUNT):
            var key = saved[i]
            if key is String and db.projects.has(key) and key not in away and key not in slots:
                slots[i] = key
    # Older profiles used the first six entries in project_order. Only new
    # projects fill vacancies once explicit keyboard positions have been saved.
    for key in (added if saved is Array else all):
        var space := slots.find("")
        if space == -1: break
        if key not in slots and key not in away: slots[space] = key
    db.settings.project_order = all.duplicate()
    db.settings.corner_slots = slots.duplicate()
    db.settings.corners_away = away.duplicate()

func visible_keys(put_away: bool) -> Array:
    var result := []
    if not put_away:
        for key in slots:
            if key: result.append(key)
    for key in all:
        if away.has(key) == put_away and key not in slots:
            result.append(key)
    return result

func _save(db, next: Array, hidden: Dictionary, current: String) -> bool:
    # Commit the keyboard, shelf and fallback together, even when putting
    # away the current corner. A failed write leaves the UI unchanged.
    var update := {"corner_slots":next, "corners_away":hidden, "corner":current}
    var proposed: Dictionary = db.settings.duplicate()
    proposed.merge(update, true)
    if not db.persist("settings", proposed): return false
    db.settings.merge(update, true)
    slots = next
    away = hidden
    return true

func assign(db, key: String, index: int) -> bool:
    if index < 0 or index >= COUNT or key in away or not db.projects.has(key): return false
    var next := slots.duplicate()
    var before := next.find(key)
    if before == index:
        next[index] = ""
    else:
        if before >= 0: next[before] = next[index]
        next[index] = key
    return _save(db, next, away, db.active)

func put_away(db, key: String, current: String) -> bool:
    if key in away or not db.projects.has(key) or current == key or current in away or not db.projects.has(current):
        return false
    var next := slots.duplicate()
    var hidden := away.duplicate()
    var index := slots.find(key)
    hidden[key] = index
    if index >= 0: next[index] = ""
    return _save(db, next, hidden, current)

func bring_back(db, key: String) -> bool:
    if key not in away: return true
    var hidden := away.duplicate()
    var next := slots.duplicate()
    var slot: int = hidden[key]
    if slot >= 0 and not next[slot]: next[slot] = key
    hidden.erase(key)
    return _save(db, next, hidden, db.active)
