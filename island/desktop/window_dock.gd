extends Control
## The shelf stays available after the last window is minimized. One set
## of tasks per computer, with an explicit switcher for other workspaces.
const Apps = preload("res://desktop/linux_apps.gd")
const U = preload("res://ui/paint.gd")
const LayoutPicker = preload("res://desktop/layout_picker.gd")
const Motion = preload("res://ui/hud_motion.gd")
const Config = preload("res://config/game_config.gd")
enum Placement { HIDDEN, ISLAND, DESKTOP, SOUND }

class Shelf extends PanelContainer:
    var placement: Placement
    var resting := Vector2.ZERO
    var phase := 1.
    var slides := true
    var tween: Tween

var space
var bar: Shelf
var menu: PanelContainer
var audio := preload("res://desktop/sound_sources.gd").new()
var item_size := 36
var _pad := 5
var _bottom := 8.
var _island_top := 34.
var _gap := 4
var _tool_icon := 20
var _app_icon := 23.
var _ink := Color("143b3c")
var _departing: Dictionary[Placement, Shelf] = {}
var _sound_only := false
var _next_audio := 0
var _captured := false
var _last := ""
var _tasks := {}
var _running := 0
var _unread := 0
var _questions := 0

func setup(manager) -> void:
    space = manager
    apply_config()
    audio.setup(self)
    space.desk.app.service.agent_changed.connect(_progress)
    _unread = space.desk.app.service.update_count()
    name = "WindowDock"
    hide()
    U.fill(self)
    mouse_filter = MOUSE_FILTER_IGNORE
    resized.connect(_arrange)

func apply_config() -> void:
    item_size = Config.integer("desktop.dock", "item_size_px", 36, 28, 64)
    _pad = Config.integer("desktop.dock", "vertical_padding_px", 5, 0, 18)
    _bottom = Config.number("desktop.dock", "desktop_bottom_px", 8., 0., 48.)
    _island_top = Config.number("desktop.dock", "island_top_px", 34., 8., 128.)
    _gap = Config.integer("desktop.dock", "item_gap_px", 4, 0, 14)
    _tool_icon = mini(item_size - 4, Config.integer("desktop.dock", "tool_icon_px", 20, 10, 40))
    _app_icon = minf(item_size - 4., Config.number("desktop.dock", "app_icon_px", 23., 12., 44.))
    _ink = Config.color("desktop.dock", "background_color", Color("143b3c"))
    _last = ""

func reserved_height() -> float:
    var spacing := Config.number("ui.sizing", "spacing_scale", 1., .6, 1.35)
    return U.control_size(item_size) + 2. * _pad * spacing + _bottom

# Local playback can start before the first app or monitor is created.
func _process(_dt: float) -> void:
    var now := Time.get_ticks_msec()
    if now<_next_audio or not space.desk.app.initialized: return
    _next_audio = now+74
    audio.poll(now)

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

func resting_rect() -> Rect2:
    return get_global_transform() * Rect2(bar.resting, bar.size) if bar else Rect2()

func _arrange_shelf(shelf: Shelf) -> void:
    var extent := shelf.get_combined_minimum_size()
    var at: Vector2
    if shelf.placement == Placement.SOUND:
        var watch = space.desk.app.modules.get("watch")
        at = Vector2(32,size.y-193) if watch and watch.worn else Vector2(214,size.y-68)
    else:
        at = Vector2((size.x - extent.x)*.5, size.y - extent.y - _bottom if shelf.placement == Placement.DESKTOP else _island_top)
    shelf.size = extent
    shelf.resting = at.round().clamp(Vector2(8,8),size-extent-Vector2(8,8))
    _pose_shelf(shelf.phase, shelf)

func _arrange() -> void:
    for shelf in _departing.values(): _arrange_shelf(shelf)
    if not is_instance_valid(bar): return
    _arrange_shelf(bar)
    if bar.placement == Placement.ISLAND: space.desk.app.ui.shortcuts.position_top()
    if is_instance_valid(menu) and menu.name=="WindowLauncher":
        _position_menu(bar.find_child("NewWindow",true,false))
    if is_instance_valid(menu) and menu.name=="SoundMenu":
        _position_menu(bar.find_child("SoundSources",true,false))

func _pose_shelf(phase: float, shelf: Shelf) -> void:
    shelf.phase = phase
    var offset := phase * phase
    var travel := -shelf.resting.y - shelf.size.y - 8. if shelf.placement == Placement.ISLAND else size.y - shelf.resting.y + 8.
    shelf.position = shelf.resting + Vector2(0., travel * offset if shelf.slides else 0.)
    shelf.modulate.a = 1. - offset
    if shelf == bar:
        shelf.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if phase == 1. else Control.MOUSE_BEHAVIOR_INHERITED

