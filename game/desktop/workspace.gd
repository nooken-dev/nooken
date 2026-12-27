extends Control
## A computer is a persistent prop, never a transient monitor number. Physical
## monitors and flat windows share one feed and exactly one keyboard seat.
const U = preload("res://ui/paint.gd")
const View = preload("res://desktop/flat_window.gd")
const Layout = preload("res://desktop/window_layout.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Platform = preload("res://desktop/platform.gd")
const Sessions = preload("res://desktop/app_sessions.gd")
const Dock = preload("res://desktop/window_dock.gd")
const Config = preload("res://config/game_config.gd")
const GAP := 12.
const AGENT_WINDOW_SCALE := Vector2(.8, .92)
const TITLE_HOVER_HEIGHT := 8.
# Match the covered callback interval in platform/linux/compositor/src/clock.rs.
const HIDDEN_PERIOD_MS := 100
enum OpenMode { DESK, AGENT, PANEL }

var desk
var feeds
var stack_clip: Control
var stack: Control
var dock := Dock.new()
var sessions := Sessions.new()
var places := preload("res://desktop/window_places.gd").new()
var window_session := preload("res://desktop/window_session.gd").new()
var native_windows := preload("res://desktop/native_windows.gd").new()
var views := {}
var showing := false
var computer := ""
var layout_name := "dwindle"
var follows_default := true
var tiled: bool:
    get: return layout_name != "floating"
var tiles := preload("res://desktop/window_tiles.gd").new()
# The scene keeps the native object's order and anchors by reference. A tile
# command, restored preference and focus change all see the same state.
var _desktop = ClassDB.instantiate(&"NookenDesktop")
var fullscreen_id: int:
    get: return _desktop.fullscreen()
    set(value): _desktop.set_fullscreen(value)
var pages := preload("res://desktop/workspaces.gd").new()
var keys = preload("res://desktop/desktop_keys.gd").new()
var app_keys = preload("res://desktop/app_key_shortcuts.gd").new()
var palette = preload("res://desktop/desktop_palette.gd").new()
var _backdrop: CanvasLayer
var ratio := .5
var zoomed: int:
    get: return _desktop.maximized()
    set(value): _desktop.set_maximized(value)
var _agent_view: int:
    get: return _desktop.agent()
var _panel_view: int:
    get: return _desktop.panel()
var _blank
var _order: Array[int] = _desktop.ordering()
var _front: Dictionary[String, int] = _desktop.focus_history()
# Store edges instead of pixel bounds so snaps survive DPI and display changes.
var _snaps: Dictionary[int,Vector2] = _desktop.anchors()
var _guide: Panel
var _hovered_title: Label
var _split := false
var _next_check := 0
var _last_restack := 0
var _scroll_strip: RefCounted
var _scroll_motion = ClassDB.instantiate("NookenScrollMotion")
var _visible_tiles: Array[int] = []
var _expansion := preload("res://desktop/window_expansion.gd").new()
var _scroll_offset := 0.
var _scroll_target := 0.
var _niri_drag: bool:
    get: return _scroll_strip != null and _scroll_strip.panning()

func _ready() -> void:
    set_process(false)

func setup(controller) -> void:
    desk = controller
    feeds = desk.feeds
    _blank = desk.flat
    _expansion.settled.connect(desk.app.sync_world_render)
    name = "Workspace"
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    theme = U.theme()
    stack_clip = Control.new()
    stack_clip.mouse_filter = MOUSE_FILTER_IGNORE
    add_child(stack_clip)
    stack = U.layer(stack_clip)
    stack.child_order_changed.connect(func(): _last_restack = Time.get_ticks_msec())
    _hovered_title = U.trim(U.txt(self,"",U.MICRO,U.WHITE,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    _hovered_title.name = "HoveredWindowTitle"
    _hovered_title.add_theme_stylebox_override("normal", U.plate(&"desktop.window_hover_title",U.R_CHIP,U.SM,U.XXS))
    _hovered_title.hide()
    get_window().mouse_exited.connect(hide_title)
    get_window().mouse_exited.connect(func(): desk.flat.hide_edge_actions())
    tiles.setup(self)
    native_windows.space = self
    pages.space = self
    keys.setup(self)
    app_keys.setup(self)
    add_child(palette)
    palette.setup(self)
    _setup_backdrop()
    _guide = U.panel(self,U.CLEAR)
    _guide.add_theme_stylebox_override("panel", U.plate(&"desktop.snap_preview",U.R_CHIP,0,0,0,&"desktop.snap_preview_edge",U.SELECT))
    _guide.hide()
    add_child(dock)
    dock.setup(self)
    sessions.setup(desk.app.db)
    places.setup(self)
    window_session.space = self
    _read_layout()
    Config.watch(self, ["desktop.layout", "desktop.dock", "ui.sizing", "profile"], _refresh_config)
    Config.watch(self, ["desktop.windows"], hide_title)

func _refresh_config() -> void:
    dock.apply_config()
    if follows_default: layout_name = default_layout()
    reflow()

func density() -> Vector2:
    return Vector2(get_window().size) / get_viewport().get_visible_rect().size

func room() -> Rect2:
    return ClassDB.class_call_static(&"NookenDesktop", &"work_area", Vector2(get_window().size),
        Layout.margin(), dock.reserved_height() * density().y, dock.edge == "top")

func set_dock_position(edge: String) -> void:
    set_dock_preference("position",edge)

func set_dock_visibility(value: String) -> void:
    set_dock_preference("visibility",value)

func set_dock_app_titles(value: String) -> void:
    set_dock_preference("app_titles",value)

func set_dock_preference(key: String, value: String) -> void:
    if key not in Dock.CHOICES or value not in Dock.CHOICES[key] or Config.prefers_file(Dock.SECTION,key): return
    if value == dock.preference(key): return
    desk.app.db.settings["dock_"+key] = value
    dock.apply_config()
    reflow(false, true)
    desk.app.db.remember()

func set_dock_items(entries: Variant) -> void:
    if Config.prefers_file(Dock.SECTION, "items"): return
    var settings: Dictionary = desk.app.db.settings
    if entries == null: settings.erase("dock_items")
    else: settings.dock_items = Dock.Items.clean(entries)
    dock.apply_config()
    reflow(false, true)
    desk.app.db.remember()

func tile_gap() -> float:
    return Config.number("desktop.layout", "tile_gap_px", GAP, 0., 48.)

func compact_agent(id: int) -> bool:
    return id >= 0 and _agent_view == id and fullscreen_id != id and Apps.AGENTS.has(feeds.info(id).get("kind",""))

func default_layout() -> String:
    var value = Config.preferred(desk.app.db.settings, "desktop.layout", "default_window_layout", "dwindle", tiles.MODES)
    return value if value in tiles.MODES else "dwindle"

func layout_for(owner: String) -> String:
    var prefs: Dictionary = desk.app.db.settings.get("window_layouts",{}).get(owner,{})
    return tiles.saved_mode(prefs,default_layout())

func _read_layout() -> void:
    var prefs: Dictionary = desk.app.db.settings.get("window_layouts",{}).get(computer,{})
    var saved := tiles.saved_mode(prefs,"")
    follows_default = saved.is_empty()
    layout_name = default_layout() if follows_default else saved
    var initial := Config.number("desktop.layout", "initial_split_fraction", .5, .2, .8)
    ratio = clampf(prefs.get("ratio",initial),0.,1.) if layout_name == "dwindle" else clampf(prefs.get("ratio",initial),.2,.8)
    pages.select()

func _save_layout() -> void:
    var settings: Dictionary = desk.app.db.settings
    var layouts: Dictionary = settings.get("window_layouts",{})
    # Resizing a split should not pin an inherited layout to this desk.
    var prefs := {"ratio":ratio}
    if not follows_default:
        prefs.layout = layout_name
        prefs.tiled = tiled
    layouts[computer] = prefs
    settings.window_layouts = layouts
    # A divider keeps capture until reflow. Queue its save so release can reflow immediately.
    desk.app.db.remember(_split)

func title(owner: String) -> String:
    return sessions.title(owner)

func launch_owner() -> String:
    if desk.app.mode == "quick_find" and desk.app.args.has("owner"):
        var owner: String = desk.app.args.owner
        return owner if sessions.available(owner) else ""
    if desk.app.mode == "computer":
        return sessions.for_desk(desk.app.args.id)
    if showing or desk.is_focused(): return computer
    for index in range(desk.app.trail.size()-1,-1,-1):
        var previous: Array = desk.app.trail[index]
        if previous[0] == "computer": return sessions.for_desk(previous[1].id)
    return ""

func browser(owner: String) -> String:
    var fallback := Config.text("desktop.layout", "default_browser", "system", ["system", "firefox", "chrome"])
    var scope := sessions.app_owner("chrome",owner)
    var preferred: String = desk.app.db.settings.get("desk_browsers",{}).get(scope,fallback)
    return browser_for(preferred, Apps.browsers(), Apps.default_browser)

static func browser_for(preferred: String, available: Array, system_default: String) -> String:
    for kind in [preferred, system_default, "firefox", "chrome"]:
        if kind in available: return kind
    return available.front() if available else ""

func set_browser(owner: String, kind: String) -> void:
    if kind != "system" and (not Apps.browser(kind) or not Apps.available(kind)): return
    var settings: Dictionary = desk.app.db.settings
    var chosen: Dictionary = settings.get("desk_browsers",{})
    chosen[sessions.app_owner("chrome",owner)] = kind
    settings.desk_browsers = chosen
    desk.app.db.remember()

func has_windows() -> bool:
    return not all_windows().is_empty()

func _set_owner(owner: String) -> void:
    if owner != computer:
        pages.remember_maximized_window()
        computer = owner
        _read_layout()
        zoomed = -1
        desk.refresh_surfaces()
        dock.refresh()
    _next_check = 0

func select_computer(owner: String) -> bool:
    if not sessions.select(owner): return false
    _set_owner(owner)
    return true

func remember_focus(id: int) -> void:
    var info: Dictionary = feeds.info(id)
    if not _desktop.track_start(id,info) or not belongs(info,computer): return
    if id != _agent_view and desk.app.modules.has("quick_find"):
        desk.app.modules.quick_find.usage.use_app(info.kind)
    _desktop.remember(computer, id)
    if sessions.remember(info): desk.app.db.remember(true)

func all_windows() -> Array:
    var clients: Array = _desktop.list_windows(feeds.windows(),feeds.clients)
    return clients.filter(func(info): return sessions.available(info.get("computer","")))

func windows_at(owner: String) -> Array:
    return all_windows().filter(func(info): return belongs(info,owner))

func find_window(token: String) -> Dictionary:
    for info: Dictionary in all_windows():
        if info.token == token: return info
    return {}

func belongs(info: Dictionary, owner: String) -> bool:
    var regular_frame: bool = not info.get("picture", false) or desk.app.displays.has_companions()
    return regular_frame and sessions.on_desktop(info,owner) and info.get("state","") in ["live","starting"]

func hidden(id: int) -> bool:
    return feeds.info(id).get("suspended",false)

func ids(owner: String, include_minimized := true) -> Array[int]:
    var candidates: Array[int] = []
    for id: int in desk.screens:
        if desk.app.companions.has_app(id): continue
        var info: Dictionary = feeds.info(id)
        if belongs(info,owner) and (include_minimized or not info.get("suspended",false)):
            candidates.append(id)
    return _desktop.ordered(candidates)

func slot_for(token: String) -> int:
    for id: int in feeds.clients:
        if feeds.info(id).get("token") == token: return id
    return -1

func _empty(id: int) -> bool:
    return desk.screens.has(id) and feeds.info(id).get("state","") not in ["live","starting"]

func _free(preferred := -1) -> int:
    desk.prepare_screens()
    var empty: Array[int] = []
    for id: int in desk.screens:
        if _empty(id): empty.append(id)
    var local: Array[int] = desk._local_ids()
    var next: int = ClassDB.class_call_static(&"NookenDesktop", &"free_screen", empty, local, preferred, desk.layout.pending)
    if next >= 0:
        if next != preferred and next not in local:
            desk.screens[next].area = desk.app.db.area
            desk.screens[next].global_transform = desk._default_pose(next)
        return next
    var before: int = desk.selected
    var free: int = desk.add_screen()
    desk.selected = before
    return free

func pick(owner: String) -> void:
    var active := ids(owner)
    var slot: int = _desktop.choose(owner, active, desk.selected)
    if slot < 0: slot = _free()
    if select_computer(owner): desk.pick_window(slot)

func switch_to(owner: String) -> void:
    dock.dismiss()
    var choices := ids(owner)
    if not choices:
        var running := windows_at(owner)
        if running:
            attach(running[0].token)
            return
        pick(owner)
        return
    desk.focus_screen(_desktop.choose(owner, choices, -1))

func open_web(owner: String, links: PackedStringArray, paired: bool) -> bool:
    var kind := browser(owner)
    var target := {}
    if links:
        target.url = links[0]
        if links.size()>1:target.extra_tabs = Array(links.slice(1))
    if paired:
        if owner!=computer and not select_computer(owner): return false
        set_tiled(true)
        target.together = true
        if not launch("editor",owner,false,-1,{"together":true}):return false
    return launch(kind,owner,false,-1,target)

func open_request(request: Dictionary) -> void:
    var owner: String = request.computer
    if not sessions.available(owner): return
    var background: bool = request.background
    if request.has("plugin_install"):
        if not background and desk.app.plugins.install_requests:
            desk.app.plugins.install_requests.receive(request.plugin_install)
        return
    if request.has("token"):
        # The app's open copy already has its link. Only bring it forward.
        var target: Dictionary = find_window(request.token)
        if target and not background and select_computer(target.computer): attach(target.token)
    elif request.has("link"):
        if request.kind == "default_app": _launch_default(request.kind,{"link":request.link},owner,background)
        else: launch(request.kind,owner,false,-1,{"link":request.link,"background":background})
    elif request.has("chrome_file"):
        var path: String = request.chrome_file
        if desk.app.opens_in_default_app(path):
            open_path(path, owner, background)
        else:
            launch("chrome",owner,false,-1,{"target":path,"background":background,
                "instance":int(request.get("chrome_instance",-1))})
    elif request.has("path"): open_path(request.path,owner,background)
    else: launch(browser(owner),owner,false,-1,{"url":request.url,"background":background})

func open_path(path: String, owner = null, background := false) -> bool:
    var destination: String = launch_owner() if owner == null else owner
    if DirAccess.dir_exists_absolute(Platform.host_path(path)):
        return _launch_default_path(path,destination,background,Apps.file_manager() == "nautilus")
    if desk.app.opens_in_default_app(path): return desk.app.open_system_file(path)
    # Clicking the island can hide the desktop before the file opens. Keep
    # that desk’s Chrome profile when opening a local file.
    var chrome_owner := destination
    if owner == null and not sessions.scoped(destination) and sessions.scoped(computer) \
            and sessions.recent(computer).any(func(item): return item.kind == "chrome"):
        chrome_owner = computer
    return desk.app.service.request("desktop_file_handler",{"path":path},
        _open_resolved_path.bind(path,destination,chrome_owner,background)) > 0

func _open_resolved_path(result: Dictionary, path: String, owner: String, chrome_owner: String, background: bool) -> void:
    if result.has("error"): _warn(result.error)
    elif result.get("chrome",false):
        launch("chrome",chrome_owner,false,-1,{"target":path,"background":background})
    else: _launch_default_path(path,owner,background,false)

func _launch_default_path(path: String, owner: String, background: bool, folder: bool) -> bool:
    if folder: return _launch_default("nautilus",{"folder":path},owner,background)
    return _launch_default("default_app",{"target":path},owner,background)

func _launch_default(kind: String, args: Dictionary, owner: String, background: bool) -> bool:
    args.shared = not sessions.scoped(owner)
    var reply: Dictionary = feeds.launch(kind,sessions.app_owner(kind,owner),0,args)
    if reply.has("error"):
        _warn(reply.error)
        return false
    var slot := _free()
    if background: return not desk.bind_window(slot,reply.token,false).has("error")
    return select_computer(owner) and attach(reply.token,slot)

func launch(kind: String, owner: String, extra := false, preferred := -1, target := {}) -> bool:
    if kind.is_empty():
        _warn(L10n.text("No installed browser is available."))
        return false
    if not Apps.available(kind) or not sessions.available(owner):
        _warn(L10n.text("This app or computer is unavailable. Refresh All apps and try again."))
        return false
    if not sessions.persist_identities():
        _warn(L10n.text("Couldn’t save this computer’s profile."))
        return false
    var shared := not sessions.scoped(owner)
    var session_owner := sessions.app_owner(kind,owner)
    var browser_app := kind in ["chrome","firefox"]
    var args := {"shared":shared}
    if kind == "chrome" and shared:
        var previous := sessions.previous_chrome(owner)
        if previous: args.previous_portable = previous
    if kind == "claude" and target.get("resume",false):
        args.resume = true
        extra = true
    if kind == "terminal" and target.has("authorization"):
        args.authorization = target.authorization
    elif kind in Apps.FOLDER_APPS:
        args.folder = desk.app.db.project().path if target.has("relative") else sessions.folder(owner)
        if not args.folder:
            _warn(L10n.text("The app folder is unavailable."))
            return false
    if target.has("relative"): args.relative = target.relative
    if kind == "terminal" and target.has("agent_lesson"):
        args.agent_lesson = target.agent_lesson
    if browser_app and target.has("target"): args.target = target.target
    if target.has("url"): args.url = target.url
    if target.has("link"): args.link = target.link
    if target.has("extra_tabs"): args.extra_tabs = target.extra_tabs
    if browser_app and (extra or args.has("extra_tabs")): args.new_window = true
    var plan: Dictionary = window_session.resolve_launch(kind,owner,int(target.get("instance",-1)),extra,args)
    if not plan:
        _warn(L10n.text("This app or computer is unavailable. Refresh All apps and try again."))
        return false
    if plan.has("focus"):
        # Opening an app set can collect its profiles in a single view.
        if target.get("together",false):
            var existing := slot_for(plan.focus)
            pages.place(existing,pages.at_desk(owner),owner)
            tiles.retile(existing)
        if target.get("background",false): return true
        return select_computer(owner) and attach(plan.focus,preferred)
    var slot := slot_for(plan.token) if plan.has("token") else -1
    if slot < 0: slot = _free(preferred)
    var instance: int = plan.instance
    if browser_app and not shared and not args.has("url") and not args.has("target"):
        args.restore_session = not plan.fresh and window_session.saved_app(owner,kind,instance)
    # Keep the usual shared T3 profile in slot zero. Additional T3 instances
    # use the same numbered profiles as scoped desks so Electron can start them.
    if kind == "t3" and instance > 0: args.shared = false
    var reply: Dictionary = feeds.launch(kind,session_owner,instance,args)
    if reply.has("error"):
        _warn(reply.error)
        return false
    if target.get("background",false):
        if plan.has("token"): return true
        var bound: Dictionary = desk.bind_window(slot,reply.token,false)
        if bound.has("error"):
            _warn(bound.error)
            return false
        if target.has("workspace"): pages.place(slot,int(target.workspace),owner)
        if target.get("minimized",false): minimize(slot)
        return true
    return select_computer(owner) and attach(reply.token,slot)

func attach(token: String, preferred := -1, solo := false) -> bool:
    var slot := slot_for(token)
    var output: String = desk.app.companions.launch_output()
    if output:
        if slot < 0:
            if not find_window(token): return false
            slot = _free(preferred)
            var result: Dictionary = desk.bind_window(slot, token, false)
            if result.has("error"):
                _warn(result.error)
                return false
        desk.app.companions.show_hosted(slot, output)
        return true
    if slot >= 0 and Apps.running(feeds.info(slot)):
        if not sessions.available(feeds.info(slot).get("computer","")): return false
        if preferred >= 0 and preferred == desk.layout.pending:
            if slot == desk.layout.anchor:
                _warn(L10n.text("Choose another window or launch a new one."))
                return false
            if hidden(slot):
                var result: Dictionary = feeds.suspend(slot,false)
                if result.has("error"):
                    _warn(result.error)
                    return false
            desk.finish_add(slot)
            return true
        if solo: open_view(slot,OpenMode.AGENT)
        else: desk.focus_screen(slot)
        return true
    if not find_window(token): return false
    slot = _free(preferred)
    var reply: Dictionary = desk.bind_window(slot,token,not solo)
    if reply.has("error"):
        _warn(reply.error)
        return false
    if solo: open_view(slot,OpenMode.AGENT)
    return true

func _warn(message: String) -> void:
    if desk.is_focused(): desk.controls.warning(message)
    else: desk.app.toast(message,"computer")

func forget(id: int) -> void:
    desk.app.companions.forget_app(id)
    native_windows.forget(id)
    if views.has(id):
        views[id].clear()
        views[id].forget(id)
    _desktop.forget(id)
    tiles.remove(id)
    pages.forget(id)
    _next_check = 0

func _view(id: int):
    if not views.has(id):
        var node := View.new()
        stack.add_child(node)
        node.setup(desk)
        node.name = "AppWindow%d" % id
        views[id] = node
    var info: Dictionary = feeds.info(id)
    var window = views[id]
    if _desktop.bind_client(id, info.token):
        window.clear()
        window.forget(id)
        window.pending_place = places.floating(id)
    if window.id != id: window.open(id,desk.screens[id],info)
    else: window.show()
    return window

func take_display_view(id: int) -> View:
    desk.panel_transition.finish()
    var view: View = _view(id)
    _removed(id)
    views.erase(id)
    _desktop.detach(id)
    tiles.remove(id)
    return view

func accept_display_view(view: View, at: Variant, focus: bool) -> void:
    var id := view.id
    views[id] = view
    _desktop.bind_client(id, feeds.info(id).get("token", ""))
    tiles.float_window(id)
    view.move_to_canvas(stack, null, at)
    if focus:
        open_view(id)
        save_floating(id, view.bounds.position, view._full)
    else:
        reflow()
        if not showing: view.hide_view()

func is_tile(id: int) -> bool:
    return tiles.is_tile(id)

func save_floating(id: int, at: Vector2, pixels: Vector2i) -> void:
    places.save_flat(id, at, pixels)

func open_view(id: int, mode := OpenMode.DESK) -> void:
    desk.panel_transition.finish()
    id = native_windows.focus_target(id)
    if desk.app.companions.focus_app(id): return
    var old_view = desk.flat
    var from_palette: bool = palette.visible or desk.app.mode=="quick_find"
    if palette.visible: palette.dismiss(false)
    var info: Dictionary = feeds.info(id)
    var owner: String = info.get("computer","")
    if not sessions.available(owner): return
    if sessions.on_desktop(info,computer): owner = computer
    var minimized: bool = hidden(id) or info.get("minimized",false)
    var effect: String = _desktop.focus_effect(id, info.get("token", ""), mode, {
        "showing": showing, "same_owner": owner == computer, "floating": not tiled,
        "minimized": minimized, "palette": from_palette, "dragging": _split or _niri_drag,
        "same_page": pages.number(id) == pages.current(), "visible": views.has(id) and views[id].visible,
    })
    if minimized:
        var reply: Dictionary = feeds.suspend(id,false)
        if reply.has("error"):
            _warn(reply.error)
            return
    if not showing or owner != computer or desk.mode != desk.Mode.USE:
        if not select_computer(owner): return
        desk._enter(desk.Mode.USE, id, false)
        desk.close_up = true
        desk.lens.restore()
        showing = true
        desk.refresh_surfaces()
    elif desk.selected != id:
        desk._blur()
    desk.selected = id
    if desk.app.mode=="quick_find": desk.app.close_all()
    pages.reveal(id)
    # Temporary single-window views leave the other clients and their desk
    # layout intact. An agent conversation gets its own centered frame.
    var restore_maximized := mode == OpenMode.DESK and pages.restore_maximized_window(id)
    _desktop.open_window(computer, id, mode, restore_maximized)
    remember_focus(id)
    desk.flat = _view(id)
    desk.flat.centered = mode == OpenMode.PANEL
    desk.flat.move_to_front()
    dock.dismiss()
    if effect == "Raise":
        # Raising an already visible floating window changes only its stack
        # order and focus. Keep the other app sizes and transforms intact.
        cancel_preview()
        if old_view != desk.flat: old_view.highlight(false)
        desk.flat.highlight(true)
        refresh_dock()
    else:
        reflow(mode == OpenMode.AGENT, effect == "Animate")
    if info.get("state") in ["starting", "live"]:
        desk.focus_client(id, info.state == "starting")

func show_empty() -> void:
    desk.leave(true)
    showing = true
    if desk.app.mode == "quick_find": desk.app.close_all()
    desk.app.ui.set_play_visible(false)
    desk.app.sync_world_render()
    desk.refresh_surfaces()
    refresh_dock()

func hide_views() -> void:
    cancel_preview()
    dock.dismiss()
    if not showing: return
    pages.remember_maximized_window()
    _expansion.cancel()
    showing = false
    _desktop.show_layout()
    desk.app.sync_world_render()
    tiles.hide_dividers()
    _set_strip_clip(false)
    for id: int in views:
        _hide_view(id)
    desk.flat = _blank

func refresh_dock() -> void:
    dock.refresh()
    _next_check = 0

func minimize(id: int) -> void:
    if hidden(id): return
    var reply: Dictionary = feeds.suspend(id,true)
    if reply.has("error"):
        _warn(reply.error)
        return
    desk.screens[id].visible = false
    _removed(id, true)

func close_app(id: int) -> void:
    # Native clients decide whether to present an unsaved-changes dialog.
    var target := native_windows.focus_target(id)
    if desk.selected != target: desk.focus_screen(target)
    if target != id: return
    var reply: Dictionary = feeds.close_app(id)
    if reply.has("error"): _warn(reply.error)

func _removed(id: int, minimized := false) -> void:
    if views.has(id): _hide_view(id)
    if desk.selected == id and desk.mode == desk.Mode.USE:
        if showing and id in [_agent_view, _panel_view] and not desk.app.work_focus.active:
            desk.leave()
            return
        var remaining := pages.members(false)
        if remaining and showing:
            var owner := native_windows.restore_after(id,remaining)
            var adjacent: int = tiles.strip.nearest_visible(id,remaining) if layout_name == "niri" and owner < 0 else -1
            var layers: Array[int] = []
            for other in stack.get_children(): layers.append(other.id)
            desk.focus_screen(ClassDB.class_call_static(&"NookenDesktop", &"restore_focus", remaining, owner, adjacent, layers))
        elif minimized and desk.app.work_focus.active:
            desk.leave(true)
            if not palette.visible and not desk.app.mode: desk.app.open("launcher",{"owner":computer})
        else: desk.leave()
    elif showing: reflow(false, true)
    refresh_dock()

# An app set can start several clients before the first frame arrives. Record
# each successful launch, including when the user is already in another app.
# Background clients must never take focus or replace the Resume target.
func _remember_starts() -> void:
    var windows := []
    var reliable := true
    if _desktop.needs_windows(feeds.clients):
        windows = all_windows()
        reliable = not feeds.get("last_problem")
    var active: int = desk.selected if desk.mode == desk.Mode.USE else -1
    var changed := false
    for entry: Dictionary in _desktop.finish_starts(feeds.clients,windows,reliable,active):
        if entry.focus and belongs(entry.window,computer):
            remember_focus(active)
        elif sessions.remember(entry.window,false): changed = true
    if changed: desk.app.db.remember(true)

func poll() -> void:
    var now := Time.get_ticks_msec()
    if now < _next_check: return
    _next_check = now + 125
    native_windows.poll()
    if _desktop.has_starts(): _remember_starts()
    var effects: Dictionary = _desktop.poll_clients(feeds.clients,native_windows.pictures)
    for id: int in effects:
        match effects[id]:
            "forget_picture": native_windows.forget(id)
            "minimize": minimize(id)
            "remove":
                var view: View = views.get(id)
                var focused: bool = showing and desk.mode == desk.Mode.USE and desk.selected == id
                if focused or (view and view.visible) or (layout_name == "niri" and tiles.frames.has(id)):
                    _removed(id)
                # Hidden views skip refresh, so they still own the last frame.
                # Resolve focus and any panel transition before clearing it.
                if view and view.id == id and not view.visible and feeds.info(id).get("state") == "closed":
                    view.clear()
    if _desktop.changed(desk.app.modules.crew.app_revision):
        window_session.capture()
        dock.refresh()

func update_view(id: int, screen, info: Dictionary) -> void:
    if not showing or not views.has(id) or not views[id].visible: return
    var view = views[id]
    view.refresh(screen,info)
    if not tiles.is_tile(id) and zoomed == -1:
        if view.needs_offset():
            view.offset_initial(native_windows.first_offset(view,info))

func reflow(refresh_agent_size := false, animate := false) -> void:
    cancel_preview()
    tiles.hide_dividers()
    if not showing:
        refresh_dock()
        return
    var slots := pages.members(false)
    var fraction := Vector2.ZERO
    if compact_agent(_agent_view):
        fraction = Config.vector2("desktop.layout", "agent_window_fraction", AGENT_WINDOW_SCALE)
    _expansion.cancel()
    var only: int = _desktop.begin_layout(slots, room(), Vector2(get_window().size), fraction, tile_gap(), Layout.tile_size())
    # Project the whole layout before applying temporary fullscreen, zoom or panel visibility.
    var frames := tiles.calculate(slots)
    if only >= 0: tiles.hide_dividers()
    var scrolling := layout_name == "niri" and only < 0
    _set_strip_clip(scrolling)
    var visible_frames: Dictionary[int, Rect2] = _desktop.project(slots, frames, scrolling, _visible_tiles)
    for id: int in visible_frames:
        if scrolling and frames.has(id): _place_scrolling_view(id, visible_frames[id], animate)
        else: _place_view(id, visible_frames[id], refresh_agent_size, animate)
    var retained: Array[int] = []
    if visible_frames.has(only) and _expansion.begin(views[only]):
        retained = _desktop.backdrop_slots(slots)
    for id: int in views:
        if visible_frames.has(id): continue
        var view: View = views[id]
        if view.visible and id in retained:
            _expansion.retain(view, feeds.cursor)
        else:
            _hide_view(id)
    if tiled and not _expansion.moving():
        # Preserve the z order of separate floating windows over the tiles.
        for view in stack.get_children():
            if view.visible and not tiles.is_tile(view.id): view.move_to_front()
        if not tiles.is_tile(desk.selected) and views.has(desk.selected): views[desk.selected].move_to_front()
    desk.app.sync_world_render()
    tiles.draw_dividers()
    refresh_dock()


func covers_world() -> bool:
    return _desktop.covers_world(_expansion.moving())


func _hide_view(id: int) -> void:
    if feeds.cursor.slot == id: feeds.cursor.leave()
    views[id].hide_view()


func _place_view(id: int, target: Rect2, refresh_agent_size: bool, animate: bool) -> void:
    var was_shown: bool = views.has(id) and views[id].visible
    var view = _view(id)
    if id != _panel_view: view.centered = false
    view.highlight(id == desk.selected)
    if view.allocated != target:
        if feeds.cursor.slot == id: feeds.cursor.leave()
        view.assign(target, animate and was_shown)
    else:
        view.refit(false,refresh_agent_size and compact_agent(id))


func _place_scrolling_view(id: int, frame: Rect2, animate: bool) -> void:
    frame.position.x -= roundf(_scroll_offset)
    var was_shown: bool = views.has(id) and views[id].visible
    var view = _view(id)
    view.centered = false
    view.highlight(id == desk.selected)
    if not was_shown: stack.move_child(view,0)
    var scale_changed: bool = view.density != density()
    if view.allocated == frame and view.bounds == frame and not scale_changed: return
    if feeds.cursor.slot == id: feeds.cursor.leave()
    if was_shown and view.allocated.size == frame.size and not scale_changed:
        view.move_frame(frame.position, animate)
    elif view.allocated == frame:
        view.refit()
    else:
        view.assign(frame, animate and was_shown)


func _set_strip_clip(active: bool) -> void:
    stack_clip.clip_contents = active
    if not active:
        _stop_scroll()
        _scroll_strip = null
        _visible_tiles.clear()
        stack_clip.position = Vector2.ZERO
        stack_clip.size = size
        stack.position = Vector2.ZERO
        return
    var bounds := room()
    var scale_factor := density()
    stack_clip.position = bounds.position / scale_factor
    stack_clip.size = bounds.size / scale_factor
    stack.position = -stack_clip.position
    if _scroll_strip != tiles.strip:
        _stop_scroll()
        _scroll_strip = tiles.strip
        _scroll_offset = tiles.strip.offset
        _scroll_target = _scroll_offset
    _scroll_offset = tiles.strip.clamp_offset(_scroll_offset)
    _animate_scroll(tiles.strip.offset, true)
    _visible_tiles = tiles.strip.visible_ids(roundf(_scroll_offset))


func _stop_scroll() -> void:
    if not is_processing(): return
    _scroll_motion.stop()
    set_process(false)


func _animate_scroll(target: float, placing := false) -> void:
    if target == _scroll_target and (is_processing() or _scroll_offset == target): return
    _scroll_target = target
    if _scroll_motion.begin_scroll(_scroll_offset, target, feeds.frame_time_usec(), View.transition_seconds(desk)):
        set_process(true)
        return
    _stop_scroll()
    if placing: _scroll_offset = target
    else: _draw_strip(target)


func _process(_delta: float) -> void:
    if not showing or _scroll_strip != tiles.strip:
        _stop_scroll()
        return
    var offset: float = _scroll_target if U.reduced_motion else _scroll_motion.offset_at(feeds.frame_time_usec())
    if offset == _scroll_target: _stop_scroll()
    _draw_strip(offset)


func _draw_strip(value: float) -> void:
    if not showing or _scroll_strip != tiles.strip: return
    var previous := roundf(_scroll_offset)
    _scroll_offset = tiles.strip.clamp_offset(value)
    if roundf(_scroll_offset) == previous: return
    hide_title()
    var offset := roundf(_scroll_offset)
    var shown := tiles.strip.visible_ids(offset)
    for id in _visible_tiles:
        if id not in shown and views.has(id) and views[id].visible: _hide_view(id)
    # Only newly exposed tiles need a binding and a client configure. Translate
    # the remaining textures without querying every app on the strip.
    for id in shown:
        var frame: Rect2 = tiles.frames[id]
        if not views.has(id) or not views[id].visible:
            _place_scrolling_view(id, frame, false)
            continue
        if feeds.cursor.slot == id: feeds.cursor.leave()
        views[id].move_frame(frame.position - Vector2(offset, 0.))
    _visible_tiles = shown


func strip_input(event: InputEventMouse) -> bool:
    if _scroll_strip == null: return false
    if event is InputEventMouseMotion:
        if not _niri_drag: return false
        _scroll_target = _scroll_strip.pan_to(event.position.x, density().x)
        _draw_strip(_scroll_target)
        return true
    if not event is InputEventMouseButton: return _niri_drag
    if (_split or not stack_clip.clip_contents) and not _niri_drag: return false
    var action: Dictionary = _scroll_strip.button(event, keys.window_modifier(event), density(), _scroll_offset, desk.selected)
    if not action or (action.get("background_only", false) and hit(event.position)): return false
    if action.has("capture"): _stop_scroll()
    elif action.has("focus"): desk.focus_screen(action.focus)
    elif action.has("reflow"): reflow()
    elif action.has("direction"): tiles.direction(action.direction, false)
    return true


func set_default_layout(value: String) -> void:
    if Config.prefers_file("desktop.layout", "default_window_layout") or value not in tiles.MODES or value == default_layout(): return
    desk.app.db.settings.default_window_layout = value
    if follows_default: set_layout("default",false)
    else: desk.app.db.remember()

func set_layout(value: String, tidy := true) -> void:
    if value != "default" and value not in tiles.MODES: return
    follows_default = value == "default"
    layout_name = default_layout() if follows_default else value
    _desktop.show_layout()
    if tidy and layout_name!="floating": tiles.clear_exceptions()
    if layout_name == "dwindle": ratio = tiles.tree.root_ratio
    _save_layout()
    reflow(false, true)

func set_tiled(value: bool) -> void:
    set_layout("tiled" if value else "floating")

func set_ratio(value: float) -> void:
    ratio = clampf(value,.2,.8)
    tiles.tree.root_ratio = ratio
    _save_layout()
    reflow(false, true)

func toggle_fullscreen(id: int) -> void:
    feeds.direct.stop()
    _desktop.toggle_fullscreen(id, Apps.AGENTS.has(feeds.info(id).get("kind","")))
    reflow(false,true)

func zoom(id: int) -> void:
    var was_compact := compact_agent(id)
    if not showing or id != desk.selected: desk.focus_screen(id)
    _desktop.toggle_zoom(id, was_compact)
    reflow(false,true)

func unsnap(id: int) -> void:
    _desktop.unsnap(id)

func can_restore_drag(id: int) -> bool:
    return _desktop.can_restore(id, tiles.is_tile(id), compact_agent(id))

func restore_drag(id: int) -> void:
    if _desktop.restore(id): feeds.direct.stop()
    reflow()

func window_rects() -> Array[Rect2]:
    var rects: Array[Rect2] = []
    if showing:
        var clip := stack_clip.get_global_rect() if stack_clip.clip_contents else get_viewport_rect()
        for view: View in views.values():
            if not view.is_visible_in_tree(): continue
            var frame := view.viewport_bounds().intersection(clip)
            if frame.has_area(): rects.append(frame)
    for picture: Window in native_windows.pictures.values():
        if picture.visible and picture.is_embedded():
            rects.append(Rect2(picture.position, picture.size))
    return rects

func hit(point: Vector2) -> Dictionary:
    if stack_clip.clip_contents and not room().has_point(point * density()): return {}
    if showing:
        for index in range(stack.get_child_count()-1,-1,-1):
            var view = stack.get_child(index)
            if not view.visible or _expansion.retained(view): continue
            var found: Dictionary = view.hit(point)
            if found: return found
    return {}

func hover_title(front: Dictionary, point: Vector2) -> void:
    if not front or fullscreen_id >= 0 or palette.visible or desk.app.mode=="quick_find":
        hide_title()
        return
    var view = views[front.id]
    var frame: Rect2 = view.bounds
    if view.in_transition() or not view.title_hover(point, TITLE_HOVER_HEIGHT):
        hide_title()
        return
    var title: String = sessions.window_title(feeds.info(front.id))
    var font := _hovered_title.get_theme_font("font")
    var font_size := _hovered_title.get_theme_font_size("font_size")
    var text_width := font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x
    var width := minf(frame.size.x, minf(440., ceilf(text_width) + 16.))
    _hovered_title.text = title
    _hovered_title.size = Vector2(width, _hovered_title.get_minimum_size().y)
    _hovered_title.scale = Vector2.ONE / view.density
    var left: float = frame.get_center().x - width * .5
    if stack_clip.clip_contents: left = clampf(left,room().position.x,room().end.x - width)
    _hovered_title.position = Vector2(left,frame.position.y + view._border + TITLE_HOVER_HEIGHT).round() / view.density
    _hovered_title.show()

func hide_title() -> void:
    _hovered_title.hide()

func _guide_at(area: Rect2) -> void:
    _guide.visible = area.has_area()
    if _guide.visible:
        _guide.position = area.position / density()
        _guide.size = area.size / density()

func cancel_preview() -> bool:
    var panning := _niri_drag
    var was_split := _split or panning
    if panning and _scroll_strip.cancel_pan(desk.selected):
        _animate_scroll(_scroll_strip.offset)
    tiles.cancel()
    _guide.hide()
    hide_title()
    return was_split

func preview_title(id: int, point: Vector2, locked: bool) -> void:
    if locked:
        var other := tiles.drop_target(id,point)
        var target: Rect2 = views[other].presented_frame() if other != -1 else Rect2()
        _guide_at(target.intersection(room()) if stack_clip.clip_contents else target)
    else: _guide_at(_snap_preview(point))

func _snap_preview(point: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true): return Rect2()
    var frame := room()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    return ClassDB.class_call_static(&"NookenDesktop", &"snap_preview", frame, point, distance, density().x, tile_gap(), Layout.tile_size())

func drop_title(id: int, point: Vector2, locked: bool, floating_origin: Vector2) -> void:
    cancel_preview()
    if locked:
        var other := tiles.drop_target(id,point)
        if other == -1: return
        tiles.swap(id,other)
    else:
        var frame := room()
        var snap := _snap_preview(point)
        if snap.has_area(): views[id].remember_floating(floating_origin)
        if snap == frame:
            zoom(id)
        elif _desktop.snap_window(id, frame, snap):
            views[id].assign(snap,true)

func split_input(event: InputEventMouse) -> bool:
    return tiles.pointer(event)

func _setup_backdrop() -> void:
    # Below the HUD so game dialogs can still be used without waking 3D.
    _backdrop = CanvasLayer.new()
    _backdrop.name = "QuietBackground"
    _backdrop.layer = 8
    add_child(_backdrop)
    var surface := TextureRect.new()
    var ramp := GradientTexture2D.new()
    ramp.gradient = Gradient.new()
    U.bind_appearance(ramp.gradient, ^"colors", func():
        return PackedColorArray([U.color(&"desktop.focus_backdrop_start"), U.color(&"desktop.focus_backdrop_end")]))
    ramp.fill_from = Vector2.ZERO
    ramp.fill_to = Vector2.ONE
    surface.texture = ramp
    _backdrop.add_child(surface)
    U.fill(surface)
    surface.mouse_filter = MOUSE_FILTER_IGNORE
    _backdrop.hide()


func set_focus(value: bool) -> void:
    var game = desk.app
    var launch := false
    if value and not showing and not palette.visible and not game.mode:
        var choices := pages.members(false)
        if choices: desk.focus_screen(_desktop.choose(computer, choices, -1))
        else: launch = true
    if value != game.work_focus.active:
        if value:
            game.carry.cancel()
            game.moving_view = false
            game.stage.footpath.cancel()
            game.work_focus.enter()
            game.ui.set_play_visible(false, not game.mode)
        else:
            game.work_focus.leave()
            game.ui.set_play_visible(not desk.is_focused() and not game.mode, not game.mode)
        _backdrop.visible = value
        desk.refresh_surfaces()
        refresh_dock()
    # Open the empty workspace's launcher after the HUD has released input.
    if launch: game.open("launcher",{"owner":computer})


func check_focus() -> void:
    if not showing and not desk.app.mode and not palette.visible:
        set_focus(false)


func _can_cover_behind_panel(app) -> bool:
    if app._choosing_file() or is_instance_valid(app.share_picker) or (app._screenshots and app._screenshots.busy()):
        return false
    # Only these built-in panels draw without app textures. A plugin can
    # register a page before the built-in handlers are merged at startup.
    match app.mode:
        "settings": return app.pages.get("settings") == app.modules.options.settings
        "quick_find": return app.pages.get("quick_find") == app.modules.quick_find.present
        "bag": return app.pages.get("bag") == app.modules.pockets.bag
        "build": return app.stage.editing
    return false


func covered_slots() -> Array[int]:
    var app = desk.app
    # A closing panel can still draw a live preview after its mode clears.
    var island_only: bool = feeds.nested and not showing and not app.work_focus.active \
        and not desk.is_focused() and not desk.wearing_visor() and (not app.mode or _can_cover_behind_panel(app)) \
        and not is_instance_valid(app.ui._leaving) and not app.modules.conference_tv.projecting()
    var companions: Dictionary = app.companions.app_visibility()
    var covered: Array[int] = ClassDB.class_call_static(&"NookenDesktop", &"covered_slots", showing or island_only,
        app.work_focus.active, feeds.clients, views, native_windows.pictures, feeds.images, companions)
    if showing and views.size() > 1 and not tiled and app.work_focus.active \
            and companions.is_empty() and native_windows.pictures.is_empty():
        _cover_floating(covered)
    if island_only and not covered.is_empty():
        for id: int in feeds.pending_resizes: covered.erase(id)
        for worker in app.modules.crew.workers.values():
            if worker.browser_token: covered.erase(slot_for(worker.browser_token))
    return covered


# Test each sibling against one foreground in actual draw order. Partial
# overlaps never combine, even when another sibling covers the remainder.
func _cover_floating(covered: Array[int]) -> void:
    if Time.get_ticks_msec() - _last_restack < HIDDEN_PERIOD_MS: return
    if stack.get_child_count() < 2 or desk._held or not desk.app_has_keyboard(): return
    var front := stack.get_child(-1) as View
    if not front or front != desk.flat or front.id != feeds.active or views.get(front.id) != front: return
    var interior := front.opaque_interior()
    if not interior.has_area(): return
    # Most floating windows only overlap in part. Reject those before
    # consulting native interaction state or looking up secondary consumers.
    var candidates: Array[View] = []
    for index in stack.get_child_count() - 1:
        var back := stack.get_child(index) as View
        if back and back.visible and interior.encloses(back.bounds): candidates.append(back)
    if candidates.is_empty() or not front.settled_surface() or front.density != density(): return
    if stack.y_sort_enabled or stack_clip.clip_contents or stack.modulate.a != 1. \
            or stack_clip.modulate.a != 1. or modulate.a != 1.: return
    var app = desk.app
    if not get_viewport().disable_3d or app.mode or palette.visible or desk.wearing_visor() \
            or desk.panel_transition.visible or _expansion.moving() \
            or is_instance_valid(app.ui._leaving) or is_instance_valid(app.share_picker) \
            or app.modules.media.pip_visible or app.modules.conference_tv.projecting(): return
    var displays = app.companions
    if displays._moving or is_instance_valid(displays._drag_preview): return
    # Companion cameras see the shared 3D world. Verify Work Focus hid the
    # monitor meshes and exclude textures projected onto world props.
    var companion: bool = not displays._docks.is_empty()
    var projected := {}
    if companion:
        for dock_view in displays._docks.values():
            if not is_instance_valid(dock_view) or not is_instance_valid(dock_view.camera) \
                    or not dock_view.apps.views.is_empty(): return
        for texture in app.stage.screen_source.values(): projected[texture] = true
    var browsers := {}
    for worker in app.modules.crew.workers.values():
        if worker.browser_token: browsers[worker.browser_token] = true
    for back in candidates:
        if views.get(back.id) != back or back.density != front.density or not back.settled_surface(): continue
        if not browsers.is_empty() and browsers.has(feeds.info(back.id).get("token")): continue
        if companion:
            var screen = desk.screens.get(back.id)
            if not screen or screen.visible or screen.panel.is_visible_in_tree() or projected.has(feeds.texture(back.id)): continue
        covered.append(back.id)
