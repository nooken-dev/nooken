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
var _copying := false
var _parking := false

func setup(controller):
    app=controller;ui=app.ui;db=app.db
    app.pages["computer"]=computer
    if app.feeds.nested: app.pages["computer_transfer"] = transfer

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
            var title: String = L10n.text("Claude") if item[0]=="claude" else item[1]
            var params := {"kind":item[0],"owner":owner}
            var open_app: Callable = app.open.bind("linux_app",params) if computer_id else app.open_project.bind(key,"linux_app",params)
            var tile := Layout.app_tile(row,title,ui.badge(item[2]),open_app,compact)
            tile.name = "Desk"+entry[1]
            tile.tooltip_text = L10n.text("Open or resume ")+title+L10n.text(" on ")+app.monitors.workspace.title(owner)
            if item[0] in Apps.FOLDER_APPS:tile.tooltip_text+=L10n.text("\nStarts in ")+space.sessions.folder(owner)
            space.app_keys.bind_button(tile.get_node("TileContent/AppArt"),tile,item[0],keys.get(item[0],""))
        return
    if OS.get_name()=="macOS":
        var claude:=Layout.app_tile(row,"Claude",ui.badge("claude"),app.open_project.bind(key,"t3",{"native":"claude"}),compact)
        claude.name="DeskClaude"
        claude.tooltip_text=L10n.text("Open Claude Code in ")+db.projects[key].name
    for native:String in Desktop.APPS:
        var entry:Dictionary=Desktop.APPS[native]
        var route:Callable=app.open_project.bind(key,"t3",Desktop.options(native,computer_id))
        var tile:=Layout.app_tile(row,entry.title,ui.badge(entry.badge),route,compact)
        tile.name="Desk"+entry.key
        tile.tooltip_text=entry.tip

    var browser := Layout.app_tile(row,"Browser",ui.badge("browser"),app.open_project.bind(key,"browser"),compact)
    browser.name = "DeskWeb"
    browser.tooltip_text = L10n.text("Open the island browser")
    if app.work_corners(): browser.tooltip_text += L10n.text(" in ")+db.projects[key].name

