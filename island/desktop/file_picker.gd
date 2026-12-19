extends CanvasLayer
## The Files chooser has its own Wayland seat. It never occupies a screen,
## joins the task switcher, or participates in desktop layout and Focus.
const U = preload("res://ui/paint.gd")
const Feeds = preload("res://desktop/feeds.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const SLOT := 10
const MODES := {
    FileDialog.FILE_MODE_OPEN_FILE: "open",
    FileDialog.FILE_MODE_OPEN_FILES: "multiple",
    FileDialog.FILE_MODE_OPEN_DIR: "folder",
    FileDialog.FILE_MODE_SAVE_FILE: "save"
}
const HEADER := 38.
const PAD := 7.
const MARGIN := 24.
const START_TIMEOUT := 20000

var surface: TextureRect
var pixels := Vector2i.ZERO
var _game
var _feeds
var _callback: Callable
var _action: int
var _request := {}
var _portal := {}
var _caption := "Files"
var _return_control: Control
var _return_token := ""
var _foreground := true
var _pending := false
var _focused := false
var _closing := false
var _held := 0
var _keys := {}
var _deadline := 0
var _resize_at := 0
var _frame: Panel
var _header: HBoxContainer
var _title: Label
var _location: Label
var _status: VBoxContainer
var _heading: Label
var _detail: Label
var _actions: HBoxContainer
var _fallback: Button
var _box: FileDialog
var _cancel: Button
var _grip: Control
var _placed := Vector2.INF
var _custom := Vector2.ZERO
var _move := false
var _sizing := false
var _drag_start := Vector2.ZERO
var _drag_origin := Vector2.ZERO


# Requests come from a private app channel. The client token protects against
# slot reuse, the request number distinguishes successive dialogs in one app.
static func portal(game, request: Dictionary) -> void:
    var owner := {"slot":int(request.slot),"token":str(request.token),"id":int(request.id)}
    var busy: bool = game._choosing_file()
    if busy and game.file_picker is CanvasLayer and game.file_picker._portal == owner:
        if request.get("cancelled",false):
            game.file_picker._portal = {} # The caller has already withdrawn it.
            game.file_picker.cancel()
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


func open(game, action: int, title: String, callback: Callable, filename: String,
        filters: PackedStringArray, folder: String, owner := {}) -> void:
    _game = game
    _feeds = game.feeds
    _action = action
    _callback = callback
    _portal = owner
    if _portal: _caption += " · " + Apps.display_name(_feeds.info(owner.slot).kind)
    _return_control = get_viewport().gui_get_focus_owner()
    if _return_control: _return_control.release_focus()
    var desk = game.monitors
    if desk.mode == desk.Mode.USE and (desk._keyboard or desk._pending_focus):
        _return_token = _feeds.info(desk.selected).get("token","")
        desk._blur()
    if desk.workspace: desk.workspace.keys.reset()
    var home: String = game.picker_home()
    if game.qa_path and home != OS.get_environment("HOME"):
        # Browser defaults and Godot's Documents folder can point outside QA.
        if not folder.simplify_path().begins_with(home+"/"): folder = home
    elif not folder: folder = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
    if not folder.begins_with("/") or not DirAccess.dir_exists_absolute(folder):
        folder = home
    if not folder.begins_with("/"): folder = "/"
    _request = {"mode": MODES[action], "title": title, "folder": folder,
        "name": filename.get_file(), "filters": filters}
    _build(title)
    get_viewport().size_changed.connect(_resized)
    get_window().focus_entered.connect(_resume)
    get_window().focus_exited.connect(_blur)
    _start()


func _build(title: String) -> void:
    name = "FilePicker"
    layer = 70
    var shade := U.panel(self,Color("071f289e"),0)
    U.fill(shade)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    shade.mouse_force_pass_scroll_events = false
    shade.gui_input.connect(_outside)

    _frame = U.panel(self,U.PAPER,13,8)
    _frame.theme = U.theme()
    _frame.mouse_filter = Control.MOUSE_FILTER_STOP
    _frame.mouse_force_pass_scroll_events = false
    _header = U.row(_frame,11)
    _header.mouse_default_cursor_shape = Control.CURSOR_MOVE
    _header.mouse_filter = Control.MOUSE_FILTER_STOP
    U.glyph(_header,"folder",18.,U.PINE)
    _title = U.trim(U.txt(_header,title,16,U.INK,840))
    _location = U.txt(_header,"Ctrl + L    Location",13,U.SOFT,760)
    _cancel = U.button(_header,"Cancel",cancel,U.FOG,U.PINE,"close",28,9,10,14)
    _cancel.name = "CancelPicker"
    _cancel.accessibility_name = "Cancel file selection"

    _status = U.col(_frame,10,BoxContainer.ALIGNMENT_CENTER)
    _heading = U.txt(_status,"",23,U.DARK,920,HORIZONTAL_ALIGNMENT_CENTER)
    _detail = U.wrap(U.txt(_status,"",17,U.SOFT,740,HORIZONTAL_ALIGNMENT_CENTER))
    _detail.max_lines_visible = 3
    _actions = U.row(_status,12,BoxContainer.ALIGNMENT_CENTER)
    U.button(_actions,"Try again",_start,U.MINT,U.PINE,"",42,17,14,16).name = "RetryPicker"
    _fallback = U.button(_actions,"Use in-game chooser",_embedded,U.PINE,U.WHITE,"folder",42,17,14,16)
    _fallback.name = "EmbeddedPicker"

    surface = TextureRect.new()
    surface.name = "Files"
    surface.accessibility_name = title
    surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    surface.stretch_mode = TextureRect.STRETCH_SCALE
    surface.mouse_filter = Control.MOUSE_FILTER_STOP
    surface.mouse_force_pass_scroll_events = false
    _frame.add_child(surface)
    _grip = Control.new()
    _grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
    _grip.size = Vector2(16,16)
    _grip.draw.connect(_draw_grip)
    _frame.theme_changed.connect(_grip.queue_redraw)
    _frame.add_child(_grip)


func _draw_grip() -> void:
    var corner := _grip.size - Vector2(3,3)
    var color := U.foreground(U.PINE)
    for n in [5.,9.]:
        _grip.draw_line(corner-Vector2(0,n),corner-Vector2(n,0),color,1.6,true)


func _start() -> void:
    if _closing or _pending: return
    _heading.text = "Opening Files…"
    _detail.text = "Press Esc to cancel."
    _actions.hide()
    _layout()
    var target := _target()
    _request.width = target.x
    _request.height = target.y
    var reply: Dictionary = _feeds._call("picker_start",SLOT,JSON.stringify(_request))
    if reply.get("status") != "pending":
        _error(reply.get("error","The Linux file chooser is unavailable."))
        return
    _pending = true
    _deadline = Time.get_ticks_msec() + START_TIMEOUT
    set_process(true)


func _density() -> Vector2:
    return Vector2(get_window().size) / get_viewport().get_visible_rect().size.max(Vector2.ONE)


func _room() -> Vector2:
    var margins := Vector2(2. * (PAD + MARGIN), HEADER + PAD + 2. * MARGIN)
    return (Vector2(get_window().size) - margins * _density()).floor().max(Vector2.ONE)


func _target() -> Vector2i:
    if _custom != Vector2.ZERO:
        return Vector2i(_custom.round().clamp(Vector2(640,420),Vector2(4096,2400)).min(_room()))
    var ideal := (Vector2(get_window().size) * .8).round()
    return Vector2i(ideal.clamp(Vector2(960,620),Vector2(1800,1200)).min(_room()))


func _layout() -> void:
    var canvas := get_viewport().get_visible_rect().size
    var density := _density()
    var loaded := surface.texture != null
    _grip.visible = loaded
    _status.visible = not loaded
    surface.visible = loaded
    _title.text = _caption if loaded or _portal else _request.title
    if loaded:
        # Align the shared texture to the physical pixel grid, including on
        # fractional display scales. Only shrink it while a resize is pending.
        var fit := _room() / Vector2(pixels)
        var ratio := minf(1.,minf(fit.x,fit.y))
        var shown := (Vector2(pixels) * ratio).round().max(Vector2.ONE)
        surface.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if ratio == 1. else CanvasItem.TEXTURE_FILTER_LINEAR
        surface.size = shown / density
        surface.position = Vector2(PAD,HEADER)
        _frame.size = surface.size + Vector2(2. * PAD,HEADER + PAD)
    else:
        _frame.size = Vector2(572,252 if _actions.visible else 188)
        _status.position = Vector2(24,HEADER)
        _status.size = _frame.size - Vector2(48,HEADER+20)
    var center := (canvas - _frame.size) * .5
    var top := Vector2(PAD,HEADER)
    var at := _placed if loaded and _placed.is_finite() else center
    at = at.clamp(Vector2.ONE*PAD,canvas-_frame.size-Vector2.ONE*PAD)
    _frame.position = ((at + top) * density).round() / density - top
    _location.visible = loaded and _frame.size.x >= 420.
    _header.position = Vector2(11,0)
    _header.size = Vector2(_frame.size.x-18,HEADER)
    _grip.position = _frame.size - _grip.size


func _resized() -> void:
    if _closing or _box: return
    _end_drag()
    _layout()
    if _pending: _resize_at = Time.get_ticks_msec()+110


func _process(_delta: float) -> void:
    if _closing: return
    if _portal and not _present(_game,_portal):
        cancel()
        return
    if not _pending: return
    var result: Dictionary = _feeds._call("picker_result",SLOT)
    match result.get("status"):
        "cancelled":
            _pending = false
            cancel()
            return
        "ok":
            _pending = false
            var paths := PackedStringArray()
            for path in result.get("paths",[]):
                if not path is String or not path.begins_with("/"):
                    _error("Choose a local file or folder.")
                    return
                paths.append(path)
            var index := int(result.get("current_filter",-1))
            if paths: _finish(paths,index if index >= 0 and index < _request.filters.size() else -1)
            else: _error("Files returned an empty selection.")
            return
        "pending": pass
        _:
            _error(result.get("error","Files stopped responding."))
            return
    var now := Time.get_ticks_msec()
    if _resize_at and now >= _resize_at:
        _resize_at = 0
        var target := _target()
        if target != Vector2i(_request.width,_request.height):
            _request.width = target.x
            _request.height = target.y
            _feeds.resize_client(SLOT,target)
    var packet: Array = _feeds.native.desktop_frame(SLOT)
    if packet.size() >= 2:
        var texture := Feeds.frame_texture(packet,surface.texture)
        if texture:
            if surface.texture != texture: surface.texture = texture
            if pixels != packet[0]:
                pixels = packet[0]
                _layout()
                _focus()
    if not surface.texture and now >= _deadline:
        _error("Files is taking too long to open.")


func ready_for_input() -> bool:
    return _pending and _focused and not _closing and surface.texture != null


func point_for(pixel: Vector2) -> Vector2:
    var area := surface.get_global_rect()
    return area.position + (pixel + Vector2(.5,.5)) * area.size / Vector2(pixels).max(Vector2.ONE)


func _resume() -> void:
    _foreground = true
    _focus()


func _focus() -> void:
    if not _pending or _closing or not _foreground or _focused or not surface.texture: return
    var reply: Dictionary = _feeds._call("picker_focus",SLOT)
    if reply.has("error"):
        _error(reply.error)
        return
    _focused = true


func _blur() -> void:
    _end_drag()
    _foreground = false
    if _feeds.cursor.slot == SLOT: _feeds.cursor.leave()
    if _pending and _focused: _feeds._call("picker_blur",SLOT)
    _focused = false
    _held = 0
    _keys.clear()


func _end_drag() -> void:
    if _sizing: _resize_at = Time.get_ticks_msec()
    _move = false
    _sizing = false


# Only take drags starting in game chrome. A press inside Files always
# keeps its Wayland grab, even when dragged beyond the client rectangle.
func _drag_frame(event: InputEventMouse) -> bool:
    if _held: return false
    if _move or _sizing:
        var delta := event.position - _drag_start
        if _move:
            _placed = _drag_origin + delta
            _layout()
        elif _sizing:
            _custom = _drag_origin + delta * _density()
            # Coalesce configure requests while dragging a native dialog.
            if not _resize_at: _resize_at = Time.get_ticks_msec()+42
        if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
            _end_drag()
        return true
    if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
        return false
    if _cancel.get_global_rect().has_point(event.position): return false
    _sizing = _grip.get_global_rect().has_point(event.position) and not surface.get_global_rect().has_point(event.position)
    _move = _header.get_global_rect().has_point(event.position)
    if not _move and not _sizing: return false
    if _feeds.cursor.slot == SLOT: _feeds.cursor.leave()
    _drag_start = event.position
    _placed = _frame.position
    _drag_origin = Vector2(pixels) if _sizing else _placed
    return true


# A press that opened the chooser need not have been delivered to Files.
# Likewise, after Alt+Tab discard releases from the previous keyboard seat.
func _input(event: InputEvent) -> void:
    if not visible: return
    if _closing:
        get_viewport().set_input_as_handled()
        return
    if _box: return
    if event is InputEventKey:
        get_viewport().set_input_as_handled()
        var code: int = event.physical_keycode if event.physical_keycode else event.keycode
        if not ready_for_input():
            if event.pressed and not event.echo:
                if code == KEY_ESCAPE: cancel()
                elif not _pending and code in [KEY_ENTER,KEY_KP_ENTER]:
                    if _fallback.visible: _embedded()
                    else: _start()
            return
        if event.pressed:
            if event.echo and not _keys.has(code): return
            _keys[code] = true
        elif not _keys.erase(code): return
        _feeds._send_key(SLOT,event)
    elif event is InputEventMouse and ready_for_input():
        # A moved Files title bar can sit directly under Stop sharing.
        if not (_held or _move or _sizing) and is_instance_valid(_game.share_picker) and _game.share_picker.routes_pointer(event):
            return
        if _drag_frame(event):
            get_viewport().set_input_as_handled()
            return
        var area := surface.get_global_rect()
        if not _held and not area.has_point(event.position):
            if _feeds.cursor.slot == SLOT: _feeds.cursor.leave()
            return
        get_viewport().set_input_as_handled()
        var uv: Vector2 = (event.position - area.position) / area.size
        var pixel := Vector2i((uv * Vector2(pixels)).floor()).clamp(Vector2i.ZERO,pixels-Vector2i.ONE)
        if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,
                MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_XBUTTON1,MOUSE_BUTTON_XBUTTON2]:
            var bit: int = 1 << (event.button_index - 1)
            if event.pressed: _held |= bit
            elif _held & bit: _held &= ~bit
            else: return
        _feeds._send_pointer(SLOT,event,pixel)
    elif not event is InputEventMouse:
        get_viewport().set_input_as_handled()