func _animate_shelf(shelf: Shelf, target: float, values: Dictionary) -> void:
    if shelf.tween: shelf.tween.kill()
    var duration := Motion.seconds(values, target == 0., false) * absf(shelf.phase - target)
    if values.style == "instant" or is_zero_approx(duration):
        _pose_shelf(target, shelf)
        _shelf_arrived(shelf, target)
        return
    shelf.tween = shelf.create_tween().set_ignore_time_scale(true)
    shelf.tween.tween_method(_pose_shelf.bind(shelf), shelf.phase, target, duration)
    shelf.tween.tween_callback(_shelf_arrived.bind(shelf, target))

func _shelf_arrived(shelf: Shelf, target: float) -> void:
    shelf.tween = null
    if target == 1.:
        _remove_shelf(shelf)
        if not bar and _departing.is_empty(): hide()

func _remove_shelf(shelf: Shelf) -> void:
    if shelf.tween: shelf.tween.kill()
    if _departing.get(shelf.placement) == shelf: _departing.erase(shelf.placement)
    if bar == shelf: bar = null
    remove_child(shelf)
    shelf.queue_free()

func _depart_bar(values: Dictionary) -> void:
    if not bar: return
    var shelf := bar
    bar = null
    _captured = false
    if shelf.phase == 0.: shelf.slides = values.style != "fade"
    shelf.name = "DepartingShelf"
    shelf.show_behind_parent = true
    shelf.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
    shelf.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
    _departing[shelf.placement] = shelf
    _animate_shelf(shelf, 1., values)

func _present_bar(values: Dictionary) -> void:
    _arrange()
    show()
    _animate_shelf(bar, 0., values)
    _arrange.call_deferred()

