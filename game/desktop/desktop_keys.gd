extends RefCounted
## The host may own Super combinations. Inside WSLg Ctrl + left Alt is
## an additional prefix. Never treat right Alt / AltGr text as a command.
const Config := preload("res://config/game_config.gd")
const ALIAS := "desktop_ctrl_alt"
const Apps = preload("res://desktop/linux_apps.gd")
const Bindings = preload("res://desktop/keybindings.gd")
const LayoutPicker := preload("res://desktop/layout_picker.gd")
var bindings: Bindings
var space
var desk
var game
var _commands = ClassDB.instantiate(&"LandsideDesktopCommands")


func setup(manager) -> void:
    space = manager
    desk = space.desk
    game = desk.app
    if OS.get_name() == "Linux" and OS.get_environment("PUFFIN_WSLG") != "1" and not OS.has_environment("WSL_DISTRO_NAME"):
        bindings = Bindings.new()
        bindings.setup(game.db)
    Config.watch(space,["input","input.shortcuts"],_reload_config)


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
    return hint(id,L10n.text("Super + ") + key)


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
    space.dock._last = ""
    space.refresh_dock()


func reset() -> void:
    _commands.reset()


func _busy() -> bool:
    return desk._held or desk.flat._drag or desk.flat._button_down or space._split or space._niri_drag \
        or desk.spatial.busy() or game.carry.source or game.moving_view


func _prefix(event: InputEventWithModifiers) -> bool:
    var alias := event.ctrl_pressed and event.alt_pressed and alternate()
    return _commands.prefix(event.get_modifiers_mask(), alias)


func window_modifier(event: InputEventWithModifiers) -> bool:
    if bindings: return not _commands.right_alt() and (bindings.translate(event.get_modifiers_mask()) & KEY_MASK_META) != 0
    return _prefix(event)


func resize_drag(event: InputEventMouseButton) -> bool:
    if bindings: return not _commands.right_alt() and bindings.lookup(event) == "size"
    return event.button_index == MOUSE_BUTTON_RIGHT and _prefix(event)


func track_alt(event: InputEventKey) -> void:
    var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
    if physical == KEY_ALT: _commands.track_alt(physical, event.location, event.pressed)


func _swallow(event: InputEventKey, code: int) -> bool:
    if not event.echo: _commands.claim(code)
    return true


func handle(event: InputEvent) -> bool:
    if event is InputEventMouseButton: return _pointer(event)
    if not event is InputEventKey: return false
    var physical: int = event.physical_keycode if event.physical_keycode else event.keycode
    var key: int = event.keycode if event.keycode else physical
    track_alt(event)
    # The press may have opened a panel or switched the keyboard seat. Its
    # release must never reach the new app, even after releasing Super first.
    if not event.pressed: return _commands.release(physical)
    if event.echo and _commands.repeated_letter(physical): return true
    # The dock can hold GUI focus while the hosted app still owns the keyboard seat.
    if space.dock.context_key(event):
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
        if event.echo and _commands.claimed(physical): return true
        if not event.echo and not event.get_modifiers_mask() and not game.mode and desk.cancel_workspace_input():
            return _swallow(event,physical)
    if bindings:
        if _native(event,physical): return _swallow(event,physical)
        return false
    if event.echo and _commands.suppress_stock_repeat(physical, _prefix(event)): return true
    if game.busy: return false
    var code: int = key | event.get_modifiers_mask()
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
            if _in_launcher(code, not event.meta_pressed):
                return _swallow(event,physical)
        return false
    if physical == KEY_META or event.meta_pressed and physical in [KEY_SHIFT,KEY_CTRL,KEY_ALT]:
        return _swallow(event,physical)
    if space.palette.visible:
        if space.palette.key(event): return _swallow(event,physical)
        if not _prefix(event): return false
    elif event.ctrl_pressed and not event.meta_pressed and not altgr(event):
        var cycle: Dictionary = _commands.cycle_shortcut(code)
        if cycle:
            if not event.echo: _execute(cycle)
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
    if not _prefix(event) and (not event.alt_pressed or not _commands.switcher(code)): return false
    var command: Dictionary = _commands.stock(code, physical, event.unicode, _context(event))
    if _execute(command, event.echo): return _swallow(event,physical)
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
        return palette.editor.record(event)
    if event.echo and _commands.claimed(physical) and (game.mode or palette.visible): return true
    if altgr(event) or (_commands.right_alt() and event.alt_pressed): return false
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
    if id == "screenshot":
        if not repeat: game.screenshots().start()
        return true
    if id in ["launcher","quick_find"]:
        if not repeat and not _busy(): game.modules.quick_find.toggle()
        return true
    if game.mode:
        if id == "keys":
            if not repeat: game.modules.options._edit_keys()
            return true
        if id in ["fullscreen","desktop_fullscreen"]:
            if not repeat: game.modules.options._toggle("fullscreen")
            return true
        if game.mode=="quick_find" and id in ["app_library","all_apps"]:
            if not repeat: game.open("app_library",{"owner":game.modules.quick_find.launch_desk})
            return true
        if game.mode=="quick_find" and id and bindings.rows[id].scope == "desktop" and not repeat:
            return _in_launcher(bindings.rows[id].code, false)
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
    if not id: return event.meta_pressed or (repeat and _commands.claimed(physical))
    var row: Dictionary = bindings.rows[id]
    if row.scope not in ["desktop","game"]: return event.meta_pressed and desk.mode == desk.Mode.USE
    var code: int = row.code
    if repeat and _commands.suppress_bound_repeat(physical, code): return true
    if id in ["keys","app_library","all_apps"]:
        if id in ["app_library","all_apps"]: game.open("app_library")
        elif palette.visible: palette.dismiss()
        else: palette.open()
        return true
    if palette.visible: return event.meta_pressed
    match id:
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
        _: return _execute(_commands.bound(id, code, _context(event))) or event.meta_pressed
    return true


