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
var _starting: Dictionary[String,int] = {}
var views := {}
var showing := false
var computer := ""
var layout_name := "dwindle"
var follows_default := true
var tiled: bool:
    get: return layout_name != "floating"
var tiles := preload("res://desktop/window_tiles.gd").new()
var fullscreen_id := -1
var pages := preload("res://desktop/workspaces.gd").new()
var keys = preload("res://desktop/desktop_keys.gd").new()
var app_keys = preload("res://desktop/app_key_shortcuts.gd").new()
var palette = preload("res://desktop/desktop_palette.gd").new()
var _backdrop: CanvasLayer
var ratio := .5
var zoomed := -1
var _agent_view := -1
var _panel_view := -1
var _blank
var _order: Array[int] = []
var _front := {}
# Store edges instead of pixel bounds so snaps survive DPI and display changes.
var _snaps: Dictionary[int,Vector2] = {}
var _guide: Panel
var _hovered_title: Label
var _split := false
var _next_check := 0
var _membership := ""
var _bound := {}
var _scroll_strip: RefCounted
var _scroll_tween: Tween
var _scroll_offset := 0.
var _scroll_target := 0.
var _pan_from := 0.
var _pan_offset := 0.
var _niri_drag := false

func setup(controller) -> void:
    desk = controller
    feeds = desk.feeds
    _blank = desk.flat
    name = "Workspace"
    mouse_filter = MOUSE_FILTER_IGNORE
    U.fill(self)
    theme = U.theme()
    stack_clip = Control.new()
    stack_clip.mouse_filter = MOUSE_FILTER_IGNORE
    add_child(stack_clip)
    stack = U.layer(stack_clip)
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
    var margin := Vector2.ONE * Layout.margin()
    var extent := Vector2(get_window().size) - margin * 2.
    var reserved := ceilf(dock.reserved_height() * density().y)
    extent.y -= reserved
    if dock.edge == "top": margin.y += reserved
    return Rect2(margin, extent.max(Vector2(160,120)))

func set_dock_position(edge: String) -> void:
    if edge not in Dock.EDGES or dock.edge == edge or Config.prefers_file(Dock.SECTION, "position"): return
    desk.app.db.settings.dock_position = edge
    dock.apply_config()
    reflow()
    desk.app.db.remember()

func set_dock_visibility(value: String) -> void:
    if value not in Dock.VISIBILITY_MODES or dock.visibility_mode == value or Config.prefers_file(Dock.SECTION, "visibility"): return
    desk.app.db.settings.dock_visibility = value
    dock.apply_config()
    reflow()
    desk.app.db.remember()

func set_dock_app_titles(value: String) -> void:
    if value not in Dock.APP_TITLE_MODES or dock.app_titles == value or Config.prefers_file(Dock.SECTION,"app_titles"): return
    desk.app.db.settings.dock_app_titles = value
    dock.apply_config()
    refresh_dock()
    desk.app.db.remember()

func set_dock_items(entries: Variant) -> void:
    if Config.prefers_file(Dock.SECTION, "items"): return
    var settings: Dictionary = desk.app.db.settings
    if entries == null: settings.erase("dock_items")
    else: settings.dock_items = Dock.Items.clean(entries)
    dock.apply_config()
    reflow()
    desk.app.db.remember()

func tile_gap() -> float:
    return Config.number("desktop.layout", "tile_gap_px", GAP, 0., 48.)

func compact_agent(id: int) -> bool:
    return id >= 0 and _agent_view == id and fullscreen_id != id and Apps.AGENTS.has(feeds.info(id).get("kind",""))

func _agent_frame() -> Rect2:
    var area := room()
    var fraction := Config.vector2("desktop.layout", "agent_window_fraction", AGENT_WINDOW_SCALE)
    var extent := (area.size * fraction.clamp(Vector2(.3, .3), Vector2.ONE)).round()
    return Rect2((area.get_center() - extent * .5).round(), extent)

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
    desk.app.db.remember()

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
    if info.get("state") == "starting":
        _starting[info.token] = id
        return
    _starting.erase(info.get("token",""))
    if info.get("state") != "live" or not belongs(info,computer): return
    if id != _agent_view and desk.app.modules.has("quick_find"):
        desk.app.modules.quick_find.usage.use_app(info.kind)
    _front[computer] = id
    if sessions.remember(info): desk.app.db.remember(true)