func refresh() -> void:
    var desk = space.desk
    var walking: bool = desk.mode == desk.Mode.WALK and not desk.app.mode and not desk.app.stage.flight.active and not desk.app.ui.teaching()
    var ids: Array[int] = space.ids(space.computer)
    var owners := _owners()
    _sound_only = walking and not space.showing and ids.is_empty() and not space.has_windows()
    var placement := Placement.HIDDEN
    if space.fullscreen_id < 0:
        if space.showing: placement = Placement.DESKTOP
        elif walking and not _sound_only: placement = Placement.ISLAND
        elif _sound_only and not audio.sources.is_empty(): placement = Placement.SOUND
    if placement == Placement.HIDDEN:
        dismiss()
        if bar:
            _depart_bar(Motion.preferences(desk.app.db.settings.get("hud_animation")))
            desk.app.ui.shortcuts.position_top()
        return
    var watch = desk.app.modules.get("watch")
    var meter: bool = space.showing and watch != null and watch.worn
    var key := str([Apps.revision,size,meter,space.computer,space.title(space.computer),space.layout_name,space.showing,desk.app.work_focus.active,space.pages.current(),desk.selected,ids,owners,_running,_unread,_questions,_sound_only,audio.sources.is_empty()])
    for id in ids:
        var info: Dictionary = space.feeds.info(id)
        key += str([info.token,space.pages.number(id),space.hidden(id),space.sessions.nickname(info),_waiting(info)])
        if is_instance_valid(_tasks.get(id)):
            var task: Button = _tasks[id]
            task.accessibility_name = _tip(id)
            task.tooltip_text = task.accessibility_name + "\nRight-click for window actions"
            var label = task.get_meta("window_label") if task.has_meta("window_label") else null
            if is_instance_valid(label): label.text = _label(info,ids)
    if key == _last and is_instance_valid(bar):
        if _sound_only: _arrange()
        return
    _last = key
    # A task completing or a client mapping can rebuild the shelf while the
    # player is choosing an app. Keep the same menu and keyboard focus.
    var values := Motion.preferences(desk.app.db.settings.get("hud_animation"))
    var changing_edge := not bar or bar.placement != placement
    var keep_audio := is_instance_valid(menu) and menu.name=="SoundMenu" and not audio.sources.is_empty()
    if changing_edge or (is_instance_valid(menu) and not keep_audio and (menu.name!="WindowLauncher" or menu.get_meta("owner","")!=space.computer)):
        dismiss()
    # Rebuilding a shelf or returning to a departing edge starts from the pose already on screen.
    var previous: Shelf = _departing.get(placement) if changing_edge else bar
    var phase := previous.phase if previous else 1.
    var slides: bool = previous.slides if previous and previous.phase > 0. else values.style != "fade"
    if previous: _remove_shelf(previous)
    if changing_edge: _depart_bar(values)
    _tasks.clear()
    bar = Shelf.new()
    bar.name = "Shelf"
    bar.placement = placement
    bar.phase = phase
    bar.slides = slides
    bar.add_theme_stylebox_override("panel",U.plate(_ink,19,6,_pad))
    add_child(bar)
    move_child(bar, 0)
    var row := U.row(bar,_gap,BoxContainer.ALIGNMENT_CENTER)
    if _sound_only:
        audio.button(row)
        _present_bar(values)
        return
    _desk_button(row, ids)
    if ids: _line(row)
    var task_index := row.get_child_count()
    _tool(row,"NewWindow","plus","New window on " + space.title(space.computer),_new_window,U.MINT,U.PINE)
    _line(row)
    _tool(row,"FindWindows","find","Find windows, apps and chats    " + space.keys.hint("quick_find","Ctrl + Alt + K"),desk.app.open.bind("quick_find"))
    if audio.sources: audio.button(row)
    if OS.get_name() in ["Linux","Windows"]:
        _tool(row,"DockSystemTray","sliders","System tray and controls",desk.app.open.bind("system_panel"))
    if space.showing:
        if _running + _unread:
            var pip := U.button(row,"?" if _questions else str(_running+_unread),desk.app.open.bind("codex_tasks"),U.SUN if _unread or _questions else U.SEA,U.DARK,"agent",item_size,9,12,15)
            pip.name = "PipActivity"
            pip.tooltip_text = "Pip   ·   %d running   ·   %d new replies" % [_running,_unread]
            if _questions: pip.tooltip_text += "   ·   Needs your input"
            pip.accessibility_name = pip.tooltip_text
        if meter: watch.dock_button(row,self,ids.size() > 3 or size.x < 1680.)
        if desk.app.work_focus.active:
            _tool(row,"ExitFocus","moon","Resume the island    " + space.keys.prefix_hint("focus","P"),space.set_focus.bind(false),U.SUN,_ink)
        var hint: String = "Window layout and Focus    ·    " + space.layout_name.capitalize() + "    " + space.keys.prefix_hint("layout","L")
        _tool(row,"WindowOptions",space.layout_name,hint,_options,U.GHOST,U.WHITE,true)
        _tool(row,"ReturnIsland","island","Return to the island    " + space.keys.hint("back","Esc"),desk.leave)
    # Measure fixed controls first. Give the remaining space to app names.
    var room := size.x - bar.get_combined_minimum_size().x - 20.
    var width := clampf(floorf(room / maxi(1,ids.size())) - row.get_theme_constant("separation"),item_size,170.)
    for id in ids:
        _task(row,id,width,ids)
        row.move_child(_tasks[id],task_index)
        task_index += 1
    _present_bar(values)

func _tool(row: Control, key: String, icon: String, hint: String, action: Callable, bg := U.CLEAR, fg := U.WHITE, caret := false) -> void:
    var button := U.button(row,"",action,bg,fg,icon,item_size,7 if caret else 0,12)
    button.custom_minimum_size.x = item_size + 14. if caret else item_size
    if caret:
        button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
        U.anchor(U.glyph(button,"up",14.,U.MINT),PRESET_CENTER_RIGHT,Vector2(14,14),Vector2(-6,0))
    button.add_theme_constant_override("icon_max_width",_tool_icon)
    button.name = key
    button.tooltip_text = hint
    button.accessibility_name = hint

func _desk_button(row: Control, ids: Array[int]) -> void:
    var title: String = space.title(space.computer)
    var short := title.get_slice("  ·  ",0) if title.begins_with("Desk ") else title
    var page: int = space.pages.current()
    var numbered: bool = space.showing and (page != 1 or ids.any(func(id): return space.pages.number(id) != page))
    var switcher := U.button(row,"",_computers,U.GHOST,U.WHITE,"",item_size,0,12)
    switcher.name = "SwitchComputer"
    switcher.tooltip_text = "Computers and workspaces    ·    " + title + "    ·    Workspace " + str(page)
    switcher.accessibility_name = switcher.tooltip_text
    var identity := U.row(switcher,6,BoxContainer.ALIGNMENT_CENTER)
    U.fill(identity,8)
    U.glyph(identity,"laptop" if space.computer else "phone",19.,U.MINT)
    var label := U.txt(identity,short,15,U.WHITE,850)
    var label_width := minf(125.,ceilf(label.get_minimum_size().x))
    U.trim(label)
    if numbered:
        U.txt(identity,str(page),14,U.SUN,920).name = "WorkspaceNumber"
    U.glyph(identity,"up" if space.showing else "down",14.,U.MINT)
    switcher.custom_minimum_size.x = identity.get_combined_minimum_size().x + label_width + 16.

