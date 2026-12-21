extends Node
## Linux-only additions to the Work corners card. Inspecting a corner never
## changes the active one. Opening an app or choosing a desk does.
const U = preload("res://ui/paint.gd")
const Apps = preload("res://desktop/linux_apps.gd")
const Tiles = preload("res://desktop/window_tiles.gd")
const PRESETS = {
    "Browse":["firefox"],
    "Research":["firefox","editor"],
    "Develop":["t3","terminal"],
    "Review":["firefox","t3"]
}
var studio
var app
var db
var space
var sessions
var _snapshot := []
var _with_apps := {}
var _preset_key := ""
var _chosen: Array = []
var _layout := "dwindle"
var _preview: VBoxContainer
var _save_button: Button

func setup(host, manager) -> void:
    studio = host
    app = host.app
    db = host.db
    space = app.monitors.workspace
    sessions = preload("res://plugins/bundled/work_corners/desktop_profiles.gd").new()
    sessions.setup_for(host)
    manager.register_page(studio.ID,"corner_desks",desks)
    manager.register_page(studio.ID,"corner_preset",preset)
    manager.register_page(studio.ID,"corner_settings",settings)

func refresh() -> void:
    set_snapshot(space.all_windows())

func set_snapshot(windows: Array) -> void:
    _snapshot = windows
    _with_apps.clear()
    for info: Dictionary in _snapshot:
        _with_apps[sessions.corner(info.computer)] = true
    for profile: Dictionary in sessions.records.values():
        if profile.get("recent",[]): _with_apps[profile.corner] = true

func count_for(key: String) -> int:
    return _snapshot.filter(func(info): return sessions.owns(info,key)).size()

func _profile_hint(owner: String) -> String:
    return space.title(owner) + "\n" + sessions.description(owner)

func details(parent: Control, key: String) -> void:
    var owner: String = sessions.preferred(key)
    var row := U.row(parent,U.SM)
    var button := U.button(row,"",app.open.bind("corner_desks",{"key":key}),U.SEA,U.DARK,"",U.HERO,0)
    U.stretch(button)
    button.name = "CornerDesks"
    button.accessibility_name = "Choose a computer"
    button.tooltip_text = "Choose where apps open\n"+_profile_hint(owner)
    var label := U.row(button,U.GAP)
    U.fill(label,U.GAP)
    U.glyph(label,"laptop",U.ICON_MD,U.DARK)
    var info := U.stretch(U.col(label,U.TIGHT,BoxContainer.ALIGNMENT_CENTER))
    U.trim(U.txt(info,space.title(owner),U.SMALL,U.DARK,U.HEAVY))
    U.trim(U.txt(info,sessions.location(owner),U.CAPTION,U.PINE,U.REGULAR))
    U.glyph(label,"down",U.ICON_SM,U.DARK)
    var count := count_for(key)
    var chat_count: int = db.projects[key].get("chats",{}).size()
    var browse := count > 0 or _has_recent(key)
    var caption := "%d window%s" % [count,"" if count == 1 else "s"] if count else ("Recent" if browse else "Apps")
    var windows := U.button(row,caption,
        app.open.bind("quick_find",{"filter":"Windows","corner":key}) if browse else studio.switch_to.bind(key,"app_library",{"owner":sessions.portable(key)}),
        U.MINT,U.PINE,"split",U.HERO,U.MD,U.R_CARD,U.SMALL)
    windows.name = "CornerWindows"
    windows.tooltip_text = "Find open, minimized and recent apps across this corner’s desks"
    var chats := U.button(row,"%d chat%s" % [chat_count,"" if chat_count == 1 else "s"] if chat_count else "Pip chat",
        studio.switch_to.bind(key,"chats" if chat_count else "codex"),U.FOG,U.PINE,"agent",U.HERO,U.MD,U.R_CARD,U.SMALL)
    chats.name = "CornerChats"
    chats.tooltip_text = "Pip chats with Codex in "+db.projects[key].name+"    Ctrl + J"

