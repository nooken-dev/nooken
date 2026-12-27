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
    if Platform.trial(): app.pages["trial_apps"] = trial_apps
    if app.feeds.nested: app.pages["computer_transfer"] = transfer

func trial_apps(_params: Dictionary) -> void:
    ui.dim()
    var center := U.center(ui.overlay)
    U.fill(center,U.LG)
    var panel := U.sheet(center,U.PAPER,U.R_FRAME,U.XXL,U.XXL)
    panel.name = "TrialAppNotice"
    ui.set_window_panel(panel)
    var fit := func():
        panel.custom_minimum_size.x = minf(center.size.x,U.px(U.BOOK_WIDTH)-U.px(U.TILE_LG))
    center.resized.connect(fit)
    U.watch_palette(panel,fit)
    fit.call()
    var box := U.col(panel,U.LG)
    var heading := U.row(box,U.MD)
    U.glyph(heading,"desktop",U.ICON,U.DARK)
    U.stretch(U.wrap(U.txt(heading,Platform.trial_notice(),U.TITLE,U.INK,U.HEAVY)))
    U.wrap(U.txt(box,L10n.text("This demo can’t open or manage your Windows or Mac apps. To use the window manager, install Nooked on a Linux computer or in a Linux virtual machine.*"),U.BODY,U.INK,U.REGULAR)).name = "TrialAppExplanation"
    var note := U.sheet(box,U.FOG,U.R_GROUP,U.MD,U.MD)
    U.wrap(U.txt(note,L10n.text("* WSL 2 and UTM can only manage apps installed inside Linux. Shortcuts may conflict and graphics can be slower."),U.SMALL,U.INK,U.REGULAR))
    var dismiss := U.button(Layout.decisions(box),L10n.text("Got it"),app.back,U.PINE,U.WHITE,"check",U.LARGE)
    dismiss.name = "DismissTrialApps"
    dismiss.grab_focus()

func _work_apps(parent: Control, key: String, computer_id: String) -> void:
    var row:=Layout.tiles(parent,4 if app.feeds.nested else 3,U.TILE_MD,U.MD)
    row.name = "DeskApps"
    if app.feeds.nested:
        var space = app.monitors.workspace
        var owner: String = space.sessions.for_desk(computer_id)
        var web := Apps.choice(space.browser(owner))
        var keys: Dictionary = space.app_keys.assignments()
        for entry in [[web[0],"Browser"],["t3","T3"],["editor","Code"],["terminal","Terminal"],["codex","Codex"],["opencode","OpenCode"],["claude","Claude"]]:
            if not Apps.available(entry[0]): continue
            var item := Apps.choice(entry[0])
            var title: String = L10n.text("Claude") if item[0]=="claude" else item[1]
            var params := {"kind":item[0],"owner":owner}
            var open_app: Callable = app.open.bind("linux_app",params)
            var tile := Layout.app_tile(row,title,ui.badge(item[2]),open_app)
            tile.name = "Desk"+entry[1]
            tile.tooltip_text = L10n.text("Open or resume ")+title+L10n.text(" on ")+app.monitors.workspace.title(owner)
            if item[0] in Apps.FOLDER_APPS:tile.tooltip_text+=L10n.text("\nStarts in ")+space.sessions.folder(owner)
            space.app_keys.bind_button(tile.get_node("TileContent/AppArt"),tile,item[0],keys.get(item[0],""))
        return
    if OS.get_name()=="macOS":
        var claude:=Layout.app_tile(row,"Claude",ui.badge("claude"),app.open_project.bind(key,"t3",{"native":"claude"}))
        claude.name="DeskClaude"
        claude.tooltip_text=L10n.text("Open Claude Code in ")+db.projects[key].name
    for native:String in Desktop.APPS:
        var entry:Dictionary=Desktop.APPS[native]
        var route:Callable=app.open_project.bind(key,"t3",Desktop.options(native,computer_id))
        var tile:=Layout.app_tile(row,entry.title,ui.badge(entry.badge),route)
        tile.name="Desk"+entry.key
        tile.tooltip_text=entry.tip

    var browser := Layout.app_tile(row,"Browser",ui.badge("browser"),app.open_project.bind(key,"browser"))
    browser.name = "DeskWeb"
    browser.tooltip_text = L10n.text("Open your default web browser")
    if Platform.trial():
        for tile in row.get_children():
            if tile is Button: tile.tooltip_text = Platform.trial_notice()

func launch_native(which: String, computer_id := ""):
    if not app.allow_host_apps():return
    var folder: String = app.AppSessions.desk_folder(db, computer_id)
    var result=JSON.parse_string(db.native.launch(which,folder))
    if result.has("error"):app.toast(result.error,"help")
    else:app.toast(L10n.text("Opening desktop application"),"launch")

func computer(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.close_all();return
    var pc:Dictionary=db.objects[id]
    var key:String=pc.get("project",db.active)
    if not db.projects.has(key):key=db.active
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
    var card=U.sheet(root,U.FOG,U.R_GROUP,U.MD,U.MD)
    var row=U.row(card,U.LG)
    U.texture(row,Art.item(db,pc),U.EMBLEM)
    var label=U.col(row,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(label)
    U.trim(U.txt(label,L10n.text("Apps"),U.HEADING,U.DARK,U.HEAVY))
    var open_apps: Callable = app.open.bind("app_library", {"computer":id}) if nested else app.open_desktop
    var apps_label := "Apps and windows" if Platform.trial() else ("All apps" if nested else "PC apps")
    var primary := not (live or saved)
    var screens := U.button(row, apps_label, open_apps, U.PINE if primary else U.FOG,
        U.WHITE if primary else U.INK, "grid" if nested else "laptop", U.TOOL)
    screens.name = "OpenMonitors"
    screens.tooltip_text = Platform.trial_notice() if Platform.trial() else (
        "Search installed Linux apps on this computer" if nested else "Open Windows apps    F8")
    if app.pages.has("board"):U.round_btn(row,"pin",L10n.text("Research board"),app.open.bind("board"),U.LARGE,U.WHITE)
    _work_apps(root,key,id)
    var nav := Layout.flow(root)
    if app.pages.has("drawer"):
        var open_drawer: Callable = app.open.bind("drawer") if key==db.active else app.open_project.bind(key,"drawer")
        U.stretch(U.button(nav,L10n.text("Project files"),open_drawer,U.FOG,U.INK,"folder",U.LARGE))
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
    if editor:U.stretch(U.button(external,editor,launch_native.bind("editor",id),U.WHITE,U.INK,"launch"))
    var folder: String = app.AppSessions.desk_folder(db,id)
    U.stretch(U.button(external,L10n.text("Desktop folder"),open_folder.bind(folder),U.WHITE,U.INK,"folder"))
    var actions=U.row(root,U.SM)
    U.stretch(U.button(actions,L10n.text("Back to island"),app.close_all,U.PINE,U.WHITE,"home",U.LARGE))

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

func _sit(id:String):
    app.close_all()
    app.use_world(id)

func open_folder(path:String):
    if not app.allow_host_apps():return
    if app.feeds.nested:return
    if not DirAccess.dir_exists_absolute(path):app.toast(L10n.text("This folder isn’t available."),"help");return
    if OS.shell_open(path)!=OK:app.toast(L10n.text("Couldn’t open the project folder."),"help")
