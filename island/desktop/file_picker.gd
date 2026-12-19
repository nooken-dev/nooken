extends Node
## The desktop owns the dialog. This node tracks its result and the app
## entitled to receive it, and holds game input until the chooser closes.
const MODES := {
    FileDialog.FILE_MODE_OPEN_FILE: "open",
    FileDialog.FILE_MODE_OPEN_FILES: "multiple",
    FileDialog.FILE_MODE_OPEN_DIR: "folder",
    FileDialog.FILE_MODE_SAVE_FILE: "save"
}

var _game
var _callback: Callable
var _action: int
var _portal := {}
var _return_control: Control
var _return_token := ""
var _pending := false
var _closing := false
var _linux := OS.get_name() == "Linux"


# Requests come from a private app channel. The client token protects against
# slot reuse, the request number distinguishes successive dialogs in one app.
static func portal(game, request: Dictionary) -> void:
    var owner := {"slot":int(request.slot),"token":str(request.token),"id":int(request.id)}
    var busy: bool = game._choosing_file()
    if busy and game.file_picker.has_method("owns") and game.file_picker.owns(owner):
        if request.get("cancelled",false):
            game.file_picker.withdraw()
        return
    if request.get("cancelled",false): return
    if OS.get_name() != "Linux" or busy or game.feeds.active != owner.slot or not _present(game,owner):
        _reply(game,owner,"cancelled")
        return
    var action: Variant = MODES.find_key(request.mode)
    if action == null:
        _reply(game,owner,"error")
        return
    var title := str(request.title).strip_escapes().strip_edges().left(160)
    if not title: title = "Choose a file"
    game.file_dialog(action,title,Callable(),request.name,PackedStringArray(request.filters),request.folder,owner)


static func _present(game, owner: Dictionary) -> bool:
    var desk = game.monitors
    var space = desk.workspace
    var id: int = owner.slot
    if not game.initialized or game.busy or game.checking_quit or game.mode or not space or space.palette.visible: return false
    if desk.mode != desk.Mode.USE or desk.selected != id: return false
    var info: Dictionary = game.feeds.info(id)
    if info.get("token") != owner.token or info.get("state") != "live" or space.hidden(id) or info.get("minimized",false): return false
    if space.showing: return space.views.has(id) and space.views[id].visible
    return desk.screens.has(id) and desk.screens[id].visible


static func _reply(game, owner: Dictionary, status: String, paths := PackedStringArray(), current_filter := -1) -> void:
    var response := {"token":owner.token,"id":owner.id,"status":status}
    if status == "ok":
        response.paths = paths
        if current_filter >= 0: response.current_filter = current_filter
    var result: Dictionary = game.feeds._call("portal_reply",owner.slot,JSON.stringify(response))
    if status == "ok" and result.has("error"):
        # An oversized selection can fail before the request is consumed.
        _reply(game,owner,"error")
        game.toast("The app couldn’t receive your selection.","folder")


func owns(owner: Dictionary) -> bool:
    return _portal == owner


func open(game, action: int, title: String, callback: Callable, filename: String,
        filters: PackedStringArray, folder: String, owner: Dictionary) -> void:
    _game = game
    _action = action
    _callback = callback
    _portal = owner
    _return_control = get_viewport().gui_get_focus_owner()
    if _return_control: _return_control.release_focus()
    var desk = game.monitors
    if desk.mode == desk.Mode.USE and (desk._keyboard or desk._pending_focus):
        _return_token = game.feeds.info(desk.selected).get("token","")
        desk._blur()
    if desk.workspace: desk.workspace.keys.reset()
    var base: String = game.picker_home()
    if game.qa_path and base != OS.get_environment("HOME"):
        if folder.simplify_path() != base and not folder.simplify_path().begins_with(base+"/"):
            folder = base
    elif not folder:
        folder = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
    if not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
        folder = base if base.is_absolute_path() else "/"
    var leaf := filename.get_file()
    if _linux:
        var parent := ""
        if DisplayServer.get_name() == "X11":
            parent = "x11:%x" % DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
        var request := {"mode":MODES[action],"title":title,"folder":folder,"name":leaf,
            "filters":filters,"parent":parent}
        var reply: Dictionary = game.feeds._call("picker_start",-1,JSON.stringify(request))
        _pending = reply.get("status") == "pending"
        if not _pending: _error(reply.get("error","Couldn’t open the system file picker."))
    elif DisplayServer.file_dialog_show(title,folder,leaf,false,action as DisplayServer.FileDialogMode,
            filters,_native_done,get_window().get_window_id()) != OK:
        _error("Couldn’t open the system file picker.")


func _process(_delta: float) -> void:
    if _closing: return
    if _portal and not _present(_game,_portal):
        _finish("cancelled")
        return
    if not _pending: return
    var result: Dictionary = _game.feeds._call("picker_result")
    if result.get("status") == "pending": return
    _pending = false
    match result.get("status"):
        "cancelled": _finish("cancelled")
        "ok": _finish("ok",PackedStringArray(result.paths),int(result.get("current_filter",-1)))
        _: _error(result.get("error","Couldn’t open the system file picker."))


func _input(event: InputEvent) -> void:
    if is_instance_valid(_game.share_picker) and _game.share_picker.routes_pointer(event): return
    get_viewport().set_input_as_handled()


func _native_done(confirmed: bool, paths: PackedStringArray, _filter: int) -> void:
    _finish("ok" if confirmed and paths else "cancelled",paths if confirmed else PackedStringArray())


func _error(message: String) -> void:
    _game.toast(message,"folder")
    _finish("error")


func withdraw() -> void:
    _portal = {} # The originating app already closed its request.
    _finish("cancelled")


func _finish(status: String, paths := PackedStringArray(), current_filter := -1) -> void:
    if _closing: return
    _closing = true
    # Keep the input guard through the current input dispatch.
    _deliver.call_deferred(status,paths,current_filter)


func _deliver(status: String, paths: PackedStringArray, current_filter: int) -> void:
    if _game.file_picker != self: return
    var owner := _portal
    _portal = {}
    var valid := owner.is_empty() or _present(_game,owner)
    shutdown()
    if owner: _reply(_game,owner,status if valid else "cancelled",paths,current_filter)
    if not valid: return
    if is_instance_valid(_return_control) and _return_control.is_visible_in_tree():
        _return_control.grab_focus()
    if _return_token:
        _game.monitors._return_token = _return_token
        if get_window().has_focus(): _game.monitors._focus_in()
    if status == "ok" and _callback.is_valid():
        if _action == FileDialog.FILE_MODE_OPEN_FILES: _callback.call(paths)
        else: _callback.call(paths[0])


func shutdown() -> void:
    _closing = true
    set_process_input(false)
    _stop()
    if _portal:
        _reply(_game,_portal,"cancelled")
        _portal = {}
    if _game.file_picker == self: _game.file_picker = null
    queue_free()


func _stop() -> void:
    if _pending:
        _pending = false
        _game.feeds._call("picker_cancel")


func _exit_tree() -> void:
    _stop()
