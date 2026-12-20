extends RefCounted
## Local game actions. Resolve every handle against current membership before
## acting. Never serialize native window titles, process tokens or paths.
const Apps = preload("res://desktop/linux_apps.gd")
const Tiles = preload("res://desktop/window_tiles.gd")
const DIRECTIONS := {"left":Vector2.LEFT,"right":Vector2.RIGHT,"up":Vector2.UP,"down":Vector2.DOWN}
const PAGE := ["offset","limit"]
const FIELDS := {
    "puffin_workspace":PAGE,
    "puffin_list_apps":PAGE+["query","refresh"],
    "puffin_open_app":["app","desk","new_window","url","background"],
    "puffin_set_workspace":["desk","browser","layout","ratio","workspace","focus_mode"],
    "puffin_window":["window","action","workspace","follow"],
    "puffin_position_window":["window","x","y","width","height"],
    "puffin_app_set":["action","apps","layout"],
    "puffin_close_window":["window"],
    "puffin_open_panel":["panel"],
    "puffin_ui":PAGE,
    "puffin_control":["id","value","search"]
}
const PANELS := ["island","back","phone","apps","windows","quick_find","launcher","shortcuts","projects","settings",
    "style","tuner","sound_detail","bag","build","camera","album","islands","devices","media",
    "keypad","chats","codex_tasks","help","patterns","board","agent_access"]
const EDGES := {"left":Vector2(0,.5),"right":Vector2(1,.5),"top_left":Vector2.ZERO,
    "top_right":Vector2.RIGHT,"bottom_left":Vector2.DOWN,"bottom_right":Vector2.ONE}
const INVALID := {"error":"Invalid desktop arguments."}

static func _valid(tool: String, args: Dictionary) -> bool:
    for key in args:
        if key not in FIELDS[tool]: return false
        var v = args[key]
        match key:
            "apps":
                if not v is Array or v.is_empty(): return false
                var seen := {}
                for kind in v:
                    if not kind is String or kind.length()>36 or seen.has(kind) or not Apps.available(kind): return false
                    seen[kind] = true
            "x","y","width","height":
                if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v) or v!=int(v): return false
                if key=="width" and not (160 <= v and v <= 8192): return false
                if key=="height" and not (90 <= v and v <= 4320): return false
                if key in ["x","y"] and not (0 <= v and v <= 32768): return false
            "workspace":
                if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v) or v!=int(v) or not (1 <= v and v <= 10): return false
            "focus_mode","follow","refresh","new_window","background":
                if not v is bool: return false
            "limit","offset","ratio","value":
                if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(v): return false
                if key=="limit" and not (1 <= v and v <= 50 and int(v)==v): return false
                if key=="offset" and not (0 <= v and v <= 1000000 and int(v)==v): return false
                if key=="ratio" and not (.2 <= v and v <= .8): return false
                if key=="value" and absf(v)>10000.: return false
            _:
                if not v is String or v.length()>1000 or (not v and key!="search"): return false
                if v != v.strip_escapes(): return false
                if key in ["app","query"] and v.length() > 160: return false
                if key == "search" and v.length()>100: return false
                if key in ["window","id"] and (v.length()!=24 or not v.is_valid_hex_number(false)):return false
                if key == "desk" and v.length()>24: return false
    return true

static func call_tool(game, tool: String, args: Dictionary) -> Dictionary:
    if not FIELDS.has(tool): return {}
    if not _valid(tool,args): return INVALID
    if not game.modules.has("app_library"): return {"error":"Open the Linux island to use the app library."}
    var desk = game.monitors
    var space = desk.workspace
    if tool == "puffin_workspace": return _workspace(game,space,args)
    if tool == "puffin_list_apps": return _apps(game,space,args)
    if space.palette.visible and tool in ["puffin_ui","puffin_control"]:
        return {"error":"Dismiss the launcher or shortcuts panel with puffin_open_panel back first."}
    if tool == "puffin_ui": return game.modules.agent_access.inspect(args)
    if game._choosing_file(): return {"error":"Finish choosing a file first."}
    if (game.mode == "build" and game.builder.has_gesture()) or not desk._pressed_keys.is_empty():
        return {"error":"Finish the current gesture or key press first."}
    if game.carry.source or desk.spatial.busy() or desk.mode == desk.Mode.EDIT or space._split or desk._held or desk.flat._drag or desk.flat._button_down:
        return {"error":"Finish dragging, editing screens or clicking first."}
    if tool == "puffin_control": return game.modules.agent_access.operate(args)
    if game.mode and game.mode not in ["app_library","computer"] and not _allows_panel(game,game.mode):
        return {"error":"Finish the current island action first."}
    if game.mode in ["build","patterns","keypad","board"] and not (tool=="puffin_open_panel" and args.get("panel") in ["island","back"]):
        return {"error":"Return from the editor first."}
    if tool == "puffin_open_panel": return _panel(game,args.get("panel",""))
    if space.palette.has_query():
        return {"error":"Finish searching or dismiss the launcher with puffin_open_panel back first."}
    if tool == "puffin_app_set": return _app_set(game,space,args)
    if tool in ["puffin_window","puffin_close_window","puffin_position_window"]:
        return _window(game,space,args,tool)
    var owner: String = space.computer
    var id: String = args.get("desk","current")
    if id != "current":
        var owners := _desks(game,space)
        var index := owners.find_custom(func(d):return _desk_id(game,d)==id)
        if index < 0: return {"error":"Choose a desk ID from puffin_workspace."}
        owner = owners[index]
    if tool == "puffin_open_app": return _launch(game,space,owner,args)
    return _set_workspace(game,space,owner,args)