func all_windows() -> Array:
    # Detached windows remain live on the compositor between screen bindings.
    var clients: Array = feeds.windows().filter(func(info):
        return Apps.running(info) and not info.get("picture", false) and sessions.available(info.get("computer","")))
    # The compositor maps random process tokens. Preserve physical screen
    # order in the picker and a stable order for windows with no screen.
    var slots := {}
    for id: int in feeds.clients:
        slots[feeds.info(id).get("token","")] = id
    clients.sort_custom(func(a,b):
        var first: int = slots.get(a.token,-1)
        var second: int = slots.get(b.token,-1)
        if first != second: return first >= 0 and (second < 0 or first < second)
        return sessions.profile_id(a) < sessions.profile_id(b))
    return clients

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
    var result: Array[int] = []
    for id: int in desk.screens:
        if desk.app.companions.has_app(id): continue
        if belongs(feeds.info(id),owner) and (include_minimized or not hidden(id)):
            if id not in _order: _order.append(id)
    for id in _order:
        if desk.app.companions.has_app(id): continue
        if desk.screens.has(id) and belongs(feeds.info(id),owner) and (include_minimized or not hidden(id)):
            result.append(id)
    return result

func slot_for(token: String) -> int:
    for id: int in feeds.clients:
        if feeds.info(id).get("token") == token: return id
    return -1

func _empty(id: int) -> bool:
    return desk.screens.has(id) and feeds.info(id).get("state","") not in ["live","starting"]

func _free(preferred := -1) -> int:
    desk.prepare_screens()
    if _empty(preferred): return preferred
    for id: int in desk._local_ids():
        if id != desk.layout.pending and _empty(id): return id
    for id: int in desk.screens:
        if id != desk.layout.pending and _empty(id):
            desk.screens[id].area = desk.app.db.area
            desk.screens[id].global_transform = desk._default_pose(id)
            return id
    var before: int = desk.selected
    var free: int = desk.add_screen()
    desk.selected = before
    return free

func pick(owner: String) -> void:
    var active := ids(owner)
    var slot: int = desk.selected if desk.selected in active else _front.get(owner,-1)
    if slot not in active: slot = active.front() if active else _free()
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
    var last: int = _front.get(owner,-1)
    desk.focus_screen(last if last in choices else choices[0])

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
    if request.has("token"):
        # The app's open copy already has its link. Only bring it forward.
        var target: Dictionary = find_window(request.token)
        if target and not background and select_computer(target.computer): attach(target.token)
    elif request.has("link"):
        if request.kind == "default_app": _launch_default(request.kind,{"link":request.link},owner,background)
        else: launch(request.kind,owner,false,-1,{"link":request.link,"background":background})
    elif request.has("chrome_file"):
        var path: String = request.chrome_file
        if path.get_extension().to_lower() == "pdf":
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
    if path.get_extension().to_lower()=="pdf": return desk.app.open_system_file(path)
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
    var singleton := shared and browser_app
    var fresh: bool = (extra and not singleton) or target.has("relative") or (not browser_app and args.has("url"))
    var exact := 0 if singleton else int(target.get("instance",-1))
    var used := {}
    for item: Dictionary in windows_at(owner):
        if item.get("kind") == kind:
            var profile := int(item.get("instance",0))
            if not used.has(profile) or not item.has("opener"): used[profile] = item.token
    if not fresh:
        # An explicit restore never opens a different profile, even if that
        # would be the only other running window of the same application.
        if exact < 0:
            for recent: Dictionary in sessions.recent(session_owner):
                if recent.kind == kind and used.has(int(recent.instance)):
                    exact = int(recent.instance)
                    break
            if exact < 0 and used: exact = int(used.keys().min())
            if exact < 0:
                for recent: Dictionary in sessions.recent(session_owner):
                    if recent.kind == kind and Apps.valid(recent):
                        exact = int(recent.instance)
                        break
        if used.has(exact) and not (args.has("url") or args.has("link") or args.has("target") or args.has("new_window")):
            # Opening an app set can collect its profiles in a single view.
            if target.get("together",false):
                var existing := slot_for(used[exact])
                pages.place(existing,pages.at_desk(owner),owner)
                tiles.retile(existing)
            if target.get("background",false): return true
            return select_computer(owner) and attach(used[exact],preferred)
    var reused := not fresh and used.has(exact)
    var slot: int = slot_for(used[exact]) if reused else -1
    if slot < 0: slot = _free(preferred)
    var instance := maxi(exact,0)
    if fresh:
        while used.has(instance): instance += 1
    if browser_app and not shared and not args.has("url") and not args.has("target"):
        args.restore_session = not fresh and window_session.saved_app(owner,kind,instance)
    # Keep the usual shared T3 profile in slot zero. Additional T3 instances
    # use the same numbered profiles as scoped desks so Electron can start them.
    if kind == "t3" and instance > 0: args.shared = false
    var reply: Dictionary = feeds.launch(kind,session_owner,instance,args)
    if reply.has("error"):
        _warn(reply.error)
        return false
    if target.get("background",false):
        if reused: return true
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
    _bound.erase(id)
    _snaps.erase(id)
    _order.erase(id)
    tiles.remove(id)
    pages.forget(id)
    if zoomed == id: zoomed = -1
    if _panel_view == id: _panel_view = -1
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
    if _bound.get(id) != info.token:
        window.clear()
        window.forget(id)
        _bound[id] = info.token
        window.pending_place = places.floating(id)
    if window.id != id: window.open(id,desk.screens[id],info)
    else: window.show()
    return window