func _setting(parent: Control, title: String, subtitle: String, icon: String, id: String, target: String, params: Dictionary) -> void:
    var button := U.button(parent,"",app.open.bind(target,params),U.WHITE,U.PINE,"",U.ROW_SM,0,U.R_CONTROL)
    button.name = "Settings" + id
    button.tooltip_text = subtitle
    button.accessibility_name = title+"  ·  "+subtitle
    U.stretch(button)
    var row := U.row(button)
    U.fill(row,U.MD)
    U.glyph(row,icon,U.ICON,U.PINE)
    var labels := U.stretch(U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER))
    U.trim(U.txt(labels,title,U.BODY,U.INK,U.HEAVY))
    U.trim(U.txt(labels,subtitle,U.SMALL,U.SOFT,U.REGULAR))
    U.glyph(row,"right",U.ICON_SM,U.PINE)

func settings(params: Dictionary) -> void:
    var key: String = params.key
    var project: Dictionary = db.projects[key]
    var owner: String = sessions.preferred(key)
    var root: VBoxContainer = app.ui.window("Corner settings",850,782,project.name)
    root.get_parent().name = "WorkspaceSettings"
    var shared := U.col(root,U.SNUG)
    U.txt(shared,"Shared by every desk in this corner",U.LEAD,U.DARK,U.HEAVY)
    _setting(shared,"Project and notes",db.project_path_label(project.path),"folder","Project","corner_form",{"key":key})
    var kinds := _set_for(key)
    var group := "Choose apps to open together"
    if kinds:
        var mode := Tiles.saved_mode(project.app_set).capitalize()
        group = _set_label(kinds)+"  ·  "+mode+"  ·  "+" + ".join(kinds.map(func(k):return Apps.choice(k)[1]))
    _setting(shared,"App set",group,"split","Preset","corner_preset",{"key":key})
    _setting(shared,"Desk keys","Customize the nine shortcuts on this corner’s keypads","grid","Keys","keypad",{"corner":key,"edit":true})
    var model: String = project.get("model","")
    var effort: String = project.get("effort","")
    var agent := (model if model else "Codex default")+"  ·  "+(effort.capitalize()+" effort" if effort else "Default effort")
    _setting(shared,"Pip model and effort",agent+"  ·  Applies to the next message","agent","Model","models",{"corner":key})
    U.wrap(U.txt(shared,"Pip shares this folder and its chats across desks. One task can run in each corner. Edits need your permission for that message.",U.SMALL,U.SOFT,U.REGULAR))
    var desk := U.col(root,U.SNUG)
    U.txt(desk,"On this computer",U.LEAD,U.DARK,U.HEAVY)
    var mode_text: String = space.layout_for(owner).capitalize()
    _setting(desk,space.title(owner),sessions.location(owner)+"  ·  "+mode_text+"  ·  Choose computer","laptop","Desk","corner_desks",{"key":key})
    var profiles := "This computer keeps its own app profiles." if sessions.scoped(owner) else "This desktop uses the shared app profiles."
    U.wrap(U.txt(desk,profiles+" Window names, positions and the current layout follow this desk.",U.SMALL,U.SOFT,U.REGULAR))
    var note := U.sheet(root,U.SEA,U.R_CONTROL,U.LG,U.MD)
    U.wrap(U.txt(note,"All corners use your Linux account and command-line logins. Projects with overlapping folders can change the same files.",U.SMALL,U.DARK))

func _has_recent(key: String) -> bool:
    for owner in sessions.choices(key):
        if sessions.recent(owner): return true
    return false

