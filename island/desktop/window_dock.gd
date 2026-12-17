extends Control
## The shelf stays available after the last window is minimized. One set
## of tasks per computer, with an explicit switcher for other workspaces.
const Apps = preload("res://desktop/linux_apps.gd")
const U = preload("res://ui/paint.gd")
const HEIGHT := 70.
const INK := Color("143b3c")
var space
var bar: PanelContainer
var menu: PanelContainer
var _captured := false
var _last := ""
var _tasks := {}
var _running := 0
var _unread := 0
var _questions := 0

func setup(manager) -> void:
    space = manager
    space.desk.app.service.agent_changed.connect(_progress)
    _unread = space.desk.app.service.update_count()
    name = "WindowDock"
    hide()
    U.fill(self)
    mouse_filter = MOUSE_FILTER_IGNORE

func _progress(_key: String) -> void:
    var jobs = space.desk.app.service
    if _running == jobs.turns.size() and _unread == jobs.update_count() and _questions == jobs.question_count(): return
    _running = jobs.turns.size()
    _unread = jobs.update_count()
    _questions = jobs.question_count()
    refresh()

func dismiss() -> bool:
    if not is_instance_valid(menu): return false
    remove_child(menu)
    menu.queue_free()
    menu = null
    return true

func _owners() -> Array[String]:
    var owners: Array[String] = [""]
    for item: Dictionary in space.feeds.clients.values():
        var owner: String = item.get("computer","")
        if owner not in owners and space.belongs(item,owner): owners.append(owner)
    if space.computer not in owners: owners.append(space.computer)
    return owners

func _choice(kind: String) -> Array:
    return Apps.choice(kind)

func _place(panel: Control, at: Vector2) -> void:
    panel.size = panel.get_combined_minimum_size()
    panel.position = at.round().clamp(Vector2(8,8),size-panel.size-Vector2(8,8))

func _arrange() -> void:
    if not is_instance_valid(bar): return
    var extent := bar.get_combined_minimum_size()
    _place(bar,Vector2((size.x - extent.x)*.5, size.y - extent.y - 10. if space.showing else 34.))
    if visible and not space.showing: space.desk.app.ui.shortcuts.position_top()
    if is_instance_valid(menu) and menu.name=="WindowLauncher":
        _position_menu(bar.find_child("NewWindow",true,false))