func take_display_view(id: int) -> View:
    desk.panel_transition.finish()
    var view: View = _view(id)
    _removed(id)
    views.erase(id)
    _bound.erase(id)
    _snaps.erase(id)
    tiles.remove(id)
    return view

func accept_display_view(view: View, at: Variant, focus: bool) -> void:
    var id := view.id
    views[id] = view
    _bound[id] = feeds.info(id).get("token", "")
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
    var same_layout: bool = showing and mode == OpenMode.DESK and owner == computer \
        and not minimized and not from_palette and layout_name == "floating" \
        and zoomed < 0 and _agent_view < 0 and _panel_view < 0 and fullscreen_id < 0 \
        and pages.number(id) == pages.current() and views.has(id) and views[id].visible \
        and _bound.get(id) == info.get("token") and not _split and not _niri_drag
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
    _panel_view = id if mode == OpenMode.PANEL else -1
    var restore_maximized := mode == OpenMode.DESK and pages.restore_maximized_window(id)
    if mode == OpenMode.AGENT:
        _agent_view = id
        zoomed = id
        fullscreen_id = -1
    elif zoomed != id or mode == OpenMode.PANEL:
        _agent_view = -1
        zoomed = id if restore_maximized else -1
    _front[computer] = id
    remember_focus(id)
    desk.flat = _view(id)
    desk.flat.centered = mode == OpenMode.PANEL
    desk.flat.move_to_front()
    dock.dismiss()
    if same_layout:
        # Raising an already visible floating window changes only its stack
        # order and focus. Keep the other app sizes and transforms intact.
        cancel_preview()
        if old_view != desk.flat: old_view.highlight(false)
        desk.flat.highlight(true)
        refresh_dock()
    else:
        reflow(mode == OpenMode.AGENT)
    desk._pending_focus = info.get("state") == "starting"
    if info.get("state") == "live": desk._keyboard = feeds.focus(id)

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
    showing = false
    _agent_view = -1
    _panel_view = -1
    fullscreen_id = -1
    zoomed = -1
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
            if owner >= 0:
                desk.focus_screen(owner)
                return
            if layout_name == "niri":
                var adjacent := tiles.strip.nearest_visible(id,remaining)
                if adjacent >= 0:
                    desk.focus_screen(adjacent)
                    return
            var layers := stack.get_children()
            layers.reverse()
            for other in layers:
                if other.id in remaining:
                    desk.focus_screen(other.id)
                    return
            desk.focus_screen(remaining[0])
        elif minimized and desk.app.work_focus.active:
            desk.leave(true)
            if not palette.visible and not desk.app.mode: desk.app.open("launcher",{"owner":computer})
        else: desk.leave()
    elif showing: reflow()
    refresh_dock()

