extends RefCounted
## Surface lifetime and position belong to a window. App profiles, logins
## and the worker process belong to the session that opened it.
const Picture = preload("res://desktop/browser_picture.gd")
var space
var _pending: Array[Dictionary] = []
var _full := false
var _drop := {}
var pictures := {}


func forget(id: int) -> void:
    var picture: Window = pictures.get(id)
    if not is_instance_valid(picture): return
    pictures.erase(id)
    picture.hide()
    picture.queue_free()


func arrive(windows: Array) -> void:
    for info: Dictionary in windows:
        if info.has("token") and info.has("opener"): _pending.append(info)
    space._next_check = 0


func released(id: int, point: Vector2) -> void:
    _drop = {"token":space.feeds.info(id).get("token",""),"at":point,"when":Time.get_ticks_msec()}


func focus_drop(source: int, target: int, token: String) -> void:
    _drop.clear()
    if space.showing and space.desk.selected == source and space.feeds.info(target).get("token") == token:
        space.open_view(target)


func poll() -> void:
    if not _pending: return
    var desk = space.desk
    # Wait for the matching button-up before giving focus to a new toplevel.
    if desk._held or desk.spatial.busy() or desk.mode in [desk.Mode.EDIT,desk.Mode.PICK]: return
    if is_instance_valid(desk.app.file_picker) and desk.app.file_picker.visible: return
    while _pending:
        var item: Dictionary = _pending[0]
        if space.slot_for(item.token) >= 0:
            _pending.pop_front()
            continue
        var slot: int = space._free()
        if slot < 0:
            if not _full:
                space._warn("All screens are in use. Close a window to show the next one.")
                _full = true
            return
        _pending.pop_front()
        _full = false
        var origin: int = space.slot_for(item.opener)
        var here: bool = origin >= 0 and desk.mode == desk.Mode.USE and origin == desk.selected \
            and not space.palette.visible and not desk.app.mode and not space.hidden(origin)
        var result: Dictionary = desk.bind_window(slot,item.token,false)
        if result.has("error"): continue # Already withdrawn by the application.
        if item.get("picture", false):
            var picture := Picture.new()
            pictures[slot] = picture
            picture.setup(space, slot, item, pictures.size() - 1)
            continue
        if origin >= 0:
            space.pages.place(slot,space.pages.number(origin))
            var screen = desk.screens[slot]
            screen.area = desk.screens[origin].area
        if item.has("parent"): space.tiles.float_window(slot)
        if here:
            if not space.showing: _beside(slot,origin)
            desk.focus_screen(slot,space.showing)
        elif space.showing and slot in space.pages.members(false):
            # Never pull the user into another computer or workspace.
            space.reflow()
        space.refresh_dock()


func _beside(slot: int, origin: int) -> void:
    var screen = space.desk.screens[slot]
    var source = space.desk.screens[origin]
    var frame: Transform3D = source.global_transform
    var offset := Vector3(maxf(2.,source.content.x)+.22,0.,0.)
    screen.global_transform = frame.translated_local(offset)


func first_offset(view,info: Dictionary) -> Vector2:
    var origin: int = space.slot_for(info.get("opener",""))
    if origin >= 0 and origin != view.id and space.views.has(origin):
        var owner = space.views[origin]
        var center: Vector2 = owner.bounds.get_center()
        if info.has("parent"):
            return center - view.bounds.get_center()
        if _drop.get("token") == info.opener and Time.get_ticks_msec()-int(_drop.when) < 1600:
            var at: Vector2 = _drop.at * space.density()
            _drop.clear()
            return at - Vector2(minf(155.,view.bounds.size.x*.3),15.) - view.bounds.position
        return center + Vector2(52,46) * space.density() - view.bounds.get_center()
    var order: Array[int] = space.ids(space.computer,false)
    var offset := maxi(0,order.find(view.id)) % 6
    return Vector2(52,46) * (offset if offset % 2 else -offset) * space.density()


# A real modal must stay reachable even if its parent was focused via the
# dock, a spatial screen or a desktop shortcut. Plain transients are free.
func focus_target(slot: int) -> int:
    var id := slot
    var visited := {}
    while id >= 0 and not visited.has(id):
        visited[id] = true
        var token: String = space.feeds.info(id).get("token","")
        if token.is_empty(): break
        var found := -1
        for child: int in space.feeds.clients:
            var info: Dictionary = space.feeds.info(child)
            if info.get("parent") == token and info.get("modal",false) and space.Apps.running(info):
                found = child
        if found < 0: break
        id = found
    return id


func restore_after(id: int, remaining: Array[int]) -> int:
    var owner: int = space.slot_for(space.feeds.info(id).get("opener",""))
    return owner if owner in remaining else -1
