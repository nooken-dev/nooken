extends CanvasLayer
## One private portal request at a time. The compositor streams a chosen app
## directly. Only an explicit whole-game grant reads the Godot viewport.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Files = preload("res://desktop/file_picker.gd")
const SCREEN := 1
const WINDOW := 2
const FRAME_USEC := 41667 # At most 24 fps, even on a high refresh rate desktop.

var choosing := false
var sharing := false
var _game
var _owner := {}
var _shade: Panel
var _buttons: Array[Button] = []
var _confirm: Button
var _selected: Button
var _indicator: PanelContainer
var _stop: Button
var _next_frame := 0


static func portal(game, request: Dictionary) -> void:
    var current = game.share_picker
    if is_instance_valid(current) and current.owns(request):
        if request.get("cancelled",false): current.shutdown(false)
        return
    if request.get("cancelled",false): return
    var owner := {"slot":int(request.slot),"token":str(request.token),"id":int(request.id)}
    # Chrome transfers its preview to a stream with a fresh request id.
    # Only the bridge can mark a verified, same-source handoff as restored.
    var restored: bool = request.get("restored",false)
    var types := int(request.get("types",0)) & (SCREEN | WINDOW)
    if OS.get_name() != "Linux" or (not restored and not types) or not owner.token or is_instance_valid(current) \
            or game._choosing_file() or game.feeds.active != owner.slot or not Files._present(game,owner):
        if restored: _stop_stream(game,owner)
        else: Files._reply(game,owner,"cancelled")
        return
    var picker := new()
    game.share_picker = picker
    game.companions.dialog_parent(owner.slot).add_child(picker)
    picker.name = "SharePicker"
    picker.layer = 72
    picker._game = game
    picker._owner = owner
    if restored: picker._restore(int(request.source_type),str(request.source))
    else: picker._open(game,owner,types)


static func _stop_stream(game, owner: Dictionary) -> void:
    game.feeds._call("share_stop",owner.slot,JSON.stringify({"token":owner.token,"id":owner.id}))


func owns(request: Dictionary) -> bool:
    return request.get("token") == _owner.token and int(request.get("id",-1)) == _owner.id \
        and int(request.get("slot",-1)) == _owner.slot


func _window(slot: int) -> Dictionary:
    var info: Dictionary = _game.feeds.info(slot)
    if not info.get("token") or info.token == _owner.token or info.get("state") != "live" \
            or info.get("suspended",false) or info.get("minimized",false): return {}
    return info


func _restore(type: int, token: String) -> void:
    if type == SCREEN and token == "" and _game.feeds.native.has_method("desktop_share_frame"):
        _show_stream(true,L10n.text("Puffin Bay"))
        return
    if type == WINDOW and token:
        for slot: int in _game.feeds.clients:
            var info := _window(slot)
            if info.get("token") == token:
                _show_stream(false,Apps.name_of(info))
                return
    _stop_stream(_game,_owner)
    shutdown(false)


func _open(game, owner: Dictionary, types: int) -> void:
    choosing = true
    # Reuse the modal guard checked by keyboard shortcuts, native popups and
    # agent controls. Release it when consent ends, even if the stream stays up.
    _shade = U.panel(self,&"desktop.sharing_shade",0)
    game.file_picker = _shade
    U.fill(_shade)
    _shade.theme = U.theme()
    _shade.mouse_filter = Control.MOUSE_FILTER_STOP
    _shade.mouse_force_pass_scroll_events = false
    _shade.gui_input.connect(_outside)
    var focus := get_viewport().gui_get_focus_owner()
    if focus: focus.release_focus()
    game.monitors._blur()
    game.monitors.workspace.keys.reset()

    var center := U.center(_shade)
    U.fill(center,U.XL)
    var frame := U.sheet(center,U.PAPER,U.R_GROUP,U.XL,U.XL)
    frame.custom_minimum_size.x = 506
    frame.mouse_filter = Control.MOUSE_FILTER_STOP
    frame.mouse_force_pass_scroll_events = false
    var body := U.col(frame,U.MD)
    var heading := U.row(body,U.GAP)
    U.glyph(heading,"laptop",U.ICON,U.PINE)
    U.txt(heading,L10n.text("Choose what to share"),U.HEADING,U.INK,U.HEAVY)
    var requester := Apps.name_of(game.feeds.info(owner.slot))
    U.wrap(U.txt(body,L10n.text("%s can only see what you choose in Puffin Bay. Your computer’s desktop stays private.") % requester,U.SMALL,U.SOFT,U.REGULAR))
    if types & SCREEN:
        _choice(body,-1,L10n.text("Entire Puffin Bay screen"),L10n.text("Includes notifications and every app you switch to."))
    if types & WINDOW:
        _window_choices(body,frame,center)
    var actions := U.row(body,U.GAP,BoxContainer.ALIGNMENT_END)
    _register(U.button(actions,L10n.text("Cancel"),shutdown,U.FOG,U.INK,"",U.TOOL),"CancelShare")
    _confirm = U.button(actions,L10n.text("Share"),_approve,U.PINE,U.WHITE,"check",U.TOOL)
    _register(_confirm,"ConfirmShare")
    _confirm.disabled = true
    _buttons[0].grab_focus()