func _locked(reply: Dictionary) -> void:
    if not reply.get("success",false): game.toast(reply.get("error",L10n.text("Could not lock this computer.")),"lock")


func _context(event: InputEventKey) -> Dictionary:
    return {"showing": space.showing, "using": desk.mode == desk.Mode.USE,
        "palette": space.palette.visible, "repeat": event.echo}


func _in_launcher(code: int, alias: bool) -> bool:
    return _execute(_commands.launcher(code, alias, game.modules.quick_find.query.text.is_empty()))


func island_event(event: InputEventKey) -> InputEventKey:
    if not event.pressed or not bindings or altgr(event): return event
    if game.carry.source: return event
    var mode: String = game.mode
    if event.keycode == KEY_ESCAPE and not event.get_modifiers_mask(): return event
    if desk.is_focused(): return event
    var owner = game.get_viewport().gui_get_focus_owner()
    if owner is LineEdit or owner is TextEdit: return event
    var id := bindings.lookup(event)
    if mode in ["bag","storage","computer","build"]:
        if id == "paste_note": return bindings.canonical(id,event)
        if event.keycode == KEY_V and event.get_modifiers_mask() == KEY_MASK_CTRL and mode != "build": return null
    if mode == "build":
        var build := bindings.lookup(event,true)
        if build: return bindings.canonical(build,event)
        return null
    elif mode:
        if id == mode and mode in ["watch","bag"]: return bindings.canonical(id,event)
        if (mode=="bag" and event.keycode==KEY_I) or (mode=="watch" and event.keycode==KEY_H): return null
        return event
    if id and bindings.rows[id].scope == "island": return bindings.canonical(id,event)
    return null