static func _desks(game,space) -> Array[String]:
    var owners: Array[String] = [""]
    for key: String in game.db.projects:
        for owner: String in space.sessions.choices(key): owners.append(owner)
    for info in space.all_windows():
        if info.computer not in owners: owners.append(info.computer)
    return owners

static func _desk_id(game,owner: String) -> String:
    if not owner: return "personal"
    return preload("res://desktop/agent_world.gd")._token(game.db,"desk/"+owner)

static func _rect(bounds: Rect2) -> Dictionary:
    return {"x":roundi(bounds.position.x),"y":roundi(bounds.position.y),
        "width":roundi(bounds.size.x),"height":roundi(bounds.size.y)}

static func _item(game,space,info: Dictionary) -> Dictionary:
    var slot: int = space.slot_for(info.token)
    var row := {"id":str(info.token).sha256_text().left(24),"app":info.kind,"instance":int(info.instance)+1,
        "desk":_desk_id(game,info.computer),"state":Apps.status(info,slot>=0).to_lower(),
        "focused":slot>=0 and game.feeds.active==slot}
    if slot>=0:
        row.screen = slot+1
        row.spatial = game.monitors.screens[slot].is_visible_in_tree()
        row.maximized = space.showing and space.zoomed==slot
        row.fullscreen = space.showing and space.fullscreen_id==slot
        row.workspace = space.pages.number(slot)
        row.floating = not space.tiles.is_tile(slot) if info.computer==space.computer else _layout(game,info.computer)=="floating" or space.tiles.is_floated(slot)
        row.resizable = info.get("resizable",false)
        if space.showing and space.views.has(slot) and space.views[slot].is_visible_in_tree():
            row.frame = _rect(space.views[slot].bounds)
            row.content = _rect(space.views[slot].display_rect)
    return row

static func _layout(game, owner: String) -> String:
    return game.monitors.workspace.layout_for(owner)

static func _current_panel(game,space) -> String:
    if space.palette.visible: return "launcher" if space.palette.kind=="launcher" else "shortcuts"
    return game.mode if game.mode else game.monitors.Mode.keys()[game.monitors.mode].to_lower()

static func _workspace(game,space,args: Dictionary) -> Dictionary:
    var owners := _desks(game,space)
    var start := int(args.get("offset",0))
    var end := start+int(args.get("limit",25))
    var windows := []
    for info: Dictionary in space.all_windows(): windows.append(_item(game,space,info))
    var result := {"desk":_desk_id(game,space.computer),"desks":[],"total":owners.size(),
        "panel":_current_panel(game,space),"workspace":space.pages.current(),"focus_mode":game.work_focus.active,
        "layout":space.layout_name,"ratio":space.ratio,"work_area":_rect(space.room()),
        "windows":windows,"browser":space.browser(space.computer)}
    for owner in owners.slice(start,end):
        var key: String = space.sessions.corner(owner)
        var info := {"id":_desk_id(game,owner),"current":owner==space.computer,
            "corner":game.db.projects.keys().find(key)+1 if owner else 0,
            "physical":space.sessions.linked(owner),"browser":space.browser(owner),
            "workspace":space.pages.at_desk(owner),"layout":_layout(game,owner)}
        if key and game.db.projects.has(key):
            info.app_set = _saved_set(game,key)
        if game.modules.agent_access.enabled: info.label = space.title(owner).left(120)
        result.desks.append(info)
    if end<owners.size(): result.next_offset=end
    return result

static func _apps(game,space,args: Dictionary) -> Dictionary:
    var library = game.modules.app_library
    if args.get("refresh",false): library.refresh()
    var list := Apps.matches(args.get("query",""))
    var start := int(args.get("offset",0))
    var end := start+int(args.get("limit",25))
    var results := []
    for item in list.slice(start,end):
        results.append({"id":item[0],"name":Apps.display_name(item[0])})
    var result := {"apps":results,"total":list.size(),"pending":library.pending,"browser":space.browser(space.computer)}
    if library.problem: result.warning = library.problem
    if end<list.size(): result.next_offset=end
    return result

