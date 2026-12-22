extends Node
## The island computer and its local app controls.
const U=preload("res://ui/paint.gd")
const Layout:=preload("res://ui/menu_layout.gd")
const Art=U.Art
const Desktop=preload("res://ui/desktop_apps.gd")
const Apps=preload("res://desktop/linux_apps.gd")
const Platform=preload("res://desktop/platform.gd")

var app
var ui
var db

func setup(controller):
    app=controller;ui=app.ui;db=app.db
    app.pages["computer"]=computer

func work_apps(parent:Control,key:String,compact:=false,computer_id:=""):
    var row:=Layout.tiles(parent,4 if app.feeds.nested else 3,U.TILE_MD,U.MD)
    row.name = "DeskApps"
    if app.feeds.nested:
        var space = app.monitors.workspace
        var owner: String = space.sessions.for_desk(computer_id) if computer_id else space.sessions.portable(key)
        var web := Apps.choice(space.browser(owner))
        var keys: Dictionary = space.app_keys.assignments()
        for entry in [[web[0],"Browser"],["t3","T3"],["editor","Code"],["terminal","Terminal"],["codex","Codex"],["opencode","OpenCode"],["claude","Claude"]]:
            var item := Apps.choice(entry[0])
            var title: String = "Claude" if item[0]=="claude" else item[1]
            var params := {"kind":item[0],"owner":owner}
            var tile := Layout.app_tile(row,title,ui.badge(item[2]),app.open_project.bind(key,"linux_app",params),compact)
            tile.name = "Desk"+entry[1]
            tile.tooltip_text = "Open or resume "+title+" on "+app.monitors.workspace.title(owner)
            if item[0] in Apps.FOLDER_APPS:tile.tooltip_text+="\nStarts in "+space.sessions.folder(owner)
            space.app_keys.bind_button(tile.get_node("TileContent/AppArt"),tile,item[0],keys.get(item[0],""))
        return
    if OS.get_name()=="macOS":
        var claude:=Layout.app_tile(row,"Claude",ui.badge("claude"),app.open_project.bind(key,"claude"),compact)
        claude.name="DeskClaude"
        claude.tooltip_text="Open Claude Code in "+db.projects[key].name
    for native:String in Desktop.APPS:
        var entry:Dictionary=Desktop.APPS[native]
        var route:Callable=app.open_project.bind(key,"t3",Desktop.options(native,computer_id))
        var tile:=Layout.app_tile(row,entry.title,ui.badge(entry.badge),route,compact)
        tile.name="Desk"+entry.key
        tile.tooltip_text=entry.tip
    for entry in [["browser","Browser","browser","Web"],["agent","Codex","codex","Codex"]]:
        var tile:=Layout.app_tile(row,entry[1],ui.badge(entry[0]),app.open_project.bind(key,entry[2]),compact)
        tile.name="Desk"+entry[3]
        tile.tooltip_text="Open "+("the island browser" if entry[2]=="browser" else entry[1])
        if app.work_corners(): tile.tooltip_text+=" in "+db.projects[key].name

func launch_native(which:String):
    if not app.allow_host_apps():return
    var folder: String = db.project().path if app.work_corners() else app.AppSessions.shared_folder(db)
    var result=JSON.parse_string(db.native.launch(which,folder))
    if result.has("error"):app.toast(result.error,"help")
    else:app.toast("Opening desktop application","launch")