func refresh() -> void:
    var desk = space.desk
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode and not desk.app.stage.flight.active
    var ids: Array[int] = space.ids(space.computer)
    var owners := _owners()
    visible = space.fullscreen_id < 0 and (space.showing or (walking and (not ids.is_empty() or space.has_windows())))
    if not visible:
        dismiss()
        return
    var watch = desk.app.modules.get("watch")
    var meter: bool = space.showing and watch != null and watch.worn
    var key := str([size,meter,space.computer,space.title(space.computer),space.layout_name,space.showing,desk.app.work_focus.active,space.pages.current(),desk.selected,ids,owners,_running,_unread,_questions])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token,space.pages.number(id),space.hidden(id),space.sessions.nickname(info),_waiting(info)])
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            task.tooltip_text = _tip(id)
            task.accessibility_name = task.tooltip_text
            var label = task.get_meta("window_label") if task.has_meta("window_label") else null
            if is_instance_valid(label): label.text = _label(info,ids)
    if key == _last and is_instance_valid(bar): return
    _last = key
    # A task completing or a client mapping can rebuild the shelf while the
    # player is choosing an app. Keep the same menu and keyboard focus.
    if is_instance_valid(menu) and (menu.name!="WindowLauncher" or menu.get_meta("owner","")!=space.computer):
        dismiss()
    if is_instance_valid(bar):
        remove_child(bar)
        bar.queue_free()
    _tasks.clear()
    bar = U.sheet(self,INK,22,8,7,6)
    bar.name = "Shelf"
    var row := U.row(bar,6,BoxContainer.ALIGNMENT_CENTER)
    var switcher := U.button(row,"",_computers,U.GHOST,U.WHITE,"",40,0,15)
    switcher.name = "SwitchComputer"
    switcher.custom_minimum_size.x = 185. if space.showing else 211.
    switcher.tooltip_text = "Switch computer    ·    " + space.title(space.computer)
    switcher.accessibility_name = switcher.tooltip_text
    var identity := U.row(switcher,7)
    U.fill(identity,9)
    U.glyph(identity,"laptop" if space.computer else "phone",21.,U.MINT)
    U.trim(U.txt(identity,space.title(space.computer),16,U.WHITE,820))
    U.glyph(identity,"up" if space.showing else "down",15.,U.MINT)
    if space.showing:
        var picker := U.button(row,str(space.pages.current()),_workspaces,U.GHOST,U.MINT,"",40,10,13,17)
        picker.custom_minimum_size.x = 40.
        picker.name = "WorkspaceNumber"
        picker.tooltip_text = "Workspaces on this computer" if space.keys.bindings else "Workspaces on this computer    Super + 1–0"
        picker.accessibility_name = "Workspace "+str(space.pages.current())
    if ids: _line(row)
    var task_index := row.get_child_count()
    _line(row)
    var launcher := U.round_btn(row,"grid","Launcher    " + space.keys.hint("launcher","Super + Space"),space.palette.open,40,U.GHOST,U.WHITE)
    launcher.name = "QuickLauncher"
    if OS.get_name() in ["Linux", "Windows"]:
        U.round_btn(row, "sliders", "System tray and controls", desk.app.open.bind("system_panel"),
            40, U.GHOST, U.WHITE).name = "DockSystemTray"
    var add := U.button(row,"New" if space.showing else "",_new_window,U.MINT,U.PINE,"plus",40,12 if space.showing else 0,14,16)
    add.name = "NewWindow"
    add.tooltip_text = "Open another window on " + space.title(space.computer)
    add.accessibility_name = add.tooltip_text
    add.custom_minimum_size.x = 40.
    var find := U.button(row,"Find" if space.showing else "",desk.app.open.bind("quick_find"),U.GHOST,U.WHITE,"find",40,10 if space.showing else 0,14,16)
    find.name = "FindWindows"
    find.custom_minimum_size.x = 40.
    find.tooltip_text = "Find windows, apps and chats in all corners    " + space.keys.hint("quick_find","Ctrl + Alt + K")
    find.accessibility_name = find.tooltip_text
    if space.showing:
        if _running + _unread:
            var pip := U.button(row,"Pip "+("?" if _questions else str(_running+_unread)),desk.app.open.bind("codex_tasks"),U.SUN if _unread or _questions else U.SEA,U.DARK,"help" if _questions else "agent",40,10,14,16)
            pip.name = "PipActivity"
            pip.tooltip_text = "Pip   ·   %d running   ·   %d new replies" % [_running,_unread]
            if _questions: pip.tooltip_text += "   ·   Needs your input"
            pip.accessibility_name = pip.tooltip_text
        _line(row)
        var compact := ids.size() > 5 or size.x < 1240. + ids.size()*46. + (114. if _running + _unread else 0.)
        _mode(row,"dwindle","Dwindle","dwindle","DwindleWindows",compact)
        _mode(row,"tiled","Tiled","split","TileWindows",compact)
        _mode(row,"floating","Floating","copy","FloatWindows",compact)
        _line(row)
        if meter:
            var small := compact or size.x < 1370. + ids.size()*118. + (114. if _running + _unread else 0.)
            watch.dock_button(row,self,small)
        var quiet: bool = desk.app.work_focus.active
        var focus := U.button(row,"Focus" if not compact else "",space.set_focus.bind(not quiet),U.SUN if quiet else U.GHOST,INK if quiet else U.WHITE,"moon",40,10 if not compact else 0,14,16)
        focus.custom_minimum_size.x = 40.
        focus.name = "WorkFocus"
        focus.tooltip_text = ("Resume the island and game audio" if quiet else "Pause the island and mute game audio") + "    " + space.keys.hint("focus","Super + P")
        focus.accessibility_name = focus.tooltip_text
        U.round_btn(row,"keyboard","Keyboard shortcuts    " + space.keys.hint("keys","Super + K"),space.palette.open.bind("keys"),40,U.GHOST,U.WHITE).name = "KeyboardShortcuts"
        var back := U.button(row,"Island",desk.leave,U.GHOST,U.WHITE,"island",40,12,14,16)
        back.tooltip_text = "Return to the island    " + space.keys.hint("back","Esc")
        back.name = "ReturnIsland"
    # Measure the actual font, action labels and button padding. Reserve a
    # gutter on both sides and one row separation per inserted task.
    var room := size.x - bar.get_combined_minimum_size().x - 20.
    var width := clampf(floorf(room / maxi(1,ids.size())) - row.get_theme_constant("separation"),40.,164.)
    for id in ids:
        _task(row,id,width)
        row.move_child(_tasks[id],task_index)
        task_index += 1
    _arrange()
    _arrange.call_deferred()