static func _launch(game,space,owner: String,args: Dictionary) -> Dictionary:
    var name: String = args.get("app","").strip_edges().to_lower()
    if not name: return INVALID
    var kind := name
    if not Apps.available(kind):
        var hits := Apps.entries().filter(func(a):return Apps.display_name(a[0]).to_lower()==name)
        if hits.size()!=1: return {"error":"Choose a unique app ID from puffin_list_apps."}
        kind = hits[0][0]
    var options := {}
    if args.has("url"):
        if kind not in ["firefox","chrome"] or not (args.url.begins_with("https://") or args.url.begins_with("http://")): return INVALID
        options.url = args.url
    var slot := -1
    if args.get("background",false):
        if kind not in ["firefox","chrome"] or not args.get("new_window",false) or game.monitors.layout.pending>=0: return INVALID
        slot = space._free()
        options.background = true
    if not space.launch(kind,owner,args.get("new_window",false),slot,options):
        return {"error":"Launch unavailable. Check the app, address and computer in puffin_workspace."}
    var info: Dictionary = game.feeds.info(slot if slot>=0 else game.monitors.selected)
    if options.get("background",false) and not space.belongs(info,owner):
        for candidate: Dictionary in space.windows_at(owner):
            if candidate.kind == kind:
                info = candidate
                break
    if info.get("kind")!=kind or not space.belongs(info,owner): return {"error":"Check the computer in puffin_workspace."}
    return _item(game,space,info)

static func _set_workspace(game,space,owner: String,args: Dictionary) -> Dictionary:
    if not args or args.get("layout","dwindle") not in Tiles.MODES: return INVALID
    if args.has("browser") and (args.browser not in ["chrome","firefox"] or not Apps.available(args.browser)):
        return {"error":"Choose an installed browser, chrome or firefox."}
    if game.mode and (args.has("workspace") or args.get("focus_mode",false)):
        return {"error":"Return from the current panel before changing workspaces or entering Focus."}
    if owner!=space.computer:
        if game.mode: game.close_all()
        space.palette.dismiss(false)
        game.monitors.leave(args.has("workspace") or args.get("focus_mode",false))
        if not space.select_computer(owner):
            space.check_focus()
            return {"error":"Could not switch to this desk."}
    if args.has("workspace"): space.pages.go(int(args.workspace))
    if args.has("browser"): space.set_browser(owner,args.browser)
    if args.has("layout"): space.set_layout(args.layout)
    if args.has("ratio"): space.set_ratio(args.ratio)
    if args.has("focus_mode"): space.set_focus(args.focus_mode)
    return {"desk":_desk_id(game,space.computer),"browser":space.browser(space.computer),
        "layout":space.layout_name,"ratio":space.ratio,"workspace":space.pages.current(),"focus_mode":game.work_focus.active}

static func _saved_set(game,key: String) -> Dictionary:
    var corner = game.modules.studio.workspaces
    var kinds: Array = corner._set_for(key)
    if not kinds: return {}
    return {"apps":kinds,"layout":Tiles.saved_mode(game.db.projects[key].app_set)}

static func _app_set(game,space,args: Dictionary) -> Dictionary:
    var key: String = space.sessions.corner(space.computer)
    if not key or not game.db.projects.has(key): return {"error":"Select a work corner desk first."}
    var corner = game.modules.studio.workspaces
    if args.get("action")=="save":
        var layout: String = args.get("layout",space.layout_name)
        if not args.has("apps") or layout not in Tiles.MODES: return INVALID
        if not corner.store_set(key,args.apps,layout): return {"error":"Could not save the app set."}
        if game.mode in ["computer","projects"]: game.redraw()
        return _saved_set(game,key)
    if args.get("action")!="open" or args.size()!=1: return INVALID
    var saved := _saved_set(game,key)
    if not saved: return {"error":"Save an app set first."}
    if saved.apps.any(func(kind):return not Apps.available(kind)):
        return {"error":"Refresh the app list or edit the set to replace unavailable apps."}
    var opened: Array = corner.open_set(key,space.computer)
    if not opened: return {"error":"Unable to open the set. Check this corner’s folder and apps."}
    return {"opened":opened,"complete":opened.size()==saved.apps.size()}

