extends RefCounted
## Surface lifetime and position belong to a window. App profiles, logins
## and the worker process belong to the session that opened it.
const Picture = preload("res://desktop/browser_picture.gd")
var space
var _windows = ClassDB.instantiate(&"LandsideNativeWindows")
var pictures := {}


func forget(id: int) -> void:
    _windows.forget(id)
    var picture: Window = pictures.get(id)
    pictures.erase(id)
    if not is_instance_valid(picture): return
    picture.hide()
    picture.queue_free()


func arrive(windows: Array) -> void:
    _windows.arrive(windows)
    space._next_check = 0


func released(id: int, point: Vector2) -> void:
    _windows.released(id, space.feeds.info(id).get("token", ""), point, Time.get_ticks_msec())


func focus_drop(source: int, target: int, token: String) -> void:
    var current: String = space.feeds.info(target).get("token", "")
    if _windows.focus_drop(source, space.desk.selected, space.showing, token, current):
        space.open_view(target)


func poll() -> void:
    var desk = space.desk
    while _windows.has_pending():
        # A bind can change the selected screen or start another interaction.
        var item: Dictionary = _windows.next_window(space.feeds.clients, {
            "held": desk._held != 0 or desk.app.companions.app_pointer_held() or desk.spatial.busy(),
            "editing": desk.mode in [desk.Mode.EDIT, desk.Mode.PICK],
            "choosing": desk.app._choosing_file(),
            "selected": desk.selected,
            "using": desk.mode == desk.Mode.USE,
            "overlay": space.palette.visible or desk.app.mode,
            "companions": desk.app.displays.has_companions(),
        })
        if item.is_empty(): return
        var slot: int = space._free()
        if slot < 0 or not _windows.reserve(item.token): return
        var origin: int = item.origin
        var result: Dictionary = desk.bind_window(slot,item.token,false)
        if result.has("error"): continue # Already withdrawn by the application.
        var output: String = desk.app.companions.app_display(origin)
        if item.picture and output.is_empty():
            var picture := Picture.new()
            pictures[slot] = picture
            picture.setup(space, slot, result, pictures.size() - 1)
            continue
        if origin >= 0:
            space.pages.place(slot,space.pages.number(origin))
            var screen = desk.screens[slot]
            screen.area = desk.screens[origin].area
            if not output.is_empty():
                desk.app.companions.move_app(slot, output)
                if desk.app.companions.has_app(slot): continue
        if item.transient: space.tiles.float_window(slot)
        if item.focus:
            if not space.showing:
                var source = desk.screens[origin]
                desk.screens[slot].global_transform = _windows.beside(source.global_transform, source.content.x)
            desk.focus_screen(slot,space.showing)
        elif space.showing and slot in space.pages.members(false):
            # Never pull the user into another computer or workspace.
            space.reflow(false, true)
        space.refresh_dock()


func first_offset(view,info: Dictionary) -> Vector2:
    var origin: int = space.slot_for(info.opener) if info.has("opener") else -1
    var owner := Rect2()
    if origin >= 0 and origin != view.id and space.views.has(origin) and space.views[origin].visible:
        owner = space.views[origin].presented_frame()
    var order: int = -1 if owner.has_area() else space.ids(space.computer, false).find(view.id)
    return _windows.first_offset(view.bounds, owner, info, space.density(), Time.get_ticks_msec(), order)


# A real modal must stay reachable even if its parent was focused via the
# dock, a spatial screen or a desktop shortcut. Plain transients are free.
func focus_target(slot: int) -> int:
    return _windows.focus_target(slot, space.feeds.clients)


func restore_after(id: int, remaining: Array[int]) -> int:
    return _windows.restore_after(id, space.feeds.clients, remaining)