func _outside(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
        cancel()


func _stop() -> void:
    _end_drag()
    if _feeds.cursor.slot == SLOT: _feeds.cursor.leave()
    # An embedded fallback still belongs to the same requesting client.
    set_process(not _closing and not _portal.is_empty())
    if _pending:
        _pending = false
        _feeds._call("picker_cancel",SLOT)
    _keys.clear()
    _held = 0
    _focused = false
    _resize_at = 0
    pixels = Vector2i.ZERO
    surface.texture = null


func _error(message: String) -> void:
    _stop()
    _heading.text = "Couldn’t open Files"
    _detail.text = message
    _actions.show()
    _fallback.visible = _can_embed()
    _layout()


func _can_embed() -> bool:
    # Godot uses a native dialog in sandboxes even with use_native_dialog off.
    return not (OS.is_sandboxed() and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE))


class SelectionGuard:
    extends Node

    # FileDialog still handles Delete when deleting_enabled is off. Consume
    # that shortcut after its text fields have had a chance to edit normally.
    func _shortcut_input(event: InputEvent) -> void:
        if event.is_action("ui_filedialog_delete"): get_viewport().set_input_as_handled()


func _local_menu(menu: PopupMenu) -> void:
    # Godot 4.8 appends host file-manager actions after the first separator.
    for index in menu.item_count:
        if menu.is_item_separator(index):
            menu.item_count = index
            return
    menu.clear()


