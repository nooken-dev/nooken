extends RefCounted
## The host may own Super combinations. Inside WSLg Ctrl + left Alt is
## an additional prefix. Never treat right Alt / AltGr text as a command.
const Config := preload("res://config/game_config.gd")
const DIR := {KEY_LEFT:Vector2.LEFT, KEY_RIGHT:Vector2.RIGHT, KEY_UP:Vector2.UP, KEY_DOWN:Vector2.DOWN}
const ALIAS := "desktop_ctrl_alt"
const Apps = preload("res://desktop/linux_apps.gd")
const Bindings = preload("res://desktop/keybindings.gd")
var bindings: Bindings
var space
var desk
var game
var _claimed := {}
var _left_alt := false
var _right_alt := false
var _mouse := 0


func setup(manager) -> void:
    space = manager
    desk = space.desk
    game = desk.app
    if OS.get_name() == "Linux" and OS.get_environment("PUFFIN_WSLG") != "1" and not OS.has_environment("WSL_DISTRO_NAME"):
        bindings = Bindings.new()
        bindings.setup(game.db)
    Config.watch(space,["input","input.shortcuts"],_reload_config)


func set_work_corners(enabled: bool) -> void:
    if not bindings or bindings.work_corners_enabled == enabled: return
    bindings.work_corners_enabled = enabled
    _reload_config()


func _reload_config() -> void:
    if bindings and not bindings.reload_defaults(): return
    if not game.initialized: return
    space.dock._last = ""
    space.refresh_dock()
    desk.flat.refresh_keys()
    for view in space.views.values(): view.refresh_keys()
    game.ui.shortcuts.rebuild()
    game.ui.refresh_keys()
    var editor = space.palette.editor
    if editor: editor.config_changed()


func hint(id: String, fallback: String) -> String:
    if bindings: return bindings.hint(id)
    return fallback if space.app_keys.stock_action_enabled(id) else ""


func prefix_hint(id: String, key: String, alias := "") -> String:
    if alternate(): return "Ctrl + Alt + " + (alias if alias else key)
    return hint(id,"Super + " + key)


func alternate() -> bool:
    if bindings: return false
    var choice := _alias_setting()
    if choice != "auto": return choice == "on"
    return game.db.settings.get(ALIAS,OS.get_environment("PUFFIN_WSLG")=="1" or OS.get_name()=="Windows")


func _alias_setting() -> String:
    return Config.text("input","ctrl_alt_alias","auto",["auto","on","off"])


func toggle_alternate() -> void:
    if _alias_setting() != "auto": return
    game.db.settings[ALIAS] = not alternate()
    game.db.remember()


func reset() -> void:
    _claimed.clear()
    _right_alt = false
    _left_alt = false
    _mouse = 0


func _busy() -> bool:
    return desk._held or desk.flat._drag or desk.flat._button_down or space._split or space._niri_drag \
        or desk.spatial.busy() or game.carry.source or game.moving_view


func _prefix(event: InputEventWithModifiers) -> bool:
    return event.meta_pressed or (alternate() and event.ctrl_pressed and event.alt_pressed and not _right_alt)


func window_modifier(event: InputEventWithModifiers) -> bool:
    if bindings: return not _right_alt and (bindings.translate(event.get_modifiers_mask()) & KEY_MASK_META) != 0
    return _prefix(event)


func resize_drag(event: InputEventMouseButton) -> bool:
    if bindings: return not _right_alt and bindings.lookup(event) == "size"
    return event.button_index == MOUSE_BUTTON_RIGHT and _prefix(event)


func track_alt(event: InputEventKey) -> void:
    var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
    if physical != KEY_ALT: return
    if event.location == KEY_LOCATION_RIGHT: _right_alt = event.pressed
    else: _left_alt = event.pressed


func _swallow(event: InputEventKey, code: int) -> bool:
    if not event.echo: _claimed[code] = true
    return true