func desks(params: Dictionary) -> void:
    var key: String = params.key
    var current: String = sessions.preferred(key)
    var root = app.ui.window("Choose a computer",747,643,db.projects[key].name+"  ·  Choose where this corner opens its apps.")
    var list := U.stretch(U.col(U.scroll(root),U.SM))
    refresh()
    for owner: String in sessions.choices(key):
        var selected := current == owner
        var choice := U.button(list,"",_choose_desk.bind(key,owner),U.FACE,U.INK,"",U.ROW_LG,0,U.R_CONTROL)
        U.set_choice(choice,selected,false)
        U.stretch(choice)
        choice.set_meta("owner",owner)
        choice.tooltip_text = _profile_hint(owner)
        choice.accessibility_name = space.title(owner) + (", selected" if selected else "")
        var row := U.row(choice)
        U.fill(row,U.MD)
        U.texture(row,U.Art.icon("computer",studio._accent(key)),U.BADGE)
        var desc := U.stretch(U.col(row,0,BoxContainer.ALIGNMENT_CENTER))
        U.trim(U.txt(desc,space.title(owner),U.LEAD,U.ACTIVE_INK if selected else U.INK,U.HEAVY))
        U.trim(U.txt(desc,sessions.location(owner),U.SMALL,U.ACTIVE_INK if selected else U.SOFT,U.REGULAR))
        var count := _snapshot.filter(func(i): return space.belongs(i,owner)).size()
        U.badge(row,"%d open" % count,U.WHITE if selected else U.FOG,U.HEADING_INK)
        U.glyph(row,"check" if selected else "right",U.ICON,U.ACTIVE_INK if selected else U.HEADING_INK)
    U.wrap(U.txt(root,"Physical computers keep their own app profiles. Portable desktops share profiles across corners. The project folder, Pip chats and board follow the corner.",U.BODY,U.SOFT,U.REGULAR))
    U.button(root,"Build another workstation",studio.build_corner.bind(key),U.MINT,U.PINE,"build",U.LARGE)

func _choose_desk(key: String, owner: String) -> void:
    if not studio._wake(key) or sessions.corner(owner) != key: return
    sessions.choose(owner)
    studio.switch_to(key,"projects",{"view":key})

# Resolve the card, Quick find and keyboard actions from the same snapshot.
# Prefer an open window on the chosen desk, then its most recent profile.
func plan(key: String, saved: Dictionary) -> Dictionary:
    # Opening search must not allocate a portable profile for every project
    # the player has ever created, or scan every object per unused project.
    if not _with_apps.has(key) and not Apps.valid(saved):
        return {"page":"linux_set","verb":"Open"} if _set_for(key) else {}
    var saved_owner: String = saved.get("owner","")
    var owner: String = saved_owner if sessions.corner(saved_owner) == key else sessions.preferred(key)
    var available := _snapshot.filter(func(w): return space.belongs(w,owner))
    var choices: Array = sessions.recent(owner).duplicate()
    if saved.get("owner") == owner and Apps.valid(saved): choices.push_front(saved)
    var last: Dictionary = {}
    for pick: Dictionary in choices:
        if not Apps.valid(pick): continue
        if not available:
            last = pick
            break
        for live in available:
            if live.kind == pick.kind and int(live.instance) == int(pick.instance):
                last = live
                break
        if last: break
    if not last and available: last = available[0]
    if last:
        return {"page":"linux_window","owner":owner,"kind":last.kind,"instance":int(last.instance),
            "verb":"Resume" if available else "Reopen"}
    if _set_for(key): return {"page":"linux_set","verb":"Open"}
    return {}

func _set_for(key: String) -> Array:
    var kinds := []
    for kind in db.projects[key].get("app_set",{}).get("apps",[]):
        if kind is String and (Apps.TERMS.has(kind) or Apps.desktop_id(kind)) and kind not in kinds: kinds.append(kind)
    return kinds

func _set_label(kinds: Array) -> String:
    for label in PRESETS:
        if PRESETS[label] == kinds: return label
    return "Custom" if kinds else "Choose apps"

