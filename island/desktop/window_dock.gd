extends Control
## The shelf stays available after the last window is minimized. One set
## of tasks per computer, with an explicit switcher for other workspaces.
const U = preload("res://ui/paint.gd")
const HEIGHT := 70.
const INK := Color("143b3c")
var space
var bar: PanelContainer
var menu: PanelContainer
var _captured := false
var _last := ""
var _tasks := {}

func setup(manager) -> void:
    space = manager
    name = "WindowDock"
    U.fill(self)
    mouse_filter = MOUSE_FILTER_IGNORE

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
    for item in space.desk.controls.LINUX_APPS:
        if item[0] == kind: return item
    return [kind,kind,"laptop"]

func _place(panel: Control, at: Vector2) -> void:
    panel.size = panel.get_combined_minimum_size()
    panel.position = at.round().clamp(Vector2(8,8),size-panel.size-Vector2(8,8))

func _arrange() -> void:
    if not is_instance_valid(bar): return
    var extent := bar.get_combined_minimum_size()
    _place(bar,Vector2((size.x - extent.x)*.5, size.y - extent.y - 10. if space.showing else 34.))

func refresh() -> void:
    var desk = space.desk
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode
    var ids: Array[int] = space.ids(space.computer)
    var owners := _owners()
    visible = space.showing or (walking and (not ids.is_empty() or space.has_windows()))
    if not visible:
        dismiss()
        return
    var key := str([size,space.computer,space.title(space.computer),space.tiled,space.showing,desk.selected,ids,owners])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token,space.hidden(id)])
        if is_instance_valid(_tasks.get(id)): _tasks[id].tooltip_text = _tip(id)
    if key == _last and is_instance_valid(bar): return
    _last = key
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
    var room := size.x - (790. if space.showing else 1178.)
    var width := clampf(floorf(room / maxi(1,ids.size())),40.,164.)
    for id in ids: _task(row,id,width)
    var add := U.button(row,"New" if space.showing else "",_new_window,U.MINT,U.PINE,"plus",40,12 if space.showing else 0,14,16)
    add.name = "NewWindow"
    add.tooltip_text = "Open another window on " + space.title(space.computer)
    add.accessibility_name = add.tooltip_text
    add.custom_minimum_size.x = 40.
    if space.showing:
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

func _tip(id: int) -> String:
    var info: Dictionary = space.feeds.info(id)
    var verb := "Restore" if space.hidden(id) else ("Minimize" if space.showing and id == space.desk.selected else "Focus")
    var index := int(info.get("instance",0))
    var label: String = _choice(info.get("kind",""))[1]
    if index: label += " "+str(index+1)
    return "%s %s   ·   %s" % [verb,label,info.get("title","")]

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
        U.trim(U.txt(group,text,16,INK if active else U.WHITE,850))
        if minimized: U.glyph(group,"up",16,U.MINT)
    elif instance:
        var number := U.badge(button,str(instance+1),U.SUN,U.INK,12)
        U.anchor(number,PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(1,-2))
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
    U.txt(list,"Computers",19,U.INK,920)
    var db = space.desk.app.db
    for owner in _owners():
        var label: String = space.title(owner)
        var target := U.button(list,"",space.switch_to.bind(owner),U.MINT if owner == space.computer else U.WHITE,U.INK,"",58,0,14)
        target.custom_minimum_size.x = 324
        target.set_meta("computer",owner)
        target.accessibility_name = "Switch to " + label
        var row := U.row(target,10)
        U.fill(row,9.)
        U.glyph(row,"laptop" if owner else "phone",23.,U.PINE)
        var text := U.stretch(U.col(row,-3,BoxContainer.ALIGNMENT_CENTER))
        U.trim(U.txt(text,label,17,U.INK,900))
        var location: String = db.location(owner) if db.objects.has(owner) else "Phone and shortcuts"
        U.trim(U.txt(text,location,14,U.SOFT,770))
        U.txt(row,str(space.ids(owner).size()),16,U.PINE,850)
        if owner == space.computer: U.glyph(row,"check",19.,U.PINE)
    _position_menu(bar.find_child("SwitchComputer",true,false))

func _new_window() -> void:
    if not _menu("WindowLauncher"): return
    var list := U.col(menu,10)
    U.txt(list,"New window",19,U.INK,920)
    var grid := U.grid(list,4,6)
    for entry in space.desk.controls.LINUX_APPS:
        var tile := U.button(grid,"",_launch.bind(entry[0]),U.WHITE,U.INK,"",74,0,15)
        tile.name = "New"+str(entry[0]).capitalize()
        tile.accessibility_name = "New "+str(entry[1])+" window"
        tile.tooltip_text = "Open a separate profile" if entry[0] in ["firefox","t3"] else tile.accessibility_name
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
    if not visible:
        _captured = false
        return false
    var over := bar.get_global_rect().has_point(event.position) or (is_instance_valid(menu) and menu.get_global_rect().has_point(event.position))
    var captured := _captured
    if event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_LEFT: _captured = false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _captured = event.pressed and over
    if not over and event is InputEventMouseButton and event.pressed: dismiss()
    return over or captured
