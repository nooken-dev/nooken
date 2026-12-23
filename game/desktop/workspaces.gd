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
var _maximized_windows := {}


func at_desk(owner: String) -> int:
    return _current.get(owner,1)


func current() -> int:
    return at_desk(space.computer)


func _names(owner: String) -> Array:
    var saved: Variant = space.desk.app.db.settings.get("desktop_workspaces")
    var names: Variant = saved.get(owner) if saved is Dictionary else null
    return names.slice(0,MAX_WORKSPACES) if names is Array else []


func visible(ids: Array[int], include_current := true) -> Array[int]:
    var used: Array[int] = []
    if include_current: used.append(current())
    for id in ids:
        var page := number(id)
        if page not in used: used.append(page)
    used.sort()
    return used


func prune(used: Array[int]) -> void:
    var active := current()
    for index in range(1,MAX_WORKSPACES+1):
        if index == active or index in used: continue
        var key := _page_key(space.computer,index)
        space.tiles.discard_workspace(key)
        _last_focus.erase(key)
        _maximized_windows.erase(key)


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
        space.desk.app.toast(L10n.text("Couldn’t save workspaces"),"desktop")
        return false
    db.settings.desktop_workspaces = owners
    return true


func rename(index: int, text: String) -> bool:
    if index < 1 or index > MAX_WORKSPACES: return false
    var names := _names(space.computer)
    while names.size() < index: names.append("")
    names[index-1] = text.strip_edges().left(MAX_NAME_LENGTH)
    return _save(names)


func _window_desk(id: int) -> String:
    var info: Dictionary = space.feeds.info(id)
    return space.computer if space.belongs(info,space.computer) else info.get("computer","")


func number(id: int) -> int:
    return _by_slot.get(id,{}).get(_window_desk(id),1)


static func _page_key(owner: String, page: int) -> String:
    return owner + "/" + str(page)


func _key() -> String:
    return _page_key(space.computer,current())


func select() -> void:
    space.tiles.select(_key(),space.ratio)


func bind(id: int, owner: String) -> void:
    if space.belongs(space.feeds.info(id),space.computer): owner = space.computer
    _by_slot[id] = {owner:at_desk(owner)}


func forget(id: int) -> void:
    _by_slot.erase(id)
    for key in _last_focus.keys():
        if _last_focus[key] == id: _last_focus.erase(key)
    for key in _maximized_windows.keys():
        if _maximized_windows[key] == id: _maximized_windows.erase(key)


func members(include_minimized := true) -> Array[int]:
    var ids: Array[int] = space.ids(space.computer,include_minimized)
    return ids.filter(func(id): return number(id) == current())


func reveal(id: int) -> void:
    if not _by_slot.has(id): bind(id,space.computer)
    if number(id) != current(): _select(number(id))
    _last_focus[_key()] = id


func _select(index: int) -> void:
    if current() == index: return
    remember_maximized_window()
    _previous[space.computer] = current()
    _current[space.computer] = index
    space.fullscreen_id = -1
    space.zoomed = -1
    select()
    space.desk.refresh_surfaces()

func remember_maximized_window() -> void:
    var id: int = space.zoomed
    if id>=0 and space.fullscreen_id<0 and not space.compact_agent(id) and number(id)==current() and not space.hidden(id):
        _maximized_windows[_key()] = id

func restore_maximized_window(id: int) -> bool:
    var key := _key()
    var matches: bool = _maximized_windows.get(key,-1)==id
    _maximized_windows.erase(key)
    return matches


func place(id: int, index: int, target_owner: Variant = null) -> void:
    if id < 0 or index < 1 or index > MAX_WORKSPACES: return
    var owner: String = _window_desk(id) if target_owner == null else target_owner
    var positions: Dictionary = _by_slot.get_or_add(id,{})
    var before: int = positions.get(owner,1)
    if before == index: return
    space.tiles.unplace(id,_page_key(owner,before))
    positions[owner] = index


func go(index: int, move := false, follow := true) -> void:
    if index < 1 or index > MAX_WORKSPACES: return
    var desk = space.desk
    var selected: int = desk.selected
    if move and (desk.mode!=desk.Mode.USE or number(selected) == index): return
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
        space.show_empty()
    space.refresh_dock()


func cycle(step: int) -> void:
    var used := visible(space.ids(space.computer))
    if used.size() > 1: go(used[posmod(used.find(current())+step,used.size())])


func previous() -> void:
    if _previous.has(space.computer): go(_previous[space.computer])