func _window_choices(body: VBoxContainer, frame: PanelContainer, center: CenterContainer) -> void:
    var windows := {}
    for slot: int in _game.feeds.clients:
        var info := _window(slot)
        if not info.is_empty(): windows[slot] = info
    var group := U.col(body,U.SM)
    U.txt(group,L10n.text("App windows"),U.SMALL,U.PINE,U.HEAVY)
    if windows.is_empty():
        U.txt(group,L10n.text("No other windows are open."),U.SMALL,U.SOFT,U.REGULAR)
        return

    var scroll := U.scroll(group)
    scroll.name = "ShareWindowList"
    var gutter := U.pad(scroll,U.XS,0)
    U.stretch(gutter)
    var list := U.col(gutter,U.SNUG)
    for slot: int in windows:
        var info: Dictionary = windows[slot]
        var caption := Apps.caption(info).strip_escapes().strip_edges().left(140)
        _choice(list,slot,Apps.name_of(info),caption,info)

    var fit := func():
        # Grow with the measured rows and keep the consent actions in view.
        var chrome := frame.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
        var available := maxf(0.,floorf(center.size.y - chrome))
        scroll.custom_minimum_size.y = minf(ceilf(gutter.get_combined_minimum_size().y),available)
    center.resized.connect(fit,CONNECT_DEFERRED)
    frame.minimum_size_changed.connect(fit,CONNECT_DEFERRED)
    gutter.minimum_size_changed.connect(fit,CONNECT_DEFERRED)
    fit.call_deferred()


func _register(button: Button, id: String) -> void:
    button.name = id
    button.focus_mode = Control.FOCUS_ALL
    button.add_theme_stylebox_override("focus",U.plate(U.CLEAR,U.R_CONTROL,0,0,0,U.TEAL,U.FOCUS))
    _buttons.append(button)


func _choice(parent: Control, slot: int, title: String, detail: String, info := {}) -> void:
    var button := U.button(parent,"",Callable(),U.WHITE,U.PINE,"",U.ROW_SM,0,U.R_CONTROL)
    _register(button,"ShareScreen" if slot < 0 else "ShareWindow"+str(slot))
    button.set_meta("slot",slot)
    button.set_meta("token",info.get("token",""))
    button.set_meta("label",title)
    var headline := title
    var subtitle := detail
    if slot >= 0 and detail:
        headline = detail
        subtitle = title
    button.accessibility_name = headline + (". " + subtitle if subtitle else "")
    if slot >= 0: button.tooltip_text = button.accessibility_name
    button.toggle_mode = true
    button.add_theme_stylebox_override("pressed",U.plate(U.MINT,U.R_CONTROL,0,0,0,U.PINE,U.FOCUS))
    button.add_theme_stylebox_override("hover_pressed",button.get_theme_stylebox("pressed"))
    var row := U.row(U.fill(U.pad(button,U.MD,U.XS)))
    if slot < 0: U.glyph(row,"laptop",U.ICON_LG,U.PINE)
    else: U.texture(row,_game.ui.badge(Apps.choice(info.kind)[2]),U.ICON_LG)
    var words := U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(words)
    U.trim(U.txt(words,headline,U.SMALL,U.INK,U.HEAVY))
    if subtitle: U.trim(U.txt(words,subtitle,U.CAPTION,U.SOFT,U.REGULAR))
    var check := U.glyph(row,"check",U.ICON_MD,U.PINE)
    check.visible = false
    button.toggled.connect(check.set_visible)
    button.pressed.connect(_select.bind(button))


func _select(button: Button) -> void:
    if _selected and button != _selected: _selected.button_pressed = false
    _selected = button
    button.button_pressed = true
    _confirm.disabled = false


