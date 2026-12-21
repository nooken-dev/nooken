extends RefCounted
## Up to ten workspaces within each computer. Only the presentation moves.
## Never migrate a client to another corner, folder, or browser profile.
const MAX_WORKSPACES := 10
const MAX_NAME_LENGTH := 48

var space
var _order := {}
var _by_slot := {}
var _current := {}
var _previous := {}
var _last_focus := {}


func at_desk(owner: String) -> int:
    return maxi(1,_pages(owner).find(_current.get(owner,0))+1)


func current() -> int:
    return at_desk(space.computer)


func _names(owner: String) -> Array:
    var saved: Variant = space.desk.app.db.settings.get("desktop_workspaces")
    var names: Variant = saved.get(owner) if saved is Dictionary else null
    return names.slice(0,MAX_WORKSPACES) if names is Array and not names.is_empty() else [""]


func _pages(owner: String) -> Array[int]:
    # Positions are shortcuts. Layouts and live windows follow workspace IDs.
    if not _order.has(owner):
        var pages: Array[int] = []
        for index in _names(owner).size(): pages.append(index+1)
        _order[owner] = pages
    return _order[owner]


func count() -> int:
    return _pages(space.computer).size()


func custom_name(index: int) -> String:
    var names := _names(space.computer)
    var value: Variant = names[index-1] if index >= 1 and index <= names.size() else null
    return value if value is String else ""


func default_name(index: int) -> String:
    return "Workspace %d" % index


func title(index: int) -> String:
    var custom := custom_name(index)
    return custom if custom else default_name(index)


func display_name(index: int) -> String:
    var custom := custom_name(index)
    return custom if custom else str(index)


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
    var pages := _pages(space.computer)
    var names := _names(space.computer)
    if index <= names.size(): return true
    while names.size() < index: names.append("")
    if not _save(names): return false
    for page in range(1,MAX_WORKSPACES+1):
        if page not in pages: pages.append(page)
        if pages.size() == index: break
    return true


func add() -> bool:
    var size := count()
    return size < MAX_WORKSPACES and _ensure(size+1)


func rename(index: int, text: String) -> bool:
    var names := _names(space.computer)
    if index < 1 or index > names.size(): return false
    names[index-1] = text.strip_edges().left(MAX_NAME_LENGTH)
    return _save(names)


func reorder(index: int, target: int) -> bool:
    var owner: String = space.computer
    var pages := _pages(owner)
    if index < 1 or index > pages.size() or target < 1 or target > pages.size() or target == index: return false
    var names := _names(owner)
    var title_at_index: Variant = names[index-1]
    names.remove_at(index-1)
    names.insert(target-1,title_at_index)
    if not _save(names): return false
    _remember_current(owner,pages[0])
    var page := pages[index-1]
    pages.remove_at(index-1)
    pages.insert(target-1,page)
    space.refresh_dock()
    return true


func neighbor(index: int) -> int:
    return index+1 if index < count() else index-1


func remove(index: int) -> bool:
    var owner: String = space.computer
    var pages := _pages(owner)
    if pages.size() <= 1 or index < 1 or index > pages.size(): return false
    var names := _names(owner)
    names.remove_at(index-1)
    if not _save(names): return false

    _remember_current(owner,pages[0])
    var removed := pages[index-1]
    var destination := pages[neighbor(index)-1]
    for id: int in space.ids(owner):
        var positions: Dictionary = _by_slot[id]
        if positions[owner] == removed: positions[owner] = destination
    pages.remove_at(index-1)
    var removed_key := _page_key(owner,removed)
    space.tiles.discard_workspace(removed_key)
    _last_focus.erase(removed_key)
    if _previous.get(owner) == removed: _previous.erase(owner)
    if _current[owner] == removed:
        _current[owner] = destination
        select()
    space.desk.refresh_surfaces()
    space.reflow()
    return true


func _remember_current(owner: String, first: int) -> void:
    if not _current.has(owner): _current[owner] = first
    for id: int in space.ids(owner):
        var positions: Dictionary = _by_slot.get_or_add(id,{})
        positions.get_or_add(owner,first)


func _window_desk(id: int) -> String:
    var info: Dictionary = space.feeds.info(id)
    return space.computer if space.belongs(info,space.computer) else info.get("computer","")


func number(id: int) -> int:
    var owner := _window_desk(id)
    return maxi(1,_pages(owner).find(_by_slot.get(id,{}).get(owner,0))+1)


static func _page_key(owner: String, page: int) -> String:
    return owner + "/" + str(page)


func _key() -> String:
    return _page_key(space.computer,_pages(space.computer)[current()-1])


func select() -> void:
    space.tiles.select(_key(),space.ratio)


func bind(id: int, owner: String) -> void:
    if space.belongs(space.feeds.info(id),space.computer): owner = space.computer
    _by_slot[id] = {owner:_pages(owner)[at_desk(owner)-1]}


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
    var pages := _pages(space.computer)
    _previous[space.computer] = pages[current()-1]
    _current[space.computer] = pages[index-1]
    space.fullscreen_id = -1
    space.zoomed = -1
    select()
    space.desk.refresh_surfaces()


func place(id: int, index: int, target_owner: Variant = null) -> void:
    if id < 0: return
    var owner: String = _window_desk(id) if target_owner == null else target_owner
    var pages := _pages(owner)
    if index < 1 or index > pages.size(): return
    var positions: Dictionary = _by_slot.get_or_add(id,{})
    var before: int = positions.get(owner,pages[0])
    if before == pages[index-1]: return
    space.tiles.unplace(id,_page_key(owner,before))
    positions[owner] = pages[index-1]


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
    go(maxi(1,_pages(space.computer).find(_previous.get(space.computer,0))+1))