func _mode(row: Control, layout: String, label: String, icon: String, key: String, compact: bool) -> void:
    var active: bool = space.layout_name == layout
    var button := U.button(row,label if not compact else "",space.set_layout.bind(layout),U.PAPER if active else U.CLEAR,INK if active else U.WHITE,icon,40,0 if compact else 9,14,16)
    button.name = key
    button.custom_minimum_size.x = 40.
    var tip: String = {"dwindle":"Split the focused pane when opening an app. Flip the split    " + space.keys.hint("split","Super + J"),
        "tiled":"Arrange an even group. Drag a title to swap panes.",
        "floating":"Move and resize freely. Drag to an edge to snap."}[layout]
    button.tooltip_text = label+"    ·    "+tip
    button.accessibility_name = label + (" selected" if active else "")

func _workspaces() -> void:
    if not _menu("Workspaces"): return
    var list := U.col(menu,9)
    U.txt(list,"Workspaces",19,U.INK,920)
    var grid := U.grid(list,5,6)
    var ids: Array[int] = space.ids(space.computer)
    for index in range(1,11):
        var count := ids.filter(func(id): return space.pages.number(id)==index).size()
        var selected: bool = space.pages.current() == index
        var tile := U.button(grid,str(index),_jump.bind(index),U.PINE if selected else (U.MINT if count else U.WHITE),U.WHITE if selected else U.PINE,"",44,7,13,17)
        tile.name = "Workspace"+str(index)
        tile.custom_minimum_size.x = 52.
        tile.tooltip_text = "%d window%s    ·    %s" % [count,"" if count==1 else "s",space.keys.hint("page%d"%index,"Super + %d"%(index%10))]
        if space.keys.bindings:
            tile.tooltip_text += "\nMove here    " + space.keys.hint("move%d"%index,"")
    U.txt(list,"Hover a workspace to see its shortcuts" if space.keys.bindings else "Super + Shift + number moves this window",14,U.SOFT,770)
    _position_menu(bar.find_child("WorkspaceNumber",true,false))

func _jump(index: int) -> void:
    dismiss()
    space.pages.go(index)

func _line(row: Control) -> void:
    var line := U.panel(row,Color("ffffff38"),0)
    line.custom_minimum_size = Vector2(1,25)
    line.size_flags_vertical = U.MID

func _waiting(info: Dictionary) -> bool:
    var crew = space.desk.app.modules.get("crew")
    return crew and crew.reported_activity(info.token)=="question"

func _tip(id: int) -> String:
    var info: Dictionary = space.feeds.info(id)
    var verb := "Restore" if space.hidden(id) else ("Minimize" if space.showing and id == space.desk.selected else "Focus")
    return verb + " " + space.sessions.window_title(info) + "    ·    Workspace "+str(space.pages.number(id)) + ("   ·   Needs your input" if _waiting(info) else "")

func _label(info: Dictionary, ids: Array[int]) -> String:
    var instance := int(info.get("instance",0))
    for sibling in ids:
        var item: Dictionary = space.feeds.info(sibling)
        if item.token != info.token and item.kind == info.kind and int(item.instance) == instance:
            var title := Apps.caption(info)
            if title: return title
    var alias: String = space.sessions.nickname(info)
    if alias: return alias
    return str(_choice(info.kind)[1]) + (" " + str(instance+1) if instance else "")


func _task(row: Control, id: int, width: float) -> void:
    var info: Dictionary = space.feeds.info(id)
    var minimized: bool = space.hidden(id)
    var active: bool = space.showing and id == space.desk.selected
    var item := _choice(info.kind)
    var button := U.button(row,"",_press.bind(id),U.MINT if active else U.GHOST,U.WHITE,"",40,0,13)
    button.name = "Window%d" % id
    button.custom_minimum_size.x = width
    button.tooltip_text = _tip(id)
    button.accessibility_name = button.tooltip_text
    _tasks[id] = button
    var group := U.row(button,6,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group,7.)
    var badge := U.texture(group,space.desk.controls._icon(item[2]),25.)
    if space.pages.number(id) != space.pages.current():
        button.modulate = Color("ffffffaa")
        var number_tag := U.badge(button,str(space.pages.number(id)),U.MINT,INK,12)
        U.anchor(number_tag,PRESET_TOP_LEFT,Vector2.ZERO,Vector2(-1,-2))
    if minimized: badge.modulate = Color("ffffffcb")
    var instance := int(info.get("instance",0))
    if width >= 117.:
        var text := _label(info,space.ids(space.computer))
        var label := U.txt(group,text,16,INK if active else U.WHITE,850)
        U.trim(label)
        button.set_meta("window_label",label)
        if minimized: U.glyph(group,"up",16,U.MINT)
    elif instance and not _waiting(info):
        var number := U.badge(button,str(instance+1),U.SUN,U.INK,12)
        U.anchor(number,PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(1,-2))
    if _waiting(info):
        var question := U.key(button,"?",U.SUN,U.DARK)
        question.name = "NeedsInput"
        U.anchor(question,PRESET_TOP_RIGHT,Vector2(24,23),Vector2(5,-5))
    if minimized:
        var dash := U.panel(button,U.SUN,2)
        U.anchor(dash,PRESET_CENTER_BOTTOM,Vector2(18,3),Vector2(0,-2))