# An app set can start several clients before the first frame arrives. Record
# each successful launch, including when the user is already in another app.
# Background clients must never take focus or replace the Resume target.
func _remember_starts() -> void:
    var detached := {}
    var checked := false
    var changed := false
    for token: String in _starting.keys():
        var id := _starting[token]
        var info: Dictionary = feeds.info(id)
        var bound: bool = info.get("token") == token
        if not bound:
            if not checked:
                for window: Dictionary in all_windows(): detached[window.token] = window
                checked = true
            info = detached.get(token,{})
        if info.get("state") == "starting": continue
        _starting.erase(token)
        if info.get("state") != "live": continue
        if bound and desk.mode == desk.Mode.USE and desk.selected == id and belongs(info,computer):
            remember_focus(id)
        elif sessions.remember(info,false): changed = true
    if changed: desk.app.db.remember(true)

func poll() -> void:
    var now := Time.get_ticks_msec()
    if now < _next_check: return
    _next_check = now + 125
    native_windows.poll()
    if _starting: _remember_starts()
    var signature := str(desk.app.modules.crew.app_revision)
    for id: int in feeds.clients:
        var info: Dictionary = feeds.info(id)
        var ended: bool = info.get("state") in ["closed", "error"]
        if native_windows.pictures.has(id):
            if ended: native_windows.forget(id)
            continue
        if ended:
            var focused: bool = showing and desk.mode == desk.Mode.USE and desk.selected == id
            if focused or (views.has(id) and views[id].visible) or (layout_name == "niri" and tiles.frames.has(id)):
                _removed(id)
            continue
        if info.get("minimized",false) and not hidden(id): minimize(id)
        signature += str(id) + str(info.get("token","")) + str(hidden(id)) + str(info.get("title","")) + Apps.presentation_kind(info)
    if signature != _membership:
        _membership = signature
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
    if zoomed not in slots:
        zoomed = -1
        fullscreen_id = -1
    if zoomed != _agent_view: _agent_view = -1
    if _panel_view not in slots: _panel_view = -1
    if fullscreen_id != zoomed: fullscreen_id = -1
    desk.app.sync_world_render()
    # Lay out the entire desk first so snapped and tiled windows keep their
    # size and split ratios even while only one panel is being presented.
    var frames := tiles.calculate(slots)
    var only := zoomed if zoomed >= 0 else _panel_view
    if only >= 0:
        slots = [only]
        tiles.hide_dividers()
    var scrolling := layout_name == "niri" and only < 0
    _set_strip_clip(scrolling)
    for id: int in views:
        if id not in slots: _hide_view(id)
    for id in slots:
        if scrolling and frames.has(id):
            _place_scrolling_view(id,frames[id])
            continue
        var target: Rect2 = frames.get(id,_floating_frame(id))
        if zoomed == id:
            if compact_agent(id): target = _agent_frame()
            else: target = Rect2(Vector2.ZERO,Vector2(get_window().size)) if fullscreen_id == id else room()
        _place_view(id,target,refresh_agent_size,animate)
    if tiled:
        # Preserve the z order of separate floating windows over the tiles.
        for view in stack.get_children():
            if view.visible and not tiles.is_tile(view.id): view.move_to_front()
        if not tiles.is_tile(desk.selected) and views.has(desk.selected): views[desk.selected].move_to_front()
    tiles.draw_dividers()
    refresh_dock()

func _hide_view(id: int) -> void:
    if feeds.cursor.slot == id: feeds.cursor.leave()
    views[id].hide_view()


func _place_view(id: int, target: Rect2, refresh_agent_size: bool, animate: bool) -> void:
    var view = _view(id)
    if id != _panel_view: view.centered = false
    view.highlight(id == desk.selected)
    if view.allocated != target:
        if feeds.cursor.slot == id: feeds.cursor.leave()
        view.assign(target,animate)
    else:
        view.refit(false,refresh_agent_size and compact_agent(id))


func _place_scrolling_view(id: int, frame: Rect2) -> void:
    frame.position.x -= roundf(_scroll_offset)
    var view = views.get(id)
    if not frame.intersects(room()):
        if view and view.visible: _hide_view(id)
        return
    var was_shown: bool = view != null and view.visible
    view = _view(id)
    view.centered = false
    view.highlight(id == desk.selected)
    if not was_shown: stack.move_child(view,0)
    var scale_changed: bool = view.density != density()
    if view.allocated == frame and view.bounds == frame and not scale_changed: return
    if feeds.cursor.slot == id: feeds.cursor.leave()
    if was_shown and view.allocated.size == frame.size and not scale_changed:
        view.move_frame(frame.position)
    elif view.allocated == frame:
        view.refit()
    else:
        view.assign(frame)