func _embedded() -> void:
    if _closing or _pending or _box or not _can_embed(): return
    var host: Node = self
    var container: SubViewportContainer
    if not get_viewport().gui_embed_subwindows:
        # Never change how the main viewport embeds the player's other windows.
        container = SubViewportContainer.new()
        container.stretch = true
        container.mouse_filter = Control.MOUSE_FILTER_STOP
        add_child(container)
        U.fill(container)
        var viewport := SubViewport.new()
        viewport.disable_3d = true
        viewport.transparent_bg = true
        viewport.gui_embed_subwindows = true
        viewport.size = Vector2i(get_viewport().get_visible_rect().size)
        container.add_child(viewport)
        host = viewport
    var box := FileDialog.new()
    box.hide()
    box.theme = U.dialog_theme()
    box.use_native_dialog = false
    box.force_native = false
    box.access = FileDialog.ACCESS_FILESYSTEM
    box.file_mode = _action
    # Embedded FileDialog only matches globs. A MIME-only group would
    # hide every file, so leave All Files available for those requests.
    var patterns := PackedStringArray()
    for entry: String in _request.filters:
        if not entry.get_slice(";",0).strip_edges().is_empty(): patterns.append(entry)
    box.filters = patterns
    box.deleting_enabled = false
    box.add_child(SelectionGuard.new())
    for child in box.get_children(true):
        if child is PopupMenu: child.about_to_popup.connect(_local_menu.bind(child))
    box.current_dir = _request.folder
    if _request.name: box.current_file = _request.name
    box.title = _caption + " · " + _request.title if _portal else _request.title
    box.show_hidden_files = true
    box.transient = true
    box.exclusive = true
    host.add_child(box)
    if box.use_native_dialog or box.force_native or not box.is_embedded():
        if container: container.queue_free()
        else: box.queue_free()
        _fallback.hide()
        _detail.text = "The in-game chooser is unavailable. Try reopening Files or cancel."
        return
    _box = box
    _frame.hide()
    if _action == FileDialog.FILE_MODE_OPEN_FILES: box.files_selected.connect(_finish)
    elif _action == FileDialog.FILE_MODE_OPEN_DIR: box.dir_selected.connect(_single)
    else: box.file_selected.connect(_single)
    box.canceled.connect(cancel)
    box.close_requested.connect(cancel)
    box.popup_centered_ratio(.75)