func _press(id: int) -> void:
    dismiss()
    if space.showing and id == space.desk.selected: space.minimize(id)
    else: space.desk.focus_screen(id)

func _menu(which: String) -> bool:
    var same := is_instance_valid(menu) and menu.name == which
    dismiss()
    if same: return false
    menu = U.sheet(self,U.PAPER,22,14,14,10)
    menu.name = which
    return true

func _position_menu(parent: Control) -> void:
    var rect := parent.get_global_rect()
    var extent := menu.get_combined_minimum_size()
    _place(menu,Vector2(rect.get_center().x - extent.x*.5,bar.position.y-extent.y-9. if space.showing else bar.position.y+bar.size.y+9.))

func _computers() -> void:
    if not _menu("Computers"): return
    var list := U.col(menu,5)
    var header := U.row(list,9)
    U.stretch(U.txt(header,"Computers",19,U.INK,920))
    U.button(header,"Corners",space.desk.app.open.bind("projects"),U.MINT,U.PINE,"work",37,10,12,15).name = "DockCorners"
    var running: Array = space.all_windows()
    var owners := _owners()
    for info: Dictionary in running:
        if info.computer not in owners: owners.append(info.computer)
    var rows = list
    if owners.size()>7:
        rows = U.stretch(U.col(U.scroll(list,445),5))
        list.custom_minimum_size.x = 367.
    for owner in owners:
        var label: String = space.title(owner)
        var target := U.button(rows,"",space.switch_to.bind(owner),U.MINT if owner == space.computer else U.WHITE,U.INK,"",58,0,14)
        target.custom_minimum_size.x = 348
        target.set_meta("computer",owner)
        target.accessibility_name = "Switch to " + label
        var row := U.row(target,10)
        U.fill(row,9.)
        U.glyph(row,"laptop" if owner else "phone",23.,U.PINE)
        var text := U.stretch(U.col(row,-3,BoxContainer.ALIGNMENT_CENTER))
        U.trim(U.txt(text,label,17,U.INK,900))
        var location: String = space.sessions.description(owner)
        target.tooltip_text = label + "\n" + location
        U.trim(U.txt(text,location,14,U.SOFT,770))
        var count := running.filter(func(info): return space.belongs(info,owner)).size()
        U.txt(row,str(count),16,U.PINE,850)
        if owner == space.computer: U.glyph(row,"check",19.,U.PINE)
    _position_menu(bar.find_child("SwitchComputer",true,false))

func _new_window() -> void:
    if not _menu("WindowLauncher"): return
    menu.set_meta("owner",space.computer)
    var list := U.col(menu,10)
    var header := U.row(list,9)
    U.stretch(U.txt(header,"New window",19,U.INK,920))
    var all := U.button(header,"All apps",space.desk.app.open.bind("app_library",{"new":true,"owner":space.computer}),U.MINT,U.PINE,"grid",37,10,12,15)
    all.name = "NewAllApps"
    all.tooltip_text = "Open any installed Linux app in a new window"
    var grid := U.grid(list,5,6)
    for entry in Apps.shortcuts():
        var tile := U.button(grid,"",_launch.bind(entry[0]),U.WHITE,U.INK,"",74,0,15)
        tile.name = "New"+str(entry[0]).capitalize()
        tile.accessibility_name = "New "+str(entry[1])+" window"
        tile.tooltip_text = "Open a separate profile" if entry[0] in ["firefox","chrome","t3"] else tile.accessibility_name
        tile.custom_minimum_size.x = 97
        var items := U.col(tile,1,BoxContainer.ALIGNMENT_CENTER)
        U.fill(items)
        U.texture(items,space.desk.controls._icon(entry[2]),32.).size_flags_horizontal = U.MID
        U.txt(items,entry[1],15,U.INK,870,HORIZONTAL_ALIGNMENT_CENTER)
    _position_menu(bar.find_child("NewWindow",true,false))

func _launch(kind: String) -> void:
    dismiss()
    space.launch(kind,space.computer,true)

func accepts(event: InputEventMouse) -> bool:
    if not visible or not is_instance_valid(bar):
        _captured = false
        return false
    var over := bar.get_global_rect().has_point(event.position) or (is_instance_valid(menu) and menu.get_global_rect().has_point(event.position))
    var captured := _captured
    if event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_LEFT: _captured = false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _captured = event.pressed and over
    if not over and event is InputEventMouseButton and event.pressed: dismiss()
    return over or captured