func handle(event: InputEvent) -> bool:
    if event is InputEventMouseButton: return _pointer(event)
    if not event is InputEventKey: return false
    var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
    var key: int = event.keycode if event.keycode else physical
    track_alt(event)
    # The press may have opened a panel or switched the keyboard seat. Its
    # release must never reach the new app, even after releasing Super first.
    if not event.pressed:
        if _claimed.erase(physical): return true
        return false
    if event.echo and _claimed.has(physical) and physical >= KEY_A and physical <= KEY_Z:
        return true
    # The dock can hold GUI focus while the hosted app still owns the keyboard seat.
    if space.dock.location_context_key(event):
        return _swallow(event,physical)
    if game.mode == space.app_keys.PAGE and space.app_keys.record(event):
        return _swallow(event,physical)
    if not event.echo and _launch_assigned(event):
        return _swallow(event,physical)
    if not bindings and (not game.mode or game.mode == "quick_find") and not altgr(event):
        var desktop_only: bool = game.mode == "quick_find" or desk.is_focused()
        var text_focus = game.get_viewport().gui_get_focus_owner()
        if not (text_focus is LineEdit or text_focus is TextEdit) and space.app_keys.stock_claimed(event,desktop_only):
            return _swallow(event,physical)
    if physical == KEY_ESCAPE:
        if event.echo and _claimed.has(physical): return true
        if not event.echo and not event.get_modifiers_mask() and not game.mode and desk.cancel_workspace_input():
            return _swallow(event,physical)
    if bindings:
        if _native(event,physical): return _swallow(event,physical)
        return false
    if event.echo and _claimed.has(physical):
        if not _prefix(event) or physical not in [KEY_MINUS,KEY_EQUAL,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]: return true
    if game.busy: return false
    if not event.shift_pressed and not altgr(event):
        var find: bool = key==KEY_K and event.ctrl_pressed and event.alt_pressed and not event.meta_pressed
        var launcher: bool = key==KEY_SPACE and _prefix(event) and not (event.ctrl_pressed and event.meta_pressed)
        if (find or launcher) and not _busy():
            if not event.echo:
                if launcher and event.meta_pressed and event.alt_pressed: game.open("app_library")
                else: game.modules.quick_find.toggle()
            return _swallow(event,physical)
    if game.mode:
        if (game.mode=="quick_find" and key==KEY_A and event.ctrl_pressed and event.alt_pressed
                and not event.meta_pressed and not event.shift_pressed and not altgr(event)):
            if not event.echo: game.open("app_library",{"owner":game.modules.quick_find.launch_desk})
            return _swallow(event,physical)
        if game.mode=="quick_find" and _prefix(event) and not altgr(event) and not event.echo:
            var alias: bool = not event.meta_pressed
            if _in_launcher(key,event.shift_pressed,event.alt_pressed and not alias,event.ctrl_pressed and not alias,alias):
                return _swallow(event,physical)
        return false
    if physical == KEY_META or event.meta_pressed and physical in [KEY_SHIFT,KEY_CTRL,KEY_ALT]:
        return _swallow(event,physical)
    if space.palette.visible:
        if space.palette.key(event): return _swallow(event,physical)
        if not _prefix(event): return false
    elif event.ctrl_pressed and not event.meta_pressed and not altgr(event):
        if key == KEY_F8 and not event.alt_pressed:
            if not event.echo: desk.cycle_app(-1 if event.shift_pressed else 1)
            return _swallow(event,physical)
        if event.alt_pressed and not event.shift_pressed and key==KEY_A:
            if not event.echo: game.open("app_library")
            return _swallow(event,physical)
    if _busy() or desk.mode in [desk.Mode.PICK,desk.Mode.EDIT]:
        # Do not leak the unmodified letter into a native text selection
        # while a drag prevents us from handling its desktop command.
        return _swallow(event,physical) if event.meta_pressed and desk.mode==desk.Mode.USE else false
    var owner = game.get_viewport().gui_get_focus_owner()
    if not space.palette.visible and (owner is LineEdit or owner is TextEdit): return false
    if key == KEY_TAB and event.alt_pressed and not event.meta_pressed and not event.ctrl_pressed and not _right_alt:
        if not space.palette.visible and space.pages.members():
            if not event.echo: desk.cycle_app(-1 if event.shift_pressed else 1)
            return _swallow(event,physical)
        return false
    var alias: bool = not event.meta_pressed and event.ctrl_pressed and event.alt_pressed
    if not _prefix(event): return false
    if alias and not _left_alt and event.unicode >= 32 and physical != KEY_SPACE: return false
    # The two physical keys after 0 retain their function on non-US layouts.
    if physical in [KEY_MINUS,KEY_EQUAL] or (physical >= KEY_0 and physical <= KEY_9): key = physical
    if not alias and not space.palette.visible and desk.mode==desk.Mode.USE and key in [KEY_A,KEY_C,KEY_V,KEY_X] \
            and not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed:
        if not event.echo: _edit_key(key)
        return _swallow(event,physical)
    if _action(key,event.shift_pressed,event.alt_pressed and not alias,event.ctrl_pressed and not alias,alias,event.echo):
        return _swallow(event,physical)
    # Super belongs to the desktop. Never type an unbound chord as an
    # ordinary character just because we consumed its modifier.
    return _swallow(event,physical) if event.meta_pressed else false