func _single(path: String) -> void:
    _finish(PackedStringArray([path]))


func cancel() -> void:
    _finish(PackedStringArray())


func _finish(paths: PackedStringArray, current_filter := -1) -> void:
    if _closing: return
    _closing = true
    # Keep the modal guard up until the originating input dispatch has ended.
    _deliver.call_deferred(paths,current_filter)


func _deliver(paths: PackedStringArray, current_filter: int) -> void:
    if not visible or _game.file_picker != self: return
    var owner := _portal
    _portal = {}
    var valid := owner.is_empty() or _present(_game,owner)
    shutdown()
    if owner: _reply(_game,owner,"ok" if valid and paths else "cancelled",paths,current_filter)
    if not valid: return
    if is_instance_valid(_return_control) and _return_control.is_visible_in_tree():
        _return_control.grab_focus()
    if _return_token:
        # The regular seat checks the exact client token, including slot reuse.
        _game.monitors._return_token = _return_token
        if _foreground: _game.monitors._focus_in()
    if paths and _callback.is_valid():
        if _action == FileDialog.FILE_MODE_OPEN_FILES: _callback.call(paths)
        else: _callback.call(paths[0])


func shutdown() -> void:
    _closing = true
    _stop()
    if _portal:
        _reply(_game,_portal,"cancelled")
        _portal = {}
    if _box: _box.hide()
    hide()
    if _game.file_picker == self: _game.file_picker = null
    queue_free()


func _exit_tree() -> void:
    if _pending: _feeds._call("picker_cancel",SLOT)