func preset_bar(parent: Control, key: String) -> void:
    var row := U.row(parent,U.SM)
    var kinds := _set_for(key)
    var title := _set_label(kinds) + " set" if kinds else "Set up apps"
    var choose := U.button(row,title,app.open.bind("corner_preset",{"key":key}),U.FOG,U.PINE,"settings", U.TOOL)
    U.stretch(choose)
    choose.name = "CornerPreset"
    choose.tooltip_text = "Choose the apps and layout to open together"
    if kinds:
        var button := U.button(row,"Open set",open_set.bind(key),U.MINT,U.PINE,"split", U.TOOL)
        button.name = "OpenSet"
        button.tooltip_text = " + ".join(kinds.map(func(kind): return Apps.choice(kind)[1]))
    U.button(row,"Files",studio.switch_to.bind(key,"drawer"),U.FOG,U.PINE,"folder", U.TOOL).name = "CornerFiles"
    U.button(row,"Board",studio.switch_to.bind(key,"board"),U.FOG,U.PINE,"pin", U.TOOL).name = "CornerBoard"
    if db.projects[key].get("chats",{}):
        U.button(row,"Pip chat",studio.switch_to.bind(key,"codex"),U.FOG,U.PINE,"agent", U.TOOL).name = "CornerPip"

func preset(params: Dictionary) -> void:
    _preset_key = params.key
    app.modules.app_library.refresh()
    var project: Dictionary = db.projects[_preset_key]
    _chosen = _set_for(_preset_key)
    _layout = Tiles.saved_mode(project.get("app_set",{}))
    var root = app.ui.window("App set",785,806,project.name+"  ·  Choose what opens together on this corner’s selected desk.")
    _preview = U.col(root,U.MD)
    U.stretch(_preview,true)
    var footer := U.row(root,U.SM)
    U.button(footer,"Cancel",app.back,U.FOG,U.INK,"",U.LARGE)
    U.gap(footer)
    if project.has("app_set"):
        U.button(footer,"Remove set",_save.bind(true),U.WHITE,U.PINE,"trash", U.ACTION)
    _save_button = U.button(footer,"Save set",_save.bind(false),U.PINE,U.WHITE,"check",U.LARGE)
    _save_button.name = "SaveSet"
    _redraw()

func _redraw() -> void:
    var prior := _preview.find_child("AppSetList",true,false) as ScrollContainer
    var offset := prior.scroll_vertical if prior else 0
    U.clear(_preview)
    U.txt(_preview,"Start with a preset",U.BODY,U.INK,U.HEAVY)
    var presets := U.row(_preview,U.SNUG)
    for label in PRESETS:
        var active: bool = PRESETS[label] == _chosen
        var button := U.button(presets,label,_use.bind(label),U.MINT if active else U.WHITE,U.PINE,"check" if active else "",U.ACTION,U.SM,U.R_CONTROL,U.SMALL)
        button.name = "Preset"+label
        U.stretch(button)
    U.txt(_preview,"Choose apps",U.BODY,U.INK,U.HEAVY)
    var scroll := U.scroll(_preview,149.)
    scroll.name = "AppSetList"
    var choices := U.stretch(U.grid(scroll,4,U.SM))
    scroll.set_deferred("scroll_vertical",offset)
    var choices_here := Apps.entries()
    for kind: String in _chosen:
        if not Apps.available(kind): choices_here.push_front(Apps.choice(kind))
    for item in choices_here:
        if item[0] == "animation": continue
        var active: bool = item[0] in _chosen
        var chip := U.button(choices,"",_toggle.bind(item[0]),U.MINT if active else U.WHITE,U.PINE,"",U.ROW_SM,0,U.R_CONTROL)
        U.stretch(chip)
        chip.name = "Set"+item[0].capitalize()
        chip.accessibility_name = item[1]
        chip.tooltip_text = item[1] if Apps.available(item[0]) else "Unavailable. Click to remove this saved shortcut."
        var row := U.row(chip,U.SNUG)
        U.fill(row,U.GAP)
        U.texture(row,app.ui.badge(item[2]),U.ICON_XL)
        var caption := U.wrap(U.txt(row,item[1] if Apps.available(item[0]) else "Unavailable",U.SMALL))
        caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        caption.max_lines_visible = 2
        if active: U.glyph(row,"check",U.ICON_SM,U.PINE)
    U.txt(_preview,"Window layout",U.BODY,U.INK,U.HEAVY)
    var modes := U.row(_preview,U.SM)
    for layout: String in ["dwindle","tiled","floating","niri"]:
        var name_text := layout.capitalize()
        var icon: String = {"dwindle":"dwindle","tiled":"split","floating":"copy","niri":"niri"}[layout]
        var mode := U.button(modes,name_text,_mode.bind(layout),U.MINT if layout == _layout else U.WHITE,U.PINE,icon,U.ACTION,U.GAP,U.R_CONTROL,U.SMALL)
        mode.name = "Preset"+name_text
        U.stretch(mode)
    var owner: String = sessions.preferred(_preset_key)
    var box := U.col(U.sheet(_preview,U.WHITE,U.R_CARD,U.LG,U.MD),U.XS)
    U.trim(U.txt(box,"On "+space.title(owner),U.BODY,U.INK,U.HEAVY))
    var names := " + ".join(_chosen.map(func(kind): return Apps.choice(kind)[1]))
    U.trim(U.txt(box,names if names else "Choose at least one app.",U.BODY,U.PINE)).tooltip_text = names
    U.wrap(U.txt(box,"Open set reuses running windows and leaves your other work open. Agents wait for you to send a prompt. Saving a set only changes this corner.",U.SMALL,U.SOFT,U.REGULAR))
    _save_button.disabled = _chosen.is_empty()