func _launch_assigned(event: InputEventKey) -> bool:
    if not space.app_keys.event_code(event) or altgr(event) or _busy() or game.busy: return false
    var focus = game.get_viewport().gui_get_focus_owner()
    if focus is LineEdit or focus is TextEdit: return false
    if game.mode or desk.mode == desk.Mode.PICK:
        if not focus or not focus.has_meta("app_id"): return false
    else:
        if space.palette.visible or is_instance_valid(space.dock.menu) or desk.mode == desk.Mode.EDIT or game.ui.teaching(): return false
        if (desk.app_has_keyboard() or desk._pending_focus) and not _prefix(event): return false
    var kind: String = space.app_keys.app_for(event)
    if not kind: return false
    if game.mode == "app_library":
        game.modules.app_library._open(kind)
        return true
    if desk.mode == desk.Mode.PICK:
        return space.launch(kind,space.computer,true,desk.selected)
    return space.launch(kind,space.launch_owner() if game.mode or not space.showing else space.computer)


func _native(event: InputEventKey, physical: int) -> bool:
    var palette = space.palette
    if palette.visible and palette.editor and palette.editor.recording():
        palette.editor.record(event)
        return true
    if event.echo and _claimed.has(physical) and (game.mode or palette.visible): return true
    if altgr(event) or (_right_alt and event.alt_pressed): return false
    var id := bindings.lookup(event)
    if id and bindings.rows[id].scope == "game" and desk.app_has_keyboard(): return false
    var repeat := event.echo
    var owner = game.get_viewport().gui_get_focus_owner()
    var typing := owner is LineEdit or owner is TextEdit
    if typing and not (event.meta_pressed or event.alt_pressed or event.ctrl_pressed) and event.keycode < KEY_SPECIAL:
        return false
    if id == "lock":
        if not repeat: game.modules.options.system.request("controls",{"action":"lock"},_locked)
        return true
    if id in ["launcher","quick_find"]:
        if not repeat and not _busy(): game.modules.quick_find.toggle()
        return true
    if game.mode:
        if id == "keys":
            if not repeat: game.modules.options._edit_keys()
            return true
        if id in ["fullscreen","desktop_fullscreen"] and game.mode != "browser":
            if not repeat: game.modules.options._toggle("fullscreen")
            return true
        if game.mode=="quick_find" and id in ["app_library","all_apps"]:
            if not repeat: game.open("app_library",{"owner":game.modules.quick_find.launch_desk})
            return true
        if game.mode=="quick_find" and id and bindings.rows[id].scope == "desktop" and not repeat:
            var code: int = bindings.rows[id].code
            return _in_launcher(code & KEY_CODE_MASK,bool(code & KEY_MASK_SHIFT),bool(code & KEY_MASK_ALT),bool(code & KEY_MASK_CTRL),false)
        return false
    if physical == KEY_META or event.meta_pressed and physical in [KEY_SHIFT,KEY_CTRL,KEY_ALT]: return true
    if palette.visible:
        # The search field owns ordinary typing, even if a letter was bound.
        if palette.key(event): return true
        if not event.get_modifiers_mask() and event.unicode >= 32: return false
        if not id: return event.meta_pressed
    if _busy() or desk.mode in [desk.Mode.PICK,desk.Mode.EDIT]:
        return event.meta_pressed and desk.mode == desk.Mode.USE
    if not palette.visible and typing: return false
    if not id: return event.meta_pressed or (repeat and _claimed.has(physical))
    var row: Dictionary = bindings.rows[id]
    if row.scope not in ["desktop","game"]: return event.meta_pressed and desk.mode == desk.Mode.USE
    var code: int = row.code
    var key := code & KEY_CODE_MASK
    if repeat and (not _claimed.has(physical) or key not in [KEY_MINUS,KEY_EQUAL,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]): return true
    if id in ["keys","app_library","all_apps"]:
        if id in ["app_library","all_apps"]: game.open("app_library")
        elif palette.visible: palette.dismiss()
        else: palette.open()
        return true
    if palette.visible: return event.meta_pressed
    if not palette.visible:
        match id:
            "cycle","reverse","next","prev":
                if space.pages.members(): desk.cycle_app(-1 if id in ["reverse","prev"] else 1)
                return true
            "select_all","copy","cut","paste":
                if desk.mode == desk.Mode.USE: _edit_key(key)
                return true
            "screens","desktop_screens": game.open_desktop()
            "stats","desktop_stats": game.feeds.toggle_stats()
            "fullscreen","desktop_fullscreen": game.modules.options._toggle("fullscreen")
            "back":
                if desk.mode != desk.Mode.USE: return false
                desk.back_from_app()
            "escape":
                if not desk.app_has_keyboard(): return false
                _send_app_key(desk.selected,KEY_ESCAPE)
            "wifi","bluetooth": game.open("connections",{"radio":id})
            "sound","power","clock": game.open("system_panel",{"tab":id})
            "system_panel","settings": game.open(id)
            "capture":
                if not game.pages.has("camera"): return false
                game.open("camera")
            _:
                if not id.begins_with("project"): return _dispatch(code,repeat) or event.meta_pressed
                var corners = game.work_corners()
                if not corners: return false
                corners.activate_index(key-KEY_1,true)
        return true
    return _dispatch(code,repeat) or event.meta_pressed