func _options() -> void:
    if not _menu("WindowOptionsMenu"): return
    var list := U.col(menu,10)
    var header := U.row(list,10)
    U.stretch(U.txt(header,"Window layout",19,U.INK,920))
    var shortcut: String = space.keys.prefix_hint("layout","L")
    if shortcut: U.key(header,shortcut,U.FOG,U.PINE)
    LayoutPicker.draw(list,space.layout_name,_select_layout)
    var quiet: bool = space.desk.app.work_focus.active
    var focus := _option(list,"WorkFocus","moon","Focus mode",space.keys.prefix_hint("focus","P"),_focus,quiet)
    focus.tooltip_text = "Resume the island and game audio" if quiet else "Pause the island and mute game audio"
    _option(list,"KeyboardShortcuts","keyboard","Keyboard shortcuts",space.keys.prefix_hint("keys","K","/"),space.palette.open.bind("keys"))
    _option(list,"WindowSettings","settings","Window defaults",space.default_layout().capitalize(),space.desk.app.open.bind("window_settings"))
    _position_menu(bar.find_child("WindowOptions",true,false))

func _option(list: Control, key: String, icon: String, title: String, hint: String, action: Callable, active := false) -> Button:
    var button := U.button(list,"",action,U.MINT if active else U.WHITE,U.INK,"",43,0,13)
    button.name = key
    button.accessibility_name = title + "    " + hint
    var row := U.row(button,9)
    U.fill(row,11)
    U.glyph(row,icon,20.,U.PINE)
    U.trim(U.txt(row,title,16,U.INK,840))
    if active: U.glyph(row,"check",17.,U.PINE)
    U.txt(row,hint,14,U.SOFT,780)
    return button

func _select_layout(mode: String) -> void:
    dismiss()
    space.set_layout(mode)

func _focus() -> void:
    dismiss()
    space.set_focus(not space.desk.app.work_focus.active)

func _workspaces(list: Control) -> void:
    var header := U.row(list,8)
    U.txt(header,"Workspaces",18,U.INK,910)
    U.trim(U.txt(header,space.title(space.computer),14,U.SOFT,790,HORIZONTAL_ALIGNMENT_RIGHT))
    var grid := U.grid(list,10,4)
    var ids: Array[int] = space.ids(space.computer)
    for index in range(1,11):
        var count := ids.filter(func(id): return space.pages.number(id)==index).size()
        var selected: bool = space.pages.current() == index
        var tile := U.button(grid,str(index),_jump.bind(index),U.PINE if selected else (U.MINT if count else U.WHITE),U.WHITE if selected else U.PINE,"",34,3,10,15)
        tile.name = "Workspace"+str(index)
        tile.custom_minimum_size.x = 33.
        tile.tooltip_text = "%d window%s    ·    %s" % [count,"" if count==1 else "s",space.keys.prefix_hint("page%d"%index,str(index%10))]
        tile.tooltip_text += "\nMove here    " + space.keys.prefix_hint("move%d"%index,"Shift + %d"%(index%10))
    U.gap(list,1.,5.)

func _jump(index: int) -> void:
    dismiss()
    space.pages.go(index)

func _line(row: Control) -> void:
    var line := U.panel(row,Color("ffffff38"),0)
    line.custom_minimum_size = Vector2(1,21)
    line.size_flags_vertical = U.MID

func _waiting(info: Dictionary) -> bool:
    var crew = space.desk.app.modules.get("crew")
    return crew and crew.needs_attention(info.token)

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
    return str(_choice(info.kind)[1])