func _use(label: String) -> void:
    _chosen = PRESETS[label].duplicate()
    _layout = "dwindle" if _chosen.size()>1 else "floating"
    _redraw()

func _mode(layout: String) -> void:
    _layout = layout
    _redraw()

func _toggle(kind: String) -> void:
    if kind in _chosen: _chosen.erase(kind)
    else: _chosen.append(kind)
    _redraw()

func store_set(key: String, kinds: Array, layout: String) -> bool:
    if layout not in Tiles.MODES: return false
    var before: Dictionary = db.projects[key].duplicate()
    if kinds: db.projects[key].app_set = {"apps":kinds.duplicate(),"layout":layout,"tiled":layout!="floating"}
    else: db.projects[key].erase("app_set")
    if db.persist("projects",db.projects): return true
    db.projects[key] = before
    return false

func _save(remove: bool) -> void:
    if not store_set(_preset_key,[] if remove else _chosen,_layout):
        app.toast(db.warning,"help")
        return
    var title: String = db.projects[_preset_key].name
    app.back()
    app.toast("App set removed" if remove else "App set saved for "+title,"work")

# Linux desk keys can start one browser with several tabs and optionally
# keep Mousepad beside it.
func desk_set_action(parent: Control, key: String, owner: String) -> void:
    if _set_for(key):
        U.button(parent,"Open set",open_set.bind(key,owner),U.MINT,U.PINE,"split", U.TOOL).name="DeskOpenSet"
    else:
        U.button(parent,"Set up apps",app.open.bind("corner_preset",{"key":key}),U.WHITE,U.PINE,"settings", U.TOOL).name="DeskPreset"

func open_set(key: String, owner := "") -> Array:
    var saved := _set_for(key)
    var kinds := saved.filter(Apps.available)
    if saved.size()!=kinds.size(): app.toast("Some saved apps are unavailable. Refresh All apps or edit this set.","work")
    if not kinds: return []
    if not owner: owner = sessions.portable(key)
    if not studio._wake(key): return []
    studio.switch_to(key)
    if not space.select_computer(owner): return []
    space.set_layout(Tiles.saved_mode(db.project().app_set))
    var opened := []
    for kind in kinds:
        if not space.launch(kind,owner,false,-1,{"together":true}): break
        opened.append(kind)
    return opened

func saved_set(key: String) -> Dictionary:
    var kinds: Array = _set_for(key)
    if not kinds: return {}
    return {"apps":kinds,"layout":Tiles.saved_mode(db.projects[key].app_set)}

