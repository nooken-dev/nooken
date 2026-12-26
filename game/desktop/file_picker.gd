extends CanvasLayer
## The Linux chooser has its own seat and uses the same window frame as
## hosted apps. A selection belongs to the app that requested it.
const View := preload("res://desktop/flat_window.gd")
const Feeds := preload("res://desktop/feeds.gd")
const START_TIMEOUT_MS := 20000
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
var _dismissing := false
var _closing := false
var _linux := OS.get_name() == "Linux"
var _view: View
var _title: String
var _slot := -1
var _image: Texture2D
var _pixels := Vector2i.ZERO
var _deadline := 0
var _foreground := false
var _focused := false
var _buttons := 0
var _keys := {}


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
    if not title: title = L10n.text("Choose a file")
    game.file_dialog(action,title,Callable(),request.name,PackedStringArray(request.filters),request.folder,owner)


static func _present(game, owner: Dictionary) -> bool:
    var desk = game.monitors
    var space = desk.workspace
    var id: int = owner.slot
    if not game.initialized or game.busy or game.checking_quit or game.mode or not space or space.palette.visible: return false
    var info: Dictionary = game.feeds.info(id)
    if info.get("token") != owner.token or info.get("state") != "live" or space.hidden(id) or info.get("minimized",false): return false
    if game.companions.has_app(id): return game.companions.app_visible(id)
    if desk.mode != desk.Mode.USE or desk.selected != id: return false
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
        game.toast(L10n.text("The app couldn’t receive your selection."),"folder")


func owns(owner: Dictionary) -> bool:
    return _portal == owner


func open(game, action: int, title: String, callback: Callable, filename: String,
        filters: PackedStringArray, folder: String, owner: Dictionary) -> void:
    _game = game
    if get_window() != game.get_window(): game.feeds.cursor.use_viewport(get_window())
    _action = action
    _title = title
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
        _open_linux(title,folder,leaf,filters)
    elif DisplayServer.file_dialog_show(title,folder,leaf,false,action as DisplayServer.FileDialogMode,
            filters,_native_done,get_window().get_window_id()) != OK:
        _error(L10n.text("Couldn’t open the system file picker."))


func _open_linux(title: String, folder: String, leaf: String, filters: PackedStringArray) -> void:
    var size := Vector2i((Vector2(get_window().size) * .76).round().clamp(Vector2(640,420),Vector2(1800,1200)))
    var request := {"mode":MODES[_action],"title":title,"folder":folder,"name":leaf,
        "filters":filters,"width":size.x,"height":size.y}
    var reply: Dictionary = _game.feeds._call("picker_start",-1,JSON.stringify(request))
    if reply.get("status") != "pending":
        _error(reply.get("error",L10n.text("Couldn’t open the Linux file picker.")))
        return
    _slot = int(reply.slot)
    _pending = true
    _deadline = Time.get_ticks_msec() + START_TIMEOUT_MS
    _foreground = get_window().has_focus()
    name = "FilePicker"
    layer = 70
    _view = View.new()
    add_child(_view)
    _view.setup(_game.monitors,_cancel)
    _view.show_feed(_slot)
    _view.refresh_feed("starting",Vector2i.ZERO,Rect2i(),null,{"title":title})
    _view.refit()
    get_viewport().size_changed.connect(_view.refit)
    get_window().focus_entered.connect(_focus_in)
    get_window().focus_exited.connect(_focus_out)


func _process(_delta: float) -> void:
    if _closing: return
    if _portal and not _dismissing and not _present(_game,_portal):
        _cancel()
    if not _pending: return
    var result: Dictionary = _game.feeds._call("picker_result")
    if result.get("status") == "pending":
        _poll_window(result.get("resizable",false))
        return
    if result.get("status") == "dismissing": return
    _pending = false
    match result.get("status"):
        "cancelled": _cancel()
        "ok": _finish("ok",PackedStringArray(result.paths),int(result.get("current_filter",-1)))
        _: _error(result.get("error",L10n.text("Couldn’t open the Linux file picker.")))