func computer(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.close_all();return
    var pc:Dictionary=db.objects[id]
    var key:String=pc.get("project",db.active)
    if not db.projects.has(key):key=db.active
    var corners = app.work_corners()
    if corners and not corners.use_project(key):
        app.back()
        return
    if not corners: key=db.active
    var owner:String=app.monitors.workspace.sessions.for_desk(id) if app.feeds.nested else id
    if app.feeds.nested:app.monitors.workspace.select_computer(owner)
    var machine_name := "Desktop"
    if corners: machine_name = app.monitors.workspace.title(owner) if app.feeds.nested else db.title(id)
    var root=ui.window(machine_name,736,752 if app.feeds.nested else 812,db.location(id),true)
    var finish: StringName = corners.card_color(key) if corners else U.FOG
    var card=U.sheet(root,finish,U.R_GROUP,U.MD,U.MD)
    var row=U.row(card,U.LG)
    if corners and app.modules.screens.has_shot(key):
        U.round_btn(row,"close","Clear the still from all computers in this corner",app.modules.screens.clear.bind(key),U.TOOL,U.WHITE,U.PINE)
        U.texture(row,app.modules.screens.shots.get(key),98,76)
    else:U.texture(row,Art.item(db,pc),95)
    var label=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    if corners:
        U.txt(label,"Work corner",U.SMALL,U.SOFT,U.REGULAR)
        U.trim(U.txt(label,db.project().name,U.HEADING,U.DARK,U.HEAVY))
        U.trim(U.txt(label,db.project_path_label(db.project().path),U.SMALL,U.SOFT,U.REGULAR)).tooltip_text=db.project().path
    else:
        U.trim(U.txt(label,"Desktop",U.HEADING,U.DARK,U.HEAVY))
    var nested: bool = app.feeds.nested
    var open_apps: Callable = app.open.bind("app_library", {"computer":id}) if nested else app.open_desktop
    var apps_label := "Apps and windows" if Platform.trial() else ("All apps" if nested else "PC apps")
    var screens := U.button(row, apps_label, open_apps,
        U.PINE, U.WHITE, "grid" if nested else "laptop", U.TOOL)
    screens.name = "OpenMonitors"
    screens.tooltip_text = "Open apps and windows    F8" if Platform.trial() else (
        "Search installed Linux apps on this computer" if nested else "Open Windows apps    F8")
    if app.pages.has("board"):U.round_btn(row,"pin","Research board",app.open.bind("board"),U.LARGE,U.WHITE)
    if corners:
        U.round_btn(row,"work","Assign a different corner",app.open.bind("projects",{"bind":id}),U.LARGE,U.WHITE)
    work_apps(root,key,false,id)
    if corners: _desktop_choice(root,id,Desktop.first(pc))
    var tray=U.sheet(root,U.WHITE,U.R_CARD,U.LG,U.MD)
    var usb=U.row(tray)
    var inside:Array=db.inside(id)
    U.texture(usb,Art.icon("usb",int(inside[0].style) if inside else 2),78)
    var sub=U.col(usb,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(sub)
    U.trim(U.txt(sub,db.title(inside[0].id) if inside else "USB port",U.LEAD,U.INK,U.HEAVY))
    U.trim(U.txt(sub,"%d items on drive"%db.inside(inside[0].id).size() if inside else "Insert a drive from your pockets",U.SMALL,U.SOFT,U.REGULAR))
    U.button(usb,"Open" if inside else "Insert",app.open.bind("storage",{"id":inside[0].id if inside else id}),U.FOG,U.INK,"right")
    var nav=U.row(root,U.SM)
    if app.pages.has("drawer"):
        U.stretch(U.button(nav,"Project files",app.open.bind("drawer",{"id":inside[0].id} if inside else {}),U.FOG,U.INK,"folder",U.LARGE))
    elif corners:U.stretch(U.button(nav,"Assign corner",app.open.bind("projects",{"bind":id}),U.FOG,U.INK,"work",U.LARGE))
    var keyboard=""
    var chair=""
    for item in db.objects.values():
        if item.get("computer","")!=id or item.holder:continue
        if item.kind=="keyboard":keyboard=item.id
        if item.kind in ["chair","desk_chair"]:chair=item.id
    if keyboard:U.stretch(U.button(nav,"Keycaps",app.open.bind("customize",{"id":keyboard}),U.FOG,U.INK,"paint",U.LARGE))
    if chair and app.stage.nodes.has(chair):U.stretch(U.button(nav,"Stand" if app.stage.sit==chair else "Take a seat",_sit.bind(chair),U.MINT,U.PINE,"laptop",U.LARGE))
    U.gap(root)
    if app.feeds.nested:
        var space = app.monitors.workspace
        var open: Array = space.windows_at(owner)
        var details := U.row(root,U.GAP)
        var message := "%d open window%s" % [open.size(),"" if open.size()==1 else "s"]
        if corners and not open: message = "This computer’s own app profiles"
        U.stretch(U.txt(details,message,U.SMALL,U.SOFT))
        U.button(details,"Pip chat",app.open_project.bind(key,"codex"),U.FOG,U.PINE,"agent", U.TOOL).name="DeskPip"
        if corners: corners.workspaces.desk_set_action(details,key,owner)
        var actions:=U.row(root,U.SM)
        U.stretch(U.button(actions,"Back to island",app.close_all,U.FOG,U.INK,"home",U.LARGE))
        U.stretch(U.button(actions,"Resume windows" if open else "Choose an app",space.switch_to.bind(owner),U.PINE,U.WHITE,"split",U.LARGE))
        return
    U.txt(root,"External apps" if Platform.trial() else "Open on Windows",U.SMALL,U.SOFT)
    var external=U.row(root,U.SM)
    var editor: String = db.info.apps.get("editor","")
    if editor:U.stretch(U.button(external,editor,launch_native.bind("editor"),U.WHITE,U.INK,"launch"))
    var folder: String = db.project().path if corners else app.AppSessions.shared_folder(db)
    U.stretch(U.button(external,"Project folder" if corners else "Desktop folder",open_folder.bind(folder),U.WHITE,U.INK,"folder"))
    var actions=U.row(root,U.SM)
    var returning:bool=corners != null and not corners.last_view(key).is_empty()
    U.stretch(U.button(actions,"Back to island",app.close_all,U.FOG if returning else U.PINE,U.INK if returning else U.WHITE,"home",U.LARGE))
    if returning: corners._resume_action(actions,key)

func _desktop_choice(parent:Control,id:String,current:String):
    var strip:=U.row(parent,U.SNUG)
    U.glyph(strip,"pin",U.ICON_MD,U.PINE)
    U.txt(strip,"Open first",U.SMALL,U.DARK,U.HEAVY)
    U.gap(strip,U.XS)
    for kind:String in [""]+Desktop.APPS.keys():
        if app.feeds.nested and kind=="wechat":continue
        var active:=kind==current
        var title:=Desktop.title(kind) if kind else "Menu"
        if app.feeds.nested and kind=="browser":title=Apps.choice(app.monitors.workspace.browser(app.monitors.workspace.sessions.for_desk(id)))[1]
        var button:=U.button(strip,title,_pin_desktop.bind(id,kind),U.PINE if active else U.FOG,
            U.WHITE if active else U.INK,"check" if active else "",U.TOOL)
        button.name="PinDesktop"+(Desktop.APPS[kind].key if kind else "Menu")
        button.accessibility_name="Open "+title+" first"+(" · Selected" if active else "")
        button.tooltip_text="Return to the computer menu" if not kind or active else "Open "+title+" first on this computer"
        U.stretch(button)

func _pin_desktop(id:String,kind:String):
    if db.objects.get(id,{}).get("kind")!="computer" or (kind and kind not in Desktop.APPS):return
    var machine:Dictionary=db.objects[id].duplicate(true)
    var current:=Desktop.first(machine)
    if kind==current:
        if not kind:return
        kind=""
    machine.erase("open_t3")
    machine.erase("open_native")
    if kind=="t3":machine.open_t3=true
    elif kind:machine.open_native=kind
    var issue:String=db.change({"put":[machine]},true)
    if issue:
        app.toast(issue,"help")
        return
    app.redraw()
    var label:String=Apps.choice(app.monitors.workspace.browser(app.monitors.workspace.sessions.for_desk(id)))[1] if app.feeds.nested and kind=="browser" else Desktop.title(kind)
    app.toast(label+" opens first. Right-click for Computer menu." if kind else "This computer opens its menu.","laptop")

func _sit(id:String):
    app.close_all()
    app.use_world(id)

func open_folder(path:String):
    if not app.allow_host_apps():return
    if app.feeds.nested:return
    if not DirAccess.dir_exists_absolute(path):app.toast("This folder isn’t available.","help");return
    if OS.shell_open(path)!=OK:app.toast("Couldn’t open the project folder.","help")
