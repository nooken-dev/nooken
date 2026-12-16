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
    if is_instance_valid(menu) and menu.name=="WindowLauncher":
        _position_menu(bar.find_child("NewWindow",true,false))

func refresh() -> void:
    var desk = space.desk
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode
    var ids: Array[int] = space.ids(space.computer)
    var owners := _owners()
    visible = space.showing or (walking and (not ids.is_empty() or space.has_windows()))
    if not visible:
        dismiss()
        return
    var key := str([size,space.computer,space.title(space.computer),space.tiled,space.showing,desk.selected,ids,owners,_running,_unread,_questions])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token,space.hidden(id),space.sessions.nickname(info),_waiting(info)])
        if is_instance_valid(_tasks.get(id)): _tasks[id].tooltip_text = _tip(id)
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
    switcher.custom_minimum_size.x = 226.
    switcher.tooltip_text = "Switch computer    ·    " + space.title(space.computer)
    switcher.accessibility_name = switcher.tooltip_text
    var identity := U.row(switcher,7)
    U.fill(identity,9)
    U.glyph(identity,"laptop" if space.computer else "phone",21.,U.MINT)
    U.trim(U.txt(identity,space.title(space.computer),16,U.WHITE,820))
    U.glyph(identity,"up" if space.showing else "down",15.,U.MINT)
    if ids: _line(row)
    var room := size.x - (881. if space.showing else 1230.)
    if space.showing and _running + _unread: room -= 114.
    var width := clampf(floorf(room / maxi(1,ids.size())),40.,164.)
    for id in ids: _task(row,id,width)
    var add := U.button(row,"New" if space.showing else "",_new_window,U.MINT,U.PINE,"plus",40,12 if space.showing else 0,14,16)
    add.name = "NewWindow"
    add.tooltip_text = "Open another window on " + space.title(space.computer)
    add.accessibility_name = add.tooltip_text
    add.custom_minimum_size.x = 40.
    var find := U.button(row,"Find" if space.showing else "",desk.app.open.bind("quick_find"),U.GHOST,U.WHITE,"find",40,10 if space.showing else 0,14,16)
    find.name = "FindWindows"
    find.custom_minimum_size.x = 40.
    find.tooltip_text = "Find windows, apps and chats in all corners    Ctrl + Alt + K"
    find.accessibility_name = find.tooltip_text
    if space.showing:
        if _running + _unread:
            var pip := U.button(row,"Pip "+("?" if _questions else str(_running+_unread)),desk.app.open.bind("codex_tasks"),U.SUN if _unread or _questions else U.SEA,U.DARK,"help" if _questions else "agent",40,10,14,16)
            pip.name = "PipActivity"
            pip.tooltip_text = "Pip   ·   %d running   ·   %d new replies" % [_running,_unread]
            if _questions: pip.tooltip_text += "   ·   Needs your input"
            pip.accessibility_name = pip.tooltip_text
        _line(row)
        _mode(row,true,"Tiled","split","TileWindows")
        _mode(row,false,"Floating","copy","FloatWindows")
        _line(row)
        var back := U.button(row,"Island",desk.leave,U.GHOST,U.WHITE,"island",40,12,14,16)
        back.tooltip_text = "Return to the island    Esc"
        back.name = "ReturnIsland"
    _arrange()
    _arrange.call_deferred()

func _mode(row: Control, tiled: bool, label: String, icon: String, key: String) -> void:
    var active: bool = space.tiled == tiled
    var button := U.button(row,label,space.set_tiled.bind(tiled),U.PAPER if active else U.CLEAR,INK if active else U.WHITE,icon,40,11,14,16)
    button.name = key
    button.tooltip_text = "Fit side by side. Drag a title to swap, or the divider to resize." if tiled else "Move and resize freely. Drag to a screen edge to snap."
    button.accessibility_name = label + (" selected" if active else "")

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
    return verb + " " + space.sessions.window_title(info) + ("   ·   Needs your input" if _waiting(info) else "")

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
    if minimized: badge.modulate = Color("ffffffcb")
    var instance := int(info.get("instance",0))
    if width >= 117.:
        var text: String = item[1] + (" " + str(instance+1) if instance else "")
        var alias: String = space.sessions.nickname(info)
        if alias: text = alias
        U.trim(U.txt(group,text,16,INK if active else U.WHITE,850))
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
    U.txt(list,"New window",19,U.INK,920)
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
    var all := U.button(grid,"All apps",space.desk.app.open.bind("app_library",{"new":true,"owner":space.computer}),U.MINT,U.PINE,"",74,0,15,16)
    all.name = "NewAllApps"
    all.tooltip_text = "Open any installed Linux app in a new window"
    all.custom_minimum_size.x = 97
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