func _task(row: Control, id: int, width: float, ids: Array[int]) -> void:
    var info: Dictionary = space.feeds.info(id)
    var minimized: bool = space.hidden(id)
    var active: bool = space.showing and id == space.desk.selected
    var item := _choice(info.kind)
    var button := U.button(row,"",_press.bind(id),U.MINT if active else U.GHOST,U.WHITE,"",item_size,0,12)
    button.name = "Window%d" % id
    button.custom_minimum_size.x = width
    button.tooltip_text = _tip(id)
    button.accessibility_name = button.tooltip_text
    button.tooltip_text += "\nRight-click for window actions"
    button.gui_input.connect(_task_menu.bind(id))
    _tasks[id] = button
    var compact := width < 132.
    var group := U.row(button,3 if compact else 6,BoxContainer.ALIGNMENT_CENTER)
    U.fill(group,4. if compact else 6.)
    var badge := U.texture(group,space.desk.controls._icon(item[2]),_app_icon - 2. if compact else _app_icon)
    audio.mark(badge,info.token)
    if space.pages.number(id) != space.pages.current():
        button.modulate = Color("ffffffaa")
        var number_tag := U.badge(button,str(space.pages.number(id)),U.MINT,_ink,12)
        U.anchor(number_tag,PRESET_TOP_LEFT,Vector2.ZERO,Vector2(-1,-2))
    if minimized: badge.modulate = Color("ffffffcb")
    var instance := int(info.get("instance",0))
    if width >= 96.:
        var color := _ink if active else U.WHITE
        var label := U.txt(group,_label(info,ids),14 if compact else 15,color,850)
        # A shortened app name must never hide which copy this button raises.
        if instance and not space.sessions.nickname(info):
            U.txt(group,str(instance+1),14,color,900).name = "Instance"
        if minimized: U.glyph(group,"up",16,U.MINT)
        button.custom_minimum_size.x = minf(width,maxf(100.,ceilf(group.get_combined_minimum_size().x) + 20.))
        button.set_meta("window_label",U.trim(label))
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

func _task_menu(event: InputEvent, id: int) -> void:
    if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed:
        return
    if not _menu("WindowActions%d" % id): return
    var list := U.col(menu,5)
    list.custom_minimum_size.x = 224.
    var keys = space.keys
    if space.hidden(id):
        _option(list,"RestoreApp","up","Restore", "", _window_action.bind(space.desk.focus_screen.bind(id)))
    else:
        var maximized: bool = space.zoomed == id and not space.compact_agent(id)
        _option(list,"MaximizeApp","collapse" if maximized else "full","Restore layout" if maximized else "Maximize",
            keys.hint("maximize",""),_window_action.bind(space.zoom.bind(id)))
        _option(list,"MinimizeApp","minus","Minimize",keys.hint("minimize",""),_window_action.bind(space.minimize.bind(id)))
        _option(list,"ShowInWorld","island","View on the island","",_window_action.bind(space.desk.show_in_world.bind(id)))
    _option(list,"CloseApp","close","Close app",keys.hint("close",""),_window_action.bind(space.close_app.bind(id)))
    _position_menu(_tasks[id])

func _window_action(action: Callable) -> void:
    dismiss()
    action.call()

func _menu(which: String) -> bool:
    var same := is_instance_valid(menu) and menu.name == which
    dismiss()
    if same: return false
    menu = U.sheet(self,U.PAPER,22,14,14,10)
    menu.name = which
    return true

func _position_menu(parent: Control) -> void:
    if not is_instance_valid(parent) or not is_instance_valid(bar) or not is_instance_valid(menu): return
    var rect := parent.get_global_rect()
    var extent := menu.get_combined_minimum_size()
    _place(menu,Vector2(rect.get_center().x - extent.x*.5,bar.resting.y-extent.y-9. if space.showing or _sound_only else bar.resting.y+bar.size.y+9.))

func _computers() -> void:
    if not _menu("Computers"): return
    var list := U.col(menu,5)
    if space.showing: _workspaces(list)
    var header := U.row(list,9)
    U.stretch(U.txt(header,"Computers",19,U.INK,920))
    U.button(header,"Corners",space.desk.app.open.bind("projects"),U.MINT,U.PINE,"work",37,10,12,15).name = "DockCorners"
    var running: Array = space.all_windows()
    var owners := _owners()
    for info: Dictionary in running:
        if info.computer not in owners: owners.append(info.computer)
    var rows = list
    if owners.size()>5:
        rows = U.stretch(U.col(U.scroll(list,310),5))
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
    var launcher := U.button(header,"Launcher",space.palette.open,U.FOG,U.PINE,"find",37,10,12,15)
    launcher.name = "QuickLauncher"
    launcher.tooltip_text = "Search apps and windows    " + space.keys.prefix_hint("launcher","Space")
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
    if not visible or not is_instance_valid(bar) or bar.phase == 1.:
        _captured = false
        return false
    var over := bar.get_global_rect().has_point(event.position) or (is_instance_valid(menu) and menu.get_global_rect().has_point(event.position))
    var captured := _captured
    if event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_LEFT: _captured = false
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        _captured = event.pressed and over
    if not over and event is InputEventMouseButton and event.pressed: dismiss()
    return over or captured