func _set_strip_clip(active: bool) -> void:
    stack_clip.clip_contents = active
    if not active:
        if _scroll_tween: _scroll_tween.kill()
        _scroll_strip = null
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
        if _scroll_tween: _scroll_tween.kill()
        _scroll_strip = tiles.strip
        _scroll_offset = tiles.strip.offset
        _scroll_target = _scroll_offset
    _scroll_offset = tiles.strip.clamp_offset(_scroll_offset)
    _animate_scroll(tiles.strip.offset)


func _animate_scroll(target: float) -> void:
    if target == _scroll_target: return
    if _scroll_tween: _scroll_tween.kill()
    _scroll_target = target
    if is_equal_approx(_scroll_offset,target): return
    _scroll_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    _scroll_tween.tween_method(_draw_strip,_scroll_offset,target,.22)


func _draw_strip(value: float) -> void:
    if not showing or _scroll_strip != tiles.strip: return
    var previous := roundf(_scroll_offset)
    _scroll_offset = tiles.strip.clamp_offset(value)
    if roundf(_scroll_offset) == previous: return
    hide_title()
    for id: int in tiles.frames:
        _place_scrolling_view(id,tiles.frames[id])


func strip_input(event: InputEventMouse) -> bool:
    if _niri_drag:
        if event is InputEventMouseMotion:
            tiles.strip.offset = tiles.strip.clamp_offset(_pan_offset + (_pan_from - event.position.x) * density().x)
            _scroll_target = tiles.strip.offset
            _draw_strip(_scroll_target)
        elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE and not event.pressed:
            _niri_drag = false
            var next := tiles.strip.nearest_visible(desk.selected)
            if next >= 0 and next != desk.selected: desk.focus_screen(next)
            elif next >= 0: reflow()
        return true
    if not stack_clip.clip_contents or _split or not event is InputEventMouseButton:
        return false
    if not room().has_point(event.position * density()): return false
    var modified: bool = keys.window_modifier(event)
    if modified and event.button_index == MOUSE_BUTTON_MIDDLE and event.pressed:
        if _scroll_tween: _scroll_tween.kill()
        _niri_drag = true
        _pan_from = event.position.x
        _pan_offset = _scroll_offset
        return true
    var horizontal: bool = event.button_index in [MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]
    var shifted: bool = event.shift_pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]
    if not shifted and not (horizontal and (modified or event.shift_pressed or not hit(event.position))):
        return false
    if event.pressed:
        var right: bool = event.button_index in [MOUSE_BUTTON_WHEEL_RIGHT,MOUSE_BUTTON_WHEEL_DOWN]
        tiles.direction(Vector2.RIGHT if right else Vector2.LEFT,false)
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
    zoomed = -1
    _panel_view = -1
    if tidy and layout_name!="floating": tiles.clear_exceptions()
    if layout_name == "dwindle": ratio = tiles.tree.root_ratio
    _save_layout()
    reflow()

func set_tiled(value: bool) -> void:
    set_layout("tiled" if value else "floating")

func set_ratio(value: float) -> void:
    ratio = clampf(value,.2,.8)
    tiles.tree.root_ratio = ratio
    _save_layout()
    reflow()

func toggle_fullscreen(id: int) -> void:
    feeds.direct.stop()
    fullscreen_id = -1 if fullscreen_id == id else id
    zoomed = id if compact_agent(id) else fullscreen_id
    reflow(false,true)

func zoom(id: int) -> void:
    var was_compact := compact_agent(id)
    _agent_view = -1
    if not showing or id != desk.selected: desk.focus_screen(id)
    zoomed = -1 if zoomed == id and not was_compact else id
    reflow(false,true)

func _floating_frame(id: int) -> Rect2:
    if not _snaps.has(id): return Rect2()
    var bounds := room()
    return Layout.snap(bounds,bounds.position + bounds.size * _snaps[id],1.,tile_gap())

func unsnap(id: int) -> void:
    _snaps.erase(id)