func _locked(reply: Dictionary) -> void:
    if not reply.get("success",false): game.toast(reply.get("error","Could not lock this computer."),"lock")


func _dispatch(code: int, repeat: bool) -> bool:
    return _action(code & KEY_CODE_MASK,bool(code & KEY_MASK_SHIFT),bool(code & KEY_MASK_ALT),
        bool(code & KEY_MASK_CTRL),false,repeat)


func _in_launcher(key: int, shift: bool, alt: bool, ctrl: bool, alias: bool) -> bool:
    if not shift and not alt and not ctrl and (key==KEY_SLASH if alias else key==KEY_K):
        game.modules.quick_find._keys()
        return true
    if not game.modules.quick_find.query.text.is_empty(): return false
    if key==KEY_P and not ctrl and not alt and not shift:
        game.modules.quick_find.follow_focus()
        return true
    if key in [KEY_ENTER,KEY_KP_ENTER] or shift and key in [KEY_A,KEY_B,KEY_F,KEY_N,KEY_Q]:
        return not alt and _start_app(key,shift,ctrl)
    if not alt and (key==KEY_TAB or key>=KEY_0 and key<=KEY_9):
        return _action(key,shift,alt,ctrl,alias,false)
    return false


func island_event(event: InputEventKey) -> InputEventKey:
    if not event.pressed or not bindings or altgr(event): return event
    if game.carry.source: return event
    var mode: String = game.mode
    if event.keycode == KEY_ESCAPE and not event.get_modifiers_mask(): return event
    if desk.is_focused(): return event
    var owner = game.get_viewport().gui_get_focus_owner()
    if owner is LineEdit or owner is TextEdit: return event
    var id := bindings.lookup(event)
    if id in ["phone", "camera"] and not game.pages.has(id): return event if mode else null
    if mode in ["bag","album","storage","computer","build"]:
        if id == "paste_note": return bindings.canonical(id,event)
        if event.keycode == KEY_V and event.get_modifiers_mask() == KEY_MASK_CTRL and mode != "build": return null
    if mode == "build":
        var build := bindings.lookup(event,true)
        if build: return bindings.canonical(build,event)
        if id != "phone": return null
    elif mode:
        if id == "phone" or id == mode and mode in ["watch","bag"]: return bindings.canonical(id,event)
        if event.keycode == KEY_TAB or (mode=="bag" and event.keycode == KEY_I) or (mode=="watch" and event.keycode==KEY_H):
            if mode in ["phone","bag","watch"]: return null
        return event
    if id and bindings.rows[id].scope == "island": return bindings.canonical(id,event)
    return null