func _outside(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
        _shade.accept_event()
        shutdown()


func _input(event: InputEvent) -> void:
    if not choosing or not event is InputEventKey: return
    get_viewport().set_input_as_handled()
    if not event.pressed or event.echo: return
    var key: int = event.keycode if event.keycode else event.physical_keycode
    if key == KEY_ESCAPE:
        shutdown()
        return
    var focused := get_viewport().gui_get_focus_owner()
    var index := _buttons.find(focused)
    if key in [KEY_TAB,KEY_LEFT,KEY_UP,KEY_RIGHT,KEY_DOWN]:
        var step := -1 if event.shift_pressed or key in [KEY_LEFT,KEY_UP] else 1
        index = posmod(index + step,_buttons.size())
        if _buttons[index].disabled: index = posmod(index + step,_buttons.size())
        _buttons[index].grab_focus()
    elif key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and index >= 0 and not _buttons[index].disabled:
        _buttons[index].pressed.emit()


func _approve() -> void:
    if not choosing or not _selected: return
    var feeds = _game.feeds
    feeds.refresh()
    if not (get_window().has_focus() or _game.force_input) or feeds.active not in [-1,_owner.slot] \
            or not Files._present(_game,_owner) or _game.file_picker != _shade:
        shutdown()
        return
    var slot: int = _selected.get_meta("slot")
    var token: String = _selected.get_meta("token")
    var size := get_window().size
    if slot >= 0:
        var info := _window(slot)
        if not info or info.token != token:
            shutdown()
            _game.toast(L10n.text("That window is no longer available."),"laptop")
            return
        size = Vector2i(info.width,info.height)
    if size.x < 2 or size.y < 2 or (slot < 0 and not feeds.native.has_method("desktop_share_frame")):
        shutdown()
        _game.toast(L10n.text("Screen sharing is unavailable."),"laptop")
        return
    var fit := minf(1.,minf(1920. / size.x,1080. / size.y))
    var reply := {"token":_owner.token,"id":_owner.id,"status":"ok","source":token,
        "source_type":WINDOW if slot >= 0 else SCREEN,
        "width":maxi(2,floori(size.x * fit) & ~1),"height":maxi(2,floori(size.y * fit) & ~1)}
    var result: Dictionary = feeds._call("portal_reply",_owner.slot,JSON.stringify(reply))
    if not result.get("sent",false):
        shutdown()
        _game.toast(L10n.text("Couldn’t start sharing. Try again."),"laptop")
        return
    var label: String = L10n.text("Puffin Bay") if slot < 0 else _selected.get_meta("label")
    _dismiss()
    _show_stream(slot < 0,label)


func _show_stream(screen: bool, label: String) -> void:
    if get_parent() != _game: reparent(_game, false)
    sharing = true
    _indicator = U.sheet(self,U.NIGHT,U.R_CARD,U.SNUG,U.XS)
    _indicator.name = "SharingIndicator"
    _indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var row := U.row(_indicator,U.SM)
    U.gap(row,U.XXS)
    U.glyph(row,"laptop",U.ICON_MD,U.MINT)
    U.txt(row,L10n.text("Sharing ") + label.left(24),U.CAPTION,U.WHITE)
    _stop = U.button(row,L10n.text("Stop sharing"),shutdown,&"desktop.sharing_stop",U.WHITE,"stop",U.DENSE)
    _stop.name = "StopSharing"
    _stop.focus_mode = Control.FOCUS_NONE
    _place_indicator()
    if screen: RenderingServer.frame_post_draw.connect(_capture)


func _place_indicator() -> void:
    var extent := _indicator.get_combined_minimum_size()
    _indicator.size = extent
    _indicator.position = _game.ui.sharing_indicator_position(extent)


func routes_pointer(event: InputEvent) -> bool:
    if not sharing or not event is InputEventMouse or _game.monitors._held: return false
    if not _stop.button_pressed and not _stop.get_global_rect().has_point(event.position): return false
    _game.feeds.cursor.leave()
    return true


func _capture() -> void:
    var now := Time.get_ticks_usec()
    if not sharing or now < _next_frame: return
    _next_frame = now + FRAME_USEC
    if not _game.feeds.native.desktop_share_ready(_owner.token,_owner.id): return
    var image := get_viewport().get_texture().get_image()
    if not image or image.is_empty(): return
    if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
    if not _game.feeds.native.desktop_share_frame(_owner.token,_owner.id,image.get_width(),image.get_height(),image.get_data()):
        shutdown()


func _process(_delta: float) -> void:
    if choosing and not Files._present(_game,_owner):
        shutdown()
    elif sharing:
        var info: Dictionary = _game.feeds.info(_owner.slot)
        if info.get("token") != _owner.token or info.get("state") in ["closed","error"]:
            shutdown()
        else:
            _place_indicator()


func _dismiss() -> void:
    choosing = false
    _shade.hide()
    _shade.queue_free()
    if _game.file_picker == _shade: _game.file_picker = null
    _buttons.clear()
    _selected = null
    if _game.feeds.active in [-1,_owner.slot] and Files._present(_game,_owner):
        _game.monitors._return_token = _owner.token
        if get_window().has_focus() or _game.force_input: _game.monitors._focus_in()


func shutdown(notify := true) -> void:
    if _game.share_picker != self: return
    _game.share_picker = null
    if choosing:
        if notify: Files._reply(_game,_owner,"cancelled")
        _dismiss()
    if sharing:
        sharing = false
        if RenderingServer.frame_post_draw.is_connected(_capture):
            RenderingServer.frame_post_draw.disconnect(_capture)
        if notify: _stop_stream(_game,_owner)
    hide()
    queue_free()