func _execute(command: Dictionary, repeat := false) -> bool:
    if command.is_empty(): return false
    match command.action:
        "consume": pass
        "page": space.pages.go(command.page, command.moving, command.follow)
        "previous": space.pages.previous()
        "cycle_page": space.pages.cycle(command.step)
        "cycle_app":
            if not command.open and not space.pages.members(): return command.consume
            if not repeat: desk.cycle_app(command.step)
        "focus_world": _focus_from_world(command.step)
        "nudge":
            if desk.wearing_visor(): desk.spatial.nudge(desk.selected, command.step)
        "tile": space.tiles.direction(command.step, command.swap)
        "resize": space.tiles.resize_by(desk.selected, command.axis, command.pixels)
        "back": desk.back_from_app()
        "screens": game.open_desktop()
        "stats": game.feeds.toggle_stats()
        "game_fullscreen": game.modules.options._toggle("fullscreen")
        "shortcuts": space.palette.open()
        "launcher_shortcuts": game.modules.quick_find._keys()
        "follow": game.modules.quick_find.follow_focus()
        "work_focus": space.set_focus(not game.work_focus.active)
        "layout":
            var mode: String = _commands.layout(space.tiles.MODES, space.layout_name, command.step)
            space.set_layout(mode, false)
            if not space.showing: game.toast(L10n.text("%s layout") % LayoutPicker.label(space.layout_name), "split")
        "launch":
            if command.kind == "files":
                open_files()
            else:
                var owner: String = space.launch_owner()
                var kind: String = space.browser(owner) if command.kind == "browser" else command.kind
                space.launch(kind, owner, kind != "t3" and not Apps.browser(kind))
        "edit": _edit_key(command.key)
        "minimize": space.minimize(desk.selected)
        "close": space.close_app(desk.selected)
        "fullscreen":
            var slot: int = desk.selected
            if not space.showing: desk.focus_screen(slot)
            space.toggle_fullscreen(slot)
        "client_fullscreen": _client_fullscreen(desk.selected)
        "maximize": space.zoom(desk.selected)
        "width": space.tiles.width_memory(desk.selected, command.save)
        "flip":
            if space.tiles.flip(desk.selected) and space.layout_name == "dwindle" and space.tiles.tree.next_axis >= 0:
                var label := L10n.text("side by side") if space.tiles.tree.next_axis == 0 else "stacked"
                desk.flat.warn("Next window  ·  "+label)
        "float": space.tiles.toggle_float(desk.selected)
        _: return false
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
    var current: int = _commands.front(ids, space._front.get(space.computer, -1))
    if current < 0: return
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
    if not desk.focus_client(id): return
    _send_app_key(id,KEY_F11)


func _send_app_key(id: int, code: Key) -> void:
    var modifiers := [KEY_SHIFT,KEY_CTRL,KEY_ALT,KEY_META].filter(func(mod): return desk.client_key_down(mod))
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


func resize_corner(view, point: Vector2) -> Vector2:
    return _commands.resize_edge(view.presented_frame(), point)


# Companion windows share the active bindings but own their own pointer grabs.
func pointer_command(event: InputEventMouseButton, companion := false) -> String:
    var action: String = bindings.lookup(event) if bindings and not _commands.right_alt() else ""
    var prefix := not bindings and _prefix(event)
    if companion and (not event.pressed or (not prefix and not action)): return "Ignore"
    return _commands.pointer(event.button_index, event.pressed, action, prefix, {
        "desktop": companion or (not game.mode and space.showing),
        "launcher": not companion and game.mode == "quick_find" and game.modules.quick_find.query.text.is_empty(),
        "busy": (prefix or not action.is_empty()) and _busy(), "palette": space.palette.visible})


func _pointer(event: InputEventMouseButton) -> bool:
    if bindings and space.palette.visible and space.palette.editor: return space.palette.editor.pointer(event)
    var route := pointer_command(event)
    match route:
        "Ignore": return false
        "Release":
            # A drag must receive its final release even if Super was lifted.
            return not desk.flat._drag and not space._split
        "PreviousPage": space.pages.cycle(-1)
        "NextPage": space.pages.cycle(1)
        "PreviousRow": space.palette.step_selection(-1)
        "NextRow": space.palette.step_selection(1)
        "Move", "Resize":
            var hit: Dictionary = space.hit(event.position)
            if not hit: return false
            _commands.capture(event.button_index)
            if desk.selected != hit.id: desk.focus_screen(hit.id)
            if space.zoomed >= 0 and not space.can_restore_drag(hit.id): return true
            var point: Vector2 = event.position * space.density()
            var edge := Vector2.ZERO
            if route == "Resize":
                if space.tiles.is_tile(hit.id):
                    space.tiles.begin_size(hit.id, point)
                    return true
                if not desk.flat._resize_ok: return true
                edge = resize_corner(desk.flat, point)
            desk.flat.begin_drag(point, edge, event.button_index)
    return true


func altgr(event: InputEventKey) -> bool:
    return event.ctrl_pressed and event.alt_pressed and _commands.altgr(event.keycode | event.get_modifiers_mask(), event.unicode)
