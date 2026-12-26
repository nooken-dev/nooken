extends RefCounted
## Up to ten workspaces within each computer. Only the presentation moves.
## Never migrate a client to another corner, folder, or browser profile.
const MAX_WORKSPACES := 10
const MAX_NAME_LENGTH := 48

var space
var _workspaces = ClassDB.instantiate(&"LandsideWorkspaces")


func at_desk(owner: String) -> int:
    return _workspaces.at_desk(owner)


func current() -> int:
    return at_desk(space.computer)


func _names(owner: String) -> Array:
    var saved: Variant = space.desk.app.db.settings.get("desktop_workspaces")
    var names: Variant = saved.get(owner) if saved is Dictionary else null
    return names.slice(0,MAX_WORKSPACES) if names is Array else []


func visible(ids: Array[int], include_current := true) -> Array[int]:
    return _workspaces.visible(space.computer, ids, include_current)


func prune(used: Array[int]) -> void:
    for index: int in _workspaces.prune(space.computer, used):
        space.tiles.discard_workspace(_page_key(space.computer, index))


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
    return _workspaces.number(_window_desk(id), id)


static func _page_key(owner: String, page: int) -> String:
    return owner + "/" + str(page)


func _key() -> String:
    return _page_key(space.computer,current())


func select() -> void:
    space.tiles.select(_key(),space.ratio)


func bind(id: int, owner: String) -> void:
    if space.belongs(space.feeds.info(id),space.computer): owner = space.computer
    _workspaces.bind_window(owner, id)


func forget(id: int) -> void:
    _workspaces.forget(id)


func members(include_minimized := true) -> Array[int]:
    return _workspaces.members(space.computer, space.ids(space.computer, include_minimized))


func reveal(id: int) -> void:
    _select(_workspaces.reveal(space.computer, id))


func _select(index: int) -> void:
    if current() == index: return
    remember_maximized_window()
    if not _workspaces.select_page(space.computer, index): return
    space.fullscreen_id = -1
    space.zoomed = -1
    select()
    space.desk.refresh_surfaces()

func remember_maximized_window() -> void:
    var id: int = space.zoomed
    if id >= 0:
        var hidden: bool = space.hidden(id) or space.feeds.info(id).get("minimized", false)
        _workspaces.remember_maximized(space.computer, id, space.fullscreen_id, space.compact_agent(id), hidden)

func restore_maximized_window(id: int) -> bool:
    return _workspaces.restore_maximized(space.computer, id)


func place(id: int, index: int, target_owner: Variant = null) -> void:
    var owner: String = _window_desk(id) if target_owner == null else target_owner
    var previous_page: int = _workspaces.place(owner, id, index)
    if previous_page: space.tiles.unplace(id, _page_key(owner, previous_page))


func go(index: int, move := false, follow := true) -> void:
    var desk = space.desk
    var selected: int = desk.selected if desk.mode == desk.Mode.USE else -1
    var visit: Dictionary = _workspaces.navigate(space.computer, index, selected, move, follow)
    if visit.is_empty(): return
    if visit.previous: space.tiles.unplace(selected, _page_key(space.computer, visit.previous))
    if space.palette.visible: space.palette.dismiss(false)
    _select(visit.page)
    # Selection can change the available surfaces. Resolve focus from the new scene.
    var target: int = _workspaces.focus_target(space.computer, space.ids(space.computer, false), visit.preferred)
    if target >= 0: desk.focus_screen(target)
    else: space.show_empty()
    space.refresh_dock()


func cycle(step: int) -> void:
    var target: int = _workspaces.cycle(space.computer, space.ids(space.computer), step)
    if target: go(target)


func previous() -> void:
    var target: int = _workspaces.previous(space.computer)
    if target: go(target)