static func _window(game,space,args: Dictionary,tool: String) -> Dictionary:
    var action: String = args.get("action","")
    if tool == "puffin_close_window": action = "close"
    elif tool == "puffin_position_window":
        if not args.has("x") or not args.has("y") or args.has("width")!=args.has("height"): return INVALID
        if not space.room().has_point(Vector2(args.x,args.y)): return {"error":"Choose a point inside work_area."}
        action = "position"
    elif action=="move_workspace":
        if not args.has("workspace"): return INVALID
    elif args.has("workspace") or args.has("follow"): return INVALID
    elif action not in ["focus","minimize","maximize","restore","spatial","detach","toggle_float","toggle_split","fullscreen"] and action not in EDGES:
        if not (action.begins_with("focus_") or action.begins_with("move_")) or action.get_slice("_",1) not in DIRECTIONS or action.count("_")!=1:
            return INVALID
    var desk = game.monitors
    if action == "spatial" and not desk.spatial_available():
        return {"error":"Enable VR Headset in Settings → Integrations → Plugins to use 3D app screens."}
    for info: Dictionary in space.all_windows():
        if str(info.token).sha256_text().left(24)!=args.get("window"): continue
        var id: int = space.slot_for(info.token)
        if id<0 and action!="focus": return {"error":"Focus the detached window first."}
        if action=="detach":
            desk.remove_screen(id)
            return {"detached":space.slot_for(info.token)<0}
        if action=="position" and (info.state!="live" or (args.has("width") and not info.get("resizable",false))):
            return {"error":"Choose a live app. Only resizable clients accept a new size."}
        if action=="minimize":
            if info.computer!=space.computer: return {"error":"Switch to that desk first."}
            space.minimize(id)
            return {"minimized":space.hidden(id)}
        if not space.attach(info.token): return {"error":"No free screen. Check puffin_workspace."}
        id = space.slot_for(info.token)
        if id<0 or desk.selected!=id: return {"error":"Window unavailable."}
        match action:
            "close":
                var result: Dictionary = game.feeds.close_app(id)
                return {"error":"Could not request normal close."} if result.has("error") else {"close_requested":true}
            "spatial": desk.show_in_world(id)
            "move_workspace":
                space.pages.go(int(args.workspace),true,args.get("follow",true))
            "toggle_float": space.tiles.toggle_float(id)
            "toggle_split":
                space.tiles.flip(id)
            "fullscreen":
                if space.fullscreen_id!=id: space.toggle_fullscreen(id)
            "focus_left","focus_right","focus_up","focus_down","move_left","move_right","move_up","move_down":
                if not space.tiles.direction(DIRECTIONS[action.get_slice("_",1)],action.begins_with("move_")):
                    return {"error":"No available window or space in that direction."}
                id = desk.selected
            "position":
                if not space.showing or not space.views.has(id): return {"error":"Focus the window first."}
                var pixels := Vector2i(args.get("width",0),args.get("height",0))
                space.unsnap(id)
                space.set_tiled(false)
                if not space.views[id].place_floating(Vector2(args.x,args.y),pixels):
                    return {"error":"Wait for the window to finish opening, then check its size."}
            "maximize":
                if space.zoomed!=id: space.zoom(id)
            "restore":
                if space.zoomed==id: space.zoom(id)
                if space._snaps.has(id):
                    space.unsnap(id)
                    space.reflow()
                    space.places.save_flat(id,space.views[id].bounds.position,desk.screens[id].pixels)
            "focus": pass
            _:
                space.set_tiled(false)
                var room: Rect2 = space.room()
                space.drop_title(id,room.position+room.size*EDGES[action],false)
                space.places.save_flat(id,space.views[id].bounds.position,desk.screens[id].pixels)
        return _item(game,space,game.feeds.info(id))
    return {"error":"Choose an open window ID from puffin_workspace."}

static func _allows_panel(game, panel: String) -> bool:
    if panel in PANELS: return true
    for pages: Array in game.plugins.call_hook(&"agent_panels"):
        if panel in pages: return true
    return false

static func _panel(game,panel: String) -> Dictionary:
    if not _allows_panel(game,panel): return INVALID
    if game.mode == "keypad" and game.modules.keypad.dirty():return {"error":"Finish editing desk keys first."}
    var space = game.monitors.workspace
    if space.palette.visible and panel not in ["launcher","shortcuts"]:
        space.palette.dismiss(panel=="back")
        if panel=="back": return {"panel":_current_panel(game,space)}
    match panel:
        "launcher","shortcuts":
            if game.mode: game.close_all()
            if game.monitors.mode == game.monitors.Mode.PICK: game.monitors.leave()
            space.palette.open("keys" if panel=="shortcuts" else "launcher")
        "back":
            if game.mode: game.back()
            elif game.monitors.is_focused(): game.monitors.leave()
        "island":
            if game.mode: game.close_all()
            game.monitors.leave()
        "apps": game.open("app_library")
        "windows": game.open_desktop()
        _:
            if panel not in ["phone","build"] and not game.pages.has(panel): return {"error":"That panel is unavailable."}
            game.open(panel)
    return {"panel":_current_panel(game,space)}
