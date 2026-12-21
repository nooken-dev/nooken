extends RefCounted
## Up to ten workspaces within each computer. Only the presentation moves.
## Never migrate a client to another corner, folder, or browser profile.
const MAX_WORKSPACES := 10
const MAX_NAME_LENGTH := 48

var space
var _by_slot := {}
var _current := {}
var _previous := {}
var _last_focus := {}


func at_desk(owner: String) -> int:
    return _current.get(owner,1)


func current() -> int:
    return at_desk(space.computer)


func _names() -> Array:
    var saved: Variant = space.desk.app.db.settings.get("desktop_workspaces")
    var names: Variant = saved.get(space.computer) if saved is Dictionary else null
    return names.slice(0,MAX_WORKSPACES) if names is Array and not names.is_empty() else [""]


func count() -> int:
    return _names().size()


func custom_name(index: int) -> String:
    var names := _names()
    var value: Variant = names[index-1] if index >= 1 and index <= names.size() else null
    return value if value is String else ""


func default_name(index: int) -> String:
    return "Workspace %d" % index


func title(index: int) -> String:
    var custom := custom_name(index)
    return custom if custom else default_name(index)


func description(index: int) -> String:
    var custom := custom_name(index)
    return custom + " · " + default_name(index) if custom else default_name(index)


func _save(names: Array) -> bool:
    var db = space.desk.app.db
    var saved: Variant = db.settings.get("desktop_workspaces")
    var owners: Dictionary = saved.duplicate() if saved is Dictionary else {}
    owners[space.computer] = names
    var settings: Dictionary = db.settings.duplicate()
    settings.desktop_workspaces = owners
    if not db.persist("settings",settings):
        space.desk.app.toast("Couldn’t save workspaces","desktop")
        return false
    db.settings.desktop_workspaces = owners
    return true


func _ensure(index: int) -> bool:
    var names := _names()
    if index <= names.size(): return true
    while names.size() < index: names.append("")
    return _save(names)


func add() -> bool:
    var size := count()
    return size < MAX_WORKSPACES and _ensure(size+1)


func rename(index: int, text: String) -> bool:
    var names := _names()
    if index < 1 or index > names.size(): return false
    names[index-1] = text.strip_edges().left(MAX_NAME_LENGTH)
    return _save(names)


func number(id: int) -> int:
    return _by_slot.get(id,1)


func _key() -> String:
    return space.computer + "/" + str(current())


func select() -> void:
    space.tiles.select(_key(),space.ratio)


func bind(id: int, owner: String) -> void:
    if space.belongs(space.feeds.info(id),space.computer): owner = space.computer
    _by_slot[id] = at_desk(owner)


func forget(id: int) -> void:
    _by_slot.erase(id)
    for key in _last_focus.keys():
        if _last_focus[key] == id: _last_focus.erase(key)


func members(include_minimized := true) -> Array[int]:
    var ids: Array[int] = space.ids(space.computer,include_minimized)
    return ids.filter(func(id): return number(id) == current())


func reveal(id: int) -> void:
    if not _by_slot.has(id): bind(id,space.computer)
    if number(id) != current(): _select(number(id))
    _last_focus[_key()] = id


func _select(index: int) -> void:
    if current() == index: return
    _previous[space.computer] = current()
    _current[space.computer] = index
    space.fullscreen_id = -1
    space.zoomed = -1
    select()
    space.desk.refresh_surfaces()


func place(id: int, index: int) -> void:
    if id<0 or index<1 or index>MAX_WORKSPACES or number(id)==index: return
    space.tiles.unplace(id)
    _by_slot[id] = index


func go(index: int, move := false, follow := true) -> void:
    if index < 1 or index > MAX_WORKSPACES: return
    var desk = space.desk
    var selected: int = desk.selected
    if move and (desk.mode!=desk.Mode.USE or number(selected) == index): return
    if not _ensure(index): return
    if move:
        place(selected,index)
        if not follow: index = current()
    if space.palette.visible: space.palette.dismiss(false)
    _select(index)
    var ids := members(false)
    if move and follow:
        desk.focus_screen(selected)
    elif ids:
        var last: int = _last_focus.get(_key(),-1)
        desk.focus_screen(last if last in ids else ids[0])
    else:
        # An empty workspace goes directly to app search. Esc always exits.
        desk.leave(true)
        desk.app.open("launcher",{"owner":space.computer})
    space.refresh_dock()


func cycle(step: int) -> void:
    var size := count()
    if size > 1: go(posmod(current()-1+step,size)+1)


func previous() -> void:
    go(_previous.get(space.computer,1))