func _action(key: int, shift: bool, alt: bool, ctrl: bool, alias: bool, repeat: bool) -> bool:
    var page = space.pages
    if key >= KEY_0 and key <= KEY_9 and not ctrl and (not alt or shift):
        if not repeat: page.go(10 if key == KEY_0 else key-KEY_0,shift,not alt)
        return true
    if key == KEY_TAB and not alt:
        if not repeat:
            if ctrl: page.previous()
            else: page.cycle(-1 if shift else 1)
        return true
    if key in DIR and not alt and not ctrl:
        if not repeat or shift:
            if not space.showing:
                if not shift: _focus_from_world(DIR[key])
                elif desk.mode==desk.Mode.USE and desk.wearing_visor(): desk.spatial.nudge(desk.selected,DIR[key])
            elif not shift and key in [KEY_LEFT,KEY_RIGHT]:
                if page.members(): desk.cycle_app(-1 if key==KEY_LEFT else 1)
            else:
                space.tiles.direction(DIR[key],shift)
        return true
    if key in [KEY_MINUS,KEY_EQUAL,KEY_PLUS]:
        if space.showing:
            var amount := 25. if alt else (300. if ctrl else 100.)
            space.tiles.resize_by(desk.selected,1 if shift else 0,-amount if key == KEY_MINUS else amount)
        return true
    if repeat: return false
    if key == KEY_ESCAPE and shift and not ctrl and not alt and (desk.mode == desk.Mode.USE or space.showing):
        desk.back_from_app()
        return true
    if not shift and not ctrl and not alt:
        match key:
            KEY_F8: game.open_desktop()
            KEY_F9: game.feeds.toggle_stats()
            KEY_F11: game.modules.options._toggle("fullscreen")
            _: pass
        if key in [KEY_F8,KEY_F9,KEY_F11]: return true
    if (key == KEY_K and not alias or key == KEY_SLASH and alias) and not shift and not alt and not ctrl:
        space.palette.open()
        return true
    if key == KEY_P and not ctrl and not shift and not alt:
        space.set_focus(not game.work_focus.active)
        return true
    if key == KEY_L and not shift and not ctrl:
        var modes: Array = space.tiles.MODES
        space.set_layout(modes[posmod(modes.find(space.layout_name)+(-1 if alt else 1),modes.size())],false)
        if not space.showing: game.toast(space.layout_name.capitalize()+" layout","split")
        return true
    if not alt and _start_app(key,shift,ctrl): return true
    if not alt and not alias and ctrl and not shift and key==KEY_X:
        game.open("codex_tasks")
        return true
    if shift or desk.mode!=desk.Mode.USE: return false
    var id: int = desk.selected
    if not space.showing:
        if alt or ctrl: return false
        match key:
            KEY_M: space.minimize(id)
            KEY_W,KEY_Q: space.close_app(id)
            KEY_F:
                desk.focus_screen(id)
                space.toggle_fullscreen(id)
            _: return false
        return true
    if key == KEY_F:
        if ctrl: _client_fullscreen(id)
        elif alt: space.zoom(id)
        else: space.toggle_fullscreen(id)
        return true
    if key == KEY_HOME and not ctrl:
        space.tiles.width_memory(id,alt)
        return true
    if alt or ctrl: return false
    match key:
        KEY_J:
            if space.tiles.flip(id) and space.layout_name == "dwindle" and space.tiles.tree.next_axis >= 0:
                var label := "side by side" if space.tiles.tree.next_axis == 0 else "stacked"
                desk.flat.warn("Next window  ·  "+label)
        KEY_T: space.tiles.toggle_float(id)
        KEY_M: space.minimize(id)
        KEY_W,KEY_Q: space.close_app(id)
        _: return false
    return true

func _start_app(key: int, shift: bool, ctrl: bool) -> bool:
    var owner: String = space.launch_owner()
    var kind: String
    if key in [KEY_ENTER,KEY_KP_ENTER]:
        kind = "t3" if ctrl else (space.browser(owner) if shift else "terminal")
    elif shift and (not ctrl or key==KEY_A):
        match key:
            KEY_F:
                open_files()
                return true
            KEY_B: kind = space.browser(owner)
            KEY_N: kind = "editor"
            KEY_Q: kind = "calculator"
            KEY_A: kind = "t3"
            _: return false
    else: return false
    space.launch(kind,owner,kind not in ["t3","chrome","firefox"])
    return true


