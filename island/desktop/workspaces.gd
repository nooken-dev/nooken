extends RefCounted
## Ten numbered workspaces within each computer. Only the presentation moves.
## Never migrate a client to another corner, folder, or browser profile.
var space
var _by_slot := {}
var _current := {}
var _previous := {}
var _last_focus := {}


func at_desk(owner: String) -> int:
    return _current.get(owner,1)


func current() -> int:
    return at_desk(space.computer)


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
    if id<0 or index<1 or index>10 or number(id)==index: return
    space.tiles.unplace(id)
    _by_slot[id] = index


func go(index: int, move := false, follow := true) -> void:
    if index < 1 or index > 10: return
    var desk = space.desk
    var selected: int = desk.selected
    if move:
        if desk.mode!=desk.Mode.USE or number(selected) == index: return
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
    var used: Array[int] = [current()]
    for id in space.ids(space.computer):
        if number(id) not in used: used.append(number(id))
    if used.size() == 1:
        go(posmod(current()-1+step,10)+1)
        return
    used.sort()
    go(used[posmod(used.find(current())+step,used.size())])


func previous() -> void:
    go(_previous.get(space.computer,1))