func launch_native(which:String):
    if not app.allow_host_apps():return
    var folder: String = db.project().path if app.work_corners() else app.AppSessions.shared_folder(db)
    var result=JSON.parse_string(db.native.launch(which,folder))
    if result.has("error"):app.toast(result.error,"help")
    else:app.toast(L10n.text("Opening desktop application"),"launch")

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
    var space = app.monitors.workspace
    var owner: String = space.sessions.for_desk(id) if app.feeds.nested else id
    if app.feeds.nested and not space.select_computer(owner):
        app.toast(L10n.text("Couldn’t open this computer’s profile."),"help")
        app.back()
        return
    var heading: String = space.title(owner) if app.feeds.nested else db.title(id)
    var window: VBoxContainer = ui.window(heading,U.px(U.BOOK_WIDTH),U.px(U.BOOK_HEIGHT),db.location(id))
    window.name = "ComputerDesktop"
    var nested: bool = app.feeds.nested
    var live := 0
    var saved := 0
    if nested:
        space.window_session.capture()
        live = space.windows_at(owner).size()
        saved = space.sessions.saved_windows(owner).size()
        if live or saved: _resume_windows(window, owner, live, saved)
    var root := U.col(U.scroll(window),U.MD)
    U.stretch(root)
    var finish: StringName = corners.card_color(key) if corners else U.FOG
    var card=U.sheet(root,finish,U.R_GROUP,U.MD,U.MD)
    var row=U.row(card,U.LG)
    if corners and app.modules.screens.has_shot(key):
        U.round_btn(row,"close",L10n.text("Clear the still from all computers in this corner"),app.modules.screens.clear.bind(key),U.TOOL,U.WHITE,U.PINE)
        U.texture(row,app.modules.screens.shots.get(key),98,76)
    else:U.texture(row,Art.item(db,pc),U.EMBLEM)
    var label=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    if corners:
        U.txt(label,L10n.text("Work corner"),U.SMALL,U.SOFT,U.REGULAR)
        U.trim(U.txt(label,db.project().name,U.HEADING,U.DARK,U.HEAVY))
        U.trim(U.txt(label,db.project_path_label(db.project().path),U.SMALL,U.SOFT,U.REGULAR)).tooltip_text=db.project().path
    else:
        U.trim(U.txt(label,L10n.text("Apps"),U.HEADING,U.DARK,U.HEAVY))
    var open_apps: Callable = app.open.bind("app_library", {"computer":id}) if nested else app.open_desktop
    var apps_label := "Apps and windows" if Platform.trial() else ("All apps" if nested else "PC apps")
    var primary := not (live or saved)
    var screens := U.button(row, apps_label, open_apps, U.PINE if primary else U.FOG,
        U.WHITE if primary else U.INK, "grid" if nested else "laptop", U.TOOL)
    screens.name = "OpenMonitors"
    screens.tooltip_text = L10n.text("Open apps and windows    F8") if Platform.trial() else (
        "Search installed Linux apps on this computer" if nested else "Open Windows apps    F8")
    if app.pages.has("board"):U.round_btn(row,"pin",L10n.text("Research board"),app.open.bind("board"),U.LARGE,U.WHITE)
    if corners:
        U.round_btn(row,"work",L10n.text("Assign a different corner"),app.open.bind("projects",{"bind":id}),U.LARGE,U.WHITE)
    work_apps(root,key,false,id)
    if corners: _desktop_choice(root,id,Desktop.first(pc))
    var tray=U.sheet(root,U.WHITE,U.R_CARD,U.LG,U.MD)
    var usb=U.row(tray)
    var inside:Array=db.inside(id)
    U.texture(usb,Art.icon("usb",int(inside[0].style) if inside else 2),78)
    var sub=U.col(usb,0,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(sub)
    U.trim(U.txt(sub,db.title(inside[0].id) if inside else L10n.text("USB port"),U.LEAD,U.INK,U.HEAVY))
    U.trim(U.txt(sub,L10n.text("%d items on drive")%db.inside(inside[0].id).size() if inside else L10n.text("Insert a drive from your pockets"),U.SMALL,U.SOFT,U.REGULAR))
    U.button(usb,L10n.text("Open") if inside else L10n.text("Insert"),app.open.bind("storage",{"id":inside[0].id if inside else id}),U.FOG,U.INK,"right")
    var nav := Layout.flow(root)
    if app.pages.has("drawer"):
        U.stretch(U.button(nav,L10n.text("Project files"),app.open.bind("drawer",{"id":inside[0].id} if inside else {}),U.FOG,U.INK,"folder",U.LARGE))
    elif corners:U.stretch(U.button(nav,L10n.text("Assign corner"),app.open.bind("projects",{"bind":id}),U.FOG,U.INK,"work",U.LARGE))
    var keyboard=""
    var chair: String = app.stage.sit
    if not chair or app.stage.computer_at_seat(chair) != id: chair = ""
    for item in db.objects.values():
        if item.kind == "keyboard" and item.get("computer", "") == id and not item.holder:
            keyboard = item.id
        elif not chair and app.stage.computer_at_seat(item.id) == id:
            chair = item.id
    if keyboard:U.stretch(U.button(nav,L10n.text("Keycaps"),app.open.bind("customize",{"id":keyboard}),U.FOG,U.INK,"paint",U.LARGE))
    if chair:
        var seated: bool = app.stage.sit == chair
        var seat := U.button(nav,L10n.text("Stand up") if seated else L10n.text("Sit at desk"),_sit.bind(chair),U.FOG,U.INK,"laptop",U.LARGE)
        seat.name = "ComputerSeat"
        U.stretch(seat)
    if nested:
        if corners: corners.workspaces.desk_set_action(nav,key,owner)
        var profile_actions := Layout.flow(window)
        U.button(profile_actions,L10n.text("Copy profile…"),app.open.bind("computer_transfer",{"id":id}),U.FOG,U.INK,"copy",U.TOOL).name = "CopyComputerProfile"
        if live:
            var park := U.button(profile_actions,L10n.text("Save and close apps"),_park.bind(owner),U.FOG,U.INK,"check",U.TOOL)
            park.name = "SaveComputerWindows"
            park.disabled = _parking or _copying
        return
    U.gap(root)
    U.txt(root,L10n.text("External apps") if Platform.trial() else L10n.text("Open on Windows"),U.SMALL,U.SOFT)
    var external=U.row(root,U.SM)
    var editor: String = db.info.apps.get("editor","")
    if editor:U.stretch(U.button(external,editor,launch_native.bind("editor"),U.WHITE,U.INK,"launch"))
    var folder: String = db.project().path if corners else app.AppSessions.shared_folder(db)
    U.stretch(U.button(external,L10n.text("Project folder") if corners else L10n.text("Desktop folder"),open_folder.bind(folder),U.WHITE,U.INK,"folder"))
    var actions=U.row(root,U.SM)
    var returning:bool=corners != null and not corners.last_view(key).is_empty()
    U.stretch(U.button(actions,L10n.text("Back to island"),app.close_all,U.FOG if returning else U.PINE,U.INK if returning else U.WHITE,"home",U.LARGE))
    if returning: corners._resume_action(actions,key)

func _resume_windows(parent: Control, owner: String, live: int, saved: int) -> void:
    var line := U.row(U.sheet(parent,U.FOG,U.R_GROUP,U.MD,U.MD),U.MD)
    var count := live if live else saved
    var status := "%d %s window%s" % [count,"open" if live else "saved","" if count == 1 else "s"]
    var label := U.wrap(U.txt(line,status,U.BODY,U.INK,U.HEAVY))
    label.name = "ComputerWindowStatus"
    U.stretch(label)
    var resume := U.button(line,L10n.text("Resume windows"),app.monitors.workspace.window_session.resume.bind(owner),
        U.PINE,U.WHITE,"split",U.LARGE)
    resume.name = "ResumeComputerWindows"
    resume.disabled = _parking
    if not resume.disabled: resume.grab_focus()

func transfer(params: Dictionary) -> void:
    var space = app.monitors.workspace
    var sessions = space.sessions
    var source: String = sessions.for_desk(params.id)
    if not source:
        app.back()
        return
    var height := U.px(U.EDIT_PAGE) + U.px(U.ROW_LG)
    var window: VBoxContainer = ui.window("Copy computer profile",U.px(U.BOOK_WIDTH),height,sessions.title(source))
    var body := U.col(U.scroll(window),U.MD)
    U.stretch(body)
    U.wrap(U.txt(body,L10n.text("Copy browser profiles, app settings, and saved windows to another computer."),U.BODY,U.INK,U.REGULAR))
    var destinations: Array[String] = []
    for owner: String in sessions.desks():
        if owner != source and sessions.linked(owner): destinations.append(owner)
    destinations.sort_custom(func(a, b): return sessions.title(a).naturalnocasecmp_to(sessions.title(b)) < 0)
    if destinations.is_empty():
        U.wrap(U.txt(body,L10n.text("Place another computer on your island to copy this profile."),U.BODY,U.SOFT,U.REGULAR))
        return
    var choices := U.dropdown(body,L10n.text("Destination computer"))
    U.stretch(choices)
    choices.name = "ComputerProfileDestination"
    choices.add_item(L10n.text("Choose a destination…"))
    for destination: String in destinations:
        choices.add_item(sessions.title(destination) + "  ·  " + sessions.description(destination))
    choices.disabled = _copying
    var hint := U.wrap(U.txt(body,L10n.text("This replaces the selected computer’s active profile. Close its apps before copying."),U.BODY,U.SOFT,U.REGULAR))
    var footer := U.row(body,U.SM)
    U.button(footer,L10n.text("Cancel"),app.back,U.FOG,U.INK,"back",U.LARGE).disabled = _copying
    var copy := U.button(footer,L10n.text("Copying…") if _copying else L10n.text("Copy profile"),func():
        _copy(source,destinations[choices.selected-1]),U.PINE,U.WHITE,"copy",U.LARGE)
    copy.name = "ConfirmComputerProfileCopy"
    copy.disabled = true
    choices.item_selected.connect(func(index: int):
        copy.disabled = index == 0
        if index > 0:
            hint.text = "Replace the active profile on %s. Close apps on both computers before copying." % sessions.title(destinations[index-1]))

func _park(owner: String) -> void:
    if _parking or _copying: return
    _parking = true
    app.redraw()
    var saved: bool = await app.monitors.workspace.window_session.park([owner])
    _parking = false
    if app.mode == "computer": app.redraw()
    app.toast(L10n.text("Windows saved for next time.") if saved else L10n.text("Finish closing the apps and save any unsaved work."),"desktop")

func _copy(source: String, destination: String) -> void:
    if _copying: return
    var space = app.monitors.workspace
    if space.windows_at(source) or space.windows_at(destination):
        app.toast(L10n.text("Close apps on both computers before copying."),"desktop")
        return
    var sessions = space.sessions
    var copied: String = sessions.new_owner()
    var result: Dictionary = app.feeds.copy_computer(source,destination,copied)
    _copying = result.get("pending",false)
    app.redraw()
    while result.get("pending",false):
        await get_tree().create_timer(.12).timeout
        result = app.feeds.copy_computer_status()
    _copying = false
    if result.get("copied",false) and sessions.copy_profile(source,destination,copied):
        if app.mode == "computer_transfer": app.back()
        app.toast(L10n.text("Profile copied to ") + sessions.title(copied) + ".","desktop")
        return
    if app.mode == "computer_transfer": app.redraw()
    app.toast(result.get("error",L10n.text("Couldn’t save the copied profile.")),"help")

func _desktop_choice(parent:Control,id:String,current:String):
    var strip:=U.row(parent,U.SNUG)
    U.glyph(strip,"pin",U.ICON_MD,U.PINE)
    U.txt(strip,L10n.text("Open first"),U.SMALL,U.DARK,U.HEAVY)
    U.gap(strip,U.XS)
    for kind:String in [""]+Desktop.APPS.keys():
        if app.feeds.nested and kind=="wechat":continue
        var active:=kind==current
        var title:=Desktop.title(kind) if kind else L10n.text("Menu")
        if app.feeds.nested and kind=="browser":title=Apps.choice(app.monitors.workspace.browser(app.monitors.workspace.sessions.for_desk(id)))[1]
        var button:=U.button(strip,title,_pin_desktop.bind(id,kind),U.PINE if active else U.FOG,
            U.WHITE if active else U.INK,"check" if active else "",U.TOOL)
        button.name="PinDesktop"+(Desktop.APPS[kind].key if kind else "Menu")
        button.accessibility_name=L10n.text("Open ")+title+L10n.text(" first")+(L10n.text(" · Selected") if active else "")
        button.tooltip_text=L10n.text("Return to the computer menu") if not kind or active else L10n.text("Open ")+title+L10n.text(" first on this computer")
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
    app.toast(label+L10n.text(" opens first. Right-click for Computer menu.") if kind else L10n.text("This computer opens its menu."),"laptop")

func _sit(id:String):
    app.close_all()
    app.use_world(id)

func open_folder(path:String):
    if not app.allow_host_apps():return
    if app.feeds.nested:return
    if not DirAccess.dir_exists_absolute(path):app.toast(L10n.text("This folder isn’t available."),"help");return
    if OS.shell_open(path)!=OK:app.toast(L10n.text("Couldn’t open the project folder."),"help")