func _edit_key(code: int) -> void:
    var id: int = desk.selected
    if desk.feeds.active!=id: return
    var terminal: bool = desk.feeds.info(id).get("kind","") in ["terminal","codex","opencode","claude"]
    # Ctrl+C is a process interrupt in a terminal. Its copy and paste
    # chords include Shift, and there is no general terminal cut command.
    if terminal and code in [KEY_A,KEY_X]: return
    var keys := [KEY_CTRL,KEY_SHIFT,code] if terminal else [KEY_CTRL,code]
    var event := InputEventKey.new()
    for down in [true,false]:
        if not down: keys.reverse()
        for key in keys:
            event.pressed = down
            event.keycode = key
            event.physical_keycode = key
            desk.feeds.key(id,event)


func _focus_from_world(step: Vector2) -> void:
    var ids: Array[int] = space.pages.members(false)
    if not ids: ids = space.pages.members()
    if not ids: return
    var current: int = space._front.get(space.computer,-1)
    if current not in ids: current = ids[0]
    if desk.wearing_visor():
        var map := {}
        var camera: Camera3D = game.get_viewport().get_camera_3d()
        for id in ids:
            var screen = desk.screens[id]
            if screen.visible and not camera.is_position_behind(screen.global_position):
                map[id] = Rect2(camera.unproject_position(screen.global_position),Vector2.ONE)
        var next: int = space.tiles.tree.neighbor_in(map,current,step)
        if next >= 0:
            desk.focus_screen(next,desk.mode != desk.Mode.USE or desk.close_up)
            return
    desk.focus_screen(current)


func open_files(owner = null) -> bool:
    var kind := Apps.file_manager()
    if kind: return space.launch(kind,space.launch_owner() if owner==null else owner,true)
    game.open("drawer")
    return game.mode=="drawer"


func _client_fullscreen(id: int) -> void:
    if desk.feeds.active != id: return
    # A modifier already sent to this app must not turn F11 into Ctrl+F11.
    desk._blur()
    desk._keyboard = desk.feeds.focus(id)
    if not desk._keyboard: return
    _send_app_key(id,KEY_F11)


func _send_app_key(id: int, code: Key) -> void:
    var modifiers := [KEY_SHIFT,KEY_CTRL,KEY_ALT,KEY_META].filter(func(mod): return desk._pressed_keys.has(mod))
    var key := InputEventKey.new()
    for mod in modifiers:
        key.keycode = mod
        desk.feeds.key(id,key)
    key.keycode = code
    for down in [true,false]:
        key.pressed = down
        desk.feeds.key(id,key)
    key.pressed = true
    for mod in modifiers:
        key.keycode = mod
        desk.feeds.key(id,key)


func _pointer(event: InputEventMouseButton) -> bool:
    var action := ""
    if bindings:
        if space.palette.visible and space.palette.editor:
            return space.palette.editor.pointer(event)
        if not _right_alt: action = bindings.lookup(event)
    var modified := not action.is_empty() if bindings else _prefix(event)
    if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        var step := -1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1
        var empty_launcher: bool = game.mode=="quick_find" and game.modules.quick_find.query.text.is_empty()
        if modified and not _busy() and (empty_launcher or not game.mode and space.showing):
            if bindings: step = -1 if action == "wheel_prev" else 1
            if event.pressed: space.pages.cycle(step)
            return true
        if space.palette.visible:
            if event.pressed: space.palette.step_selection(step)
            return true
        return false
    if _mouse == event.button_index and not event.pressed:
        _mouse = 0
        # A drag must receive its final release even if Super was lifted.
        return not desk.flat._drag and not space._split
    if not modified or not event.pressed or game.mode or space.palette.visible or _busy(): return false
    if not space.showing or event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]: return false
    var hit: Dictionary = space.hit(event.position)
    if not hit: return false
    _mouse = event.button_index
    if desk.selected != hit.id: desk.focus_screen(hit.id)
    if space.zoomed >= 0: return true
    var point: Vector2 = event.position*space.density()
    var edge := Vector2.ZERO
    if (action == "size" if bindings else event.button_index == MOUSE_BUTTON_RIGHT):
        if space.tiles.is_tile(hit.id):
            space.tiles.begin_size(hit.id,point)
            return true
        if not desk.flat._resize_ok: return true
        var center: Vector2 = desk.flat.bounds.get_center()
        edge = Vector2(-1 if point.x < center.x else 1,-1 if point.y < center.y else 1)
    desk.flat.begin_drag(point,edge,event.button_index)
    return true

func altgr(event: InputEventKey) -> bool:
    return event.alt_pressed and event.ctrl_pressed and (_right_alt or event.unicode >= 32 and not _left_alt and event.keycode != KEY_SPACE)