func _poll_window(resizable: bool) -> void:
    var frame: Array = _game.feeds.native.desktop_frame(_slot)
    if frame.size() >= 2:
        var image := Feeds.frame_texture(frame,_image)
        if image:
            _image = image
            _pixels = frame[0]
            _view.refresh_feed("live",_pixels,Rect2i(Vector2i.ZERO,_pixels),_image,
                {"title":_title,"resizable":resizable})
            _focus()
    if not _image and Time.get_ticks_msec() >= _deadline:
        _error(L10n.text("The Linux file picker took too long to open."))


func _focus_in() -> void:
    _foreground = true
    _view.highlight(true)
    _focus()


func _focus() -> void:
    if not _foreground or not _image or _focused or not _pending or _closing or _dismissing: return
    _focused = _game.feeds._call("picker_focus").get("focused",false)


func _focus_out() -> void:
    _foreground = false
    _buttons = 0
    _keys.clear()
    _view.cancel()
    _view.highlight(false)
    _leave_pointer()
    if _pending and _focused: _game.feeds._call("picker_blur")
    _focused = false


func _leave_pointer() -> void:
    if _slot != -1 and _game.feeds.cursor.slot == _slot: _game.feeds.cursor.leave()


func _input(event: InputEvent) -> void:
    if is_instance_valid(_game.share_picker) and _game.share_picker.routes_pointer(event): return
    if _closing or _dismissing:
        get_viewport().set_input_as_handled()
        return
    if event is InputEventMouse and _view:
        if not _buttons and _view.wants_gui(event):
            _leave_pointer()
            return
        _mouse(event)
    elif event is InputEventKey and _linux:
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if event.pressed and not event.echo and code == KEY_ESCAPE:
            _cancel()
        elif _focused:
            if event.pressed:
                if not event.echo or _keys.has(code):
                    _keys[code] = true
                    _game.feeds._send_key(_slot,event)
            elif _keys.erase(code):
                _game.feeds._send_key(_slot,event)
    get_viewport().set_input_as_handled()


func _mouse(event: InputEventMouse) -> void:
    if not _buttons and _view.handle(event):
        _leave_pointer()
        return
    _focus()
    if not _focused: return
    var hit := _view.hit(event.position,_buttons != 0)
    if not _buttons and not hit.get("inside",false):
        _leave_pointer()
        return
    if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,
            MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_XBUTTON1,MOUSE_BUTTON_XBUTTON2]:
        var bit: int = 1 << (event.button_index - 1)
        if event.pressed: _buttons |= bit
        elif _buttons & bit: _buttons &= ~bit
        else: return
    _game.feeds._send_pointer(_slot,event,hit.pixel)


func _cancel() -> void:
    if _pending:
        _dismissing = true
        _focused = false
        _view.cancel()
        _leave_pointer()
        _game.feeds._call("picker_dismiss")
    else:
        _finish("cancelled")


func _native_done(confirmed: bool, paths: PackedStringArray, _filter: int) -> void:
    _finish("ok" if confirmed and paths else "cancelled",paths if confirmed else PackedStringArray())


func _error(message: String) -> void:
    _game.toast(message,"folder")
    _finish("error")


func withdraw() -> void:
    _portal = {} # The originating app already closed its request.
    _cancel()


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
        _game.monitors.remember_client(_return_token)
        if get_window().has_focus(): _game.monitors._focus_in()
    if status == "ok" and _callback.is_valid():
        if _action == FileDialog.FILE_MODE_OPEN_FILES: _callback.call(paths)
        else: _callback.call(paths[0])


func shutdown() -> void:
    _closing = true
    set_process_input(false)
    _stop()
    hide()
    if _portal:
        _reply(_game,_portal,"cancelled")
        _portal = {}
    if _game.file_picker == self: _game.file_picker = null
    queue_free()


func _stop() -> void:
    _leave_pointer()
    if _pending:
        _pending = false
        _game.feeds._call("picker_cancel")


func _exit_tree() -> void:
    _stop()