func app_set(args: Dictionary) -> Dictionary:
    var key: String = space.sessions.corner(space.computer)
    if not key or not db.projects.has(key): return {"error":"Select a work corner desk first."}
    if args.get("action")=="save":
        var layout: String = args.get("layout",space.layout_name)
        if not args.has("apps") or layout not in Tiles.MODES: return {"error":"Invalid app set arguments."}
        if not store_set(key,args.apps,layout): return {"error":"Could not save the app set."}
        if app.mode in ["computer","projects"]: app.redraw()
        return saved_set(key)
    if args.get("action")!="open" or args.size()!=1: return {"error":"Invalid app set arguments."}
    var saved := saved_set(key)
    if not saved: return {"error":"Save an app set first."}
    if saved.apps.any(func(kind):return not Apps.available(kind)):
        return {"error":"Refresh the app list or edit the set to replace unavailable apps."}
    var opened: Array = open_set(key,space.computer)
    if not opened: return {"error":"Unable to open the set. Check this corner’s folder and apps."}
    return {"opened":opened,"complete":opened.size()==saved.apps.size()}


func draw_dock_computers(list: Control) -> void:
    var header := U.row(list,U.SM)
    U.stretch(U.txt(header,"Computers",U.BODY,U.INK,U.HEAVY))
    U.button(header,"Corners",app.open.bind("projects"),U.FACE,U.INK,"work",U.COMPACT).name = "DockCorners"
    var running: Array = space.all_windows()
    var owners: Array[String] = [""]
    for info: Dictionary in running:
        if info.computer not in owners: owners.append(info.computer)
    if space.computer not in owners: owners.append(space.computer)
    var rows = list
    if owners.size()>2:
        var scroller := U.scroll(list)
        U.min_height(scroller, U.EDIT_TALL)
        rows = U.stretch(U.col(scroller,U.GAP))
        U.min_width(list, U.LIMIT)
    for owner in owners:
        var label: String = space.title(owner)
        var active: bool = owner == space.computer
        var ink := U.ACTIVE_INK if active else U.INK
        var target := U.button(rows,"",space.switch_to.bind(owner),U.FACE,U.INK,"",U.ROW_SM,0)
        U.min_width(target, U.LIMIT)
        U.set_choice(target, active)
        target.set_meta("computer",owner)
        target.accessibility_name = "Switch to " + label
        var row := U.row(target,U.GAP)
        U.fill(row,U.SM)
        U.glyph(row,"laptop" if owner else "phone",U.ICON,ink)
        var text := U.stretch(U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER))
        U.trim(U.txt(text,label,U.SMALL,ink,U.HEAVY))
        var location: String = space.sessions.description(owner)
        target.tooltip_text = label + "\n" + location
        U.trim(U.txt(text,location,U.CAPTION,ink if active else U.SOFT))
        var count := running.filter(func(info): return space.belongs(info,owner)).size()
        U.txt(row,str(count),U.SMALL,ink)

func draw_picker_profiles(page: Control) -> void:
    var profile := U.row(page,U.SNUG)
    U.trim(U.txt(profile, space.sessions.description(space.computer),U.CAPTION,U.SOFT))
    var aim: String = "" if space.computer else space.sessions.preferred(db.active)
    var label_text := "Personal apps" if space.computer else "Back to corner"
    var go := U.button(profile,label_text,space.pick.bind(aim),U.MINT,U.PINE,"phone" if space.computer else "work",U.COMPACT)
    go.name = "OtherProfile"
    go.tooltip_text = "Switch to "+space.title(aim)

func index_personal(index) -> void:
    # A direct Personal route keeps profiles made before corners accessible
    # even when neither the dock nor any Personal window is open.
    index.add({"type":"personal","tag":"Personal","symbol":"desktop_browser","title":"Personal apps",
        "detail":"Open the personal app picker","action":"Choose app"},"personal computer profile browser t3 phone",16)