func can_restore_drag(id: int) -> bool:
    return not tiles.is_tile(id) and (_snaps.has(id) or zoomed == id and not compact_agent(id))

func restore_drag(id: int) -> void:
    unsnap(id)
    if fullscreen_id == id:
        feeds.direct.stop()
        fullscreen_id = -1
    if zoomed == id:
        zoomed = -1
        _agent_view = -1
    if _panel_view == id: _panel_view = -1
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
            if not view.visible: continue
            var found: Dictionary = view.hit(point)
            if found: return found
    return {}

func hover_title(front: Dictionary, point: Vector2) -> void:
    if not front or fullscreen_id >= 0 or palette.visible or desk.app.mode=="quick_find":
        hide_title()
        return
    var view = views[front.id]
    var frame: Rect2 = view.bounds
    var pixel: Vector2 = point * view.density
    if view._settle_progress < 1. or view._header > 0. or not frame.has_point(pixel) or pixel.y >= frame.position.y + view._border + TITLE_HOVER_HEIGHT:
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
    var was_split := _split or _niri_drag
    if _niri_drag:
        _niri_drag = false
        if tiles.frames.has(desk.selected):
            tiles.strip.offset = tiles.strip.reveal(desk.selected)
            _animate_scroll(tiles.strip.offset)
    tiles.cancel()
    _guide.hide()
    hide_title()
    return was_split

func _target(id: int, point: Vector2) -> int:
    if stack_clip.clip_contents and not room().has_point(point): return -1
    for slot: int in views:
        if slot != id and tiles.is_tile(slot) and views[slot].visible and views[slot].bounds.has_point(point):
            return slot
    return -1

func preview_title(id: int, point: Vector2, locked: bool) -> void:
    if locked:
        var other := _target(id,point)
        var target: Rect2 = views[other].bounds if other != -1 else Rect2()
        _guide_at(target.intersection(room()) if stack_clip.clip_contents else target)
    else: _guide_at(_snap_preview(point))

func _snap_preview(point: Vector2) -> Rect2:
    if not Config.flag("desktop.layout", "snap_windows", true): return Rect2()
    var frame := room()
    var distance := Config.number("desktop.layout", "snap_distance_px", 24., 4., 72.)
    var radius := maxf(distance * 2. / 3., distance * density().x)
    return Layout.snap(frame,point.clamp(frame.position,frame.end),radius,tile_gap())

func drop_title(id: int, point: Vector2, locked: bool, floating_origin: Vector2) -> void:
    cancel_preview()
    if locked:
        var other := _target(id,point)
        if other == -1: return
        tiles.swap(id,other)
    else:
        var frame := room()
        var snap := _snap_preview(point)
        if snap.has_area(): views[id].remember_floating(floating_origin)
        if snap == frame:
            zoom(id)
        elif snap.has_area():
            var anchor := Vector2(.5,.5)
            if snap.size.x < frame.size.x: anchor.x = 0. if snap.position.x == frame.position.x else 1.
            if snap.size.y < frame.size.y: anchor.y = 0. if snap.position.y == frame.position.y else 1.
            _snaps[id] = anchor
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
    if value and not showing and not palette.visible and not game.mode:
        var choices := pages.members(false)
        if choices:
            var last: int = _front.get(computer,-1)
            desk.focus_screen(last if last in choices else choices[0])
        else:
            game.open("launcher",{"owner":computer})
    if value == game.work_focus.active: return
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


func check_focus() -> void:
    if not showing and not desk.app.mode and not palette.visible:
        set_focus(false)


func covered_slots() -> Array[int]:
    # In flat mode the headset surfaces are already hidden. Avoid uploading
    # other workspaces or windows underneath a fullscreen/zoomed client.
    # Still deliver a first texture for new clients and keep seats responsive.
    var covered: Array[int] = []
    var cover_local: bool = showing or desk.app.work_focus.active
    for id: int in feeds.clients:
        if desk.app.companions.has_app(id):
            if not desk.app.companions.app_visible(id): covered.append(id)
            continue
        if not cover_local or native_windows.pictures.has(id): continue
        if not feeds.texture(id) and not desk.app.work_focus.active: continue
        if not showing or not views.has(id) or not views[id].visible:
            covered.append(id)
    return covered
